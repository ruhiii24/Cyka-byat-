extends Node
# --- Headless preview renderer ------------------------------------------------
# This machine has no display for Godot to render into, and no GPU driver, so the usual
# "run the game and screenshot it" check is not available here. This file rasterises a scene
# into an Image by hand instead: gather every visible mesh, skin it onto the skeleton's current
# pose, project its triangles through a simple pinhole camera, z-buffer them and shade with one
# directional light plus a little fill and rim.
#
# It has no shadows, no banding and no post effects, so it is not a pixel-accurate preview - but
# it *does* sample each surface's albedo texture at the real UVs, which is what makes a character
# check meaningful: a model that reads as one flat blob here really will read as one in game.
# `Image.save_png` works headless, so the result is a real file.

static func shoot(scene: Node, eye: Vector3, target: Vector3, path: String, px_w := 640, px_h := 480, fov_deg := 45.0) -> void:
	var img := Image.create(px_w, px_h, false, Image.FORMAT_RGB8)
	img.fill(Color(0.55, 0.62, 0.7))
	var depth := PackedFloat32Array()
	depth.resize(px_w * px_h)
	depth.fill(INF)
	var fwd := (target - eye).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	var focal := float(px_h) * 0.5 / tan(deg_to_rad(fov_deg) * 0.5)
	var light := Vector3(-0.4, 0.75, -0.5).normalized()
	for mi in _meshes(scene):
		_raster_mesh(mi, img, depth, eye, fwd, right, up, focal, light, px_w, px_h)
	img.save_png(path)

static func _meshes(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D and n.is_visible_in_tree() and n.mesh != null:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out

# --- Materials ----------------------------------------------------------------

static func _tex_of(m: Material) -> Texture2D:
	# The atlas of a painted model. Both our shaders and the importer's default material keep it
	# under a different name, so try each. The solid-colour PS1 material has none.
	if m == null:
		return null
	if m is StandardMaterial3D:
		return (m as StandardMaterial3D).albedo_texture
	if m is ShaderMaterial:
		var sm := m as ShaderMaterial
		for key in ["tex", "albedo"]:
			var v = sm.get_shader_parameter(key)
			if v is Texture2D:
				return v
	return null

static func _albedo(m: Material) -> Color:
	if m is StandardMaterial3D:
		var c := (m as StandardMaterial3D).albedo_color
		if (m as StandardMaterial3D).albedo_texture != null:
			c = c.lerp(_tex_avg((m as StandardMaterial3D).albedo_texture), 0.7)
		return c
	if m is ShaderMaterial:
		var sm := m as ShaderMaterial
		for key in ["albedo", "color", "tint"]:
			var v = sm.get_shader_parameter(key)
			if v is Color:
				return v
		var t := _tex_of(sm)
		if t != null:
			return _tex_avg(t)
		return Color(0.8, 0.8, 0.82)
	return Color(0.8, 0.8, 0.82)

static func _tex_avg(t: Texture2D) -> Color:
	var im := t.get_image()
	if im == null:
		return Color(0.8, 0.8, 0.8)
	if im.is_compressed():
		im.decompress()
	var acc := Vector3.ZERO
	var n := 0
	var step := maxi(1, im.get_width() / 12)
	var y := 0
	while y < im.get_height():
		var x := 0
		while x < im.get_width():
			var c := im.get_pixel(x, y)
			acc += Vector3(c.r, c.g, c.b)
			n += 1
			x += step
		y += step
	if n == 0:
		return Color(0.8, 0.8, 0.8)
	acc /= float(n)
	return Color(acc.x, acc.y, acc.z)

static var _img_cache := {}

static func _tex_image(t: Texture2D) -> Image:
	if t == null:
		return null
	var key := t.get_instance_id()
	if _img_cache.has(key):
		return _img_cache[key] as Image
	var im := t.get_image()
	if im != null and im.is_compressed():
		im.decompress()
	_img_cache[key] = im
	return im

static func _sample(im: Image, uv: Vector2) -> Color:
	if im == null:
		return Color.WHITE
	var w := im.get_width()
	var h := im.get_height()
	var x := clampi(int(uv.x * float(w)) % w, 0, w - 1)
	var y := clampi(int(uv.y * float(h)) % h, 0, h - 1)
	return im.get_pixel(x, y)

# --- Skinning -----------------------------------------------------------------

static func _skeleton_of(mi: MeshInstance3D) -> Skeleton3D:
	if mi.skeleton != NodePath():
		var n := mi.get_node_or_null(mi.skeleton)
		if n is Skeleton3D:
			return n
	var p := mi.get_parent()
	while p != null:
		if p is Skeleton3D:
			return p
		p = p.get_parent()
	return null

static func _bind_matrices(skel: Skeleton3D, skin: Skin) -> Array:
	# bone_global_pose * bind_pose is the same product the engine's skinning shader uses.
	var out := []
	for b in skin.get_bind_count():
		var bone := skin.get_bind_bone(b)
		if bone < 0:
			bone = b
		if bone < skel.get_bone_count():
			out.append(skel.get_bone_global_pose(bone) * skin.get_bind_pose(b))
		else:
			out.append(Transform3D.IDENTITY)
	return out

static func _posed(mi: MeshInstance3D, s: int) -> Array:
	# Returns [world-space vertices, world-space normals] for one surface, already skinned.
	var arr := mi.mesh.surface_get_arrays(s)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var N := PackedVector3Array()
	if arr.size() > Mesh.ARRAY_NORMAL and arr[Mesh.ARRAY_NORMAL] != null:
		N = arr[Mesh.ARRAY_NORMAL]
	var xf := mi.global_transform
	var skin := mi.skin
	var skel := _skeleton_of(mi)
	var skinned := skin != null and skel != null \
		and arr.size() > Mesh.ARRAY_WEIGHTS and arr[Mesh.ARRAY_WEIGHTS] != null \
		and arr.size() > Mesh.ARRAY_BONES and arr[Mesh.ARRAY_BONES] != null
	if not skinned:
		var out_v := PackedVector3Array()
		out_v.resize(V.size())
		for i in V.size():
			out_v[i] = xf * V[i]
		var out_n := PackedVector3Array()
		if not N.is_empty():
			out_n.resize(N.size())
			for i in N.size():
				out_n[i] = (xf.basis * N[i]).normalized()
		return [out_v, out_n]

	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var mats := _bind_matrices(skel, skin)
	var base := skel.global_transform
	var per_vert := bones.size() / maxi(V.size(), 1)
	var out_v := PackedVector3Array()
	out_v.resize(V.size())
	var out_n := PackedVector3Array()
	if not N.is_empty():
		out_n.resize(N.size())
	for i in V.size():
		var acc := Vector3.ZERO
		var nacc := Vector3.ZERO
		for k in per_vert:
			var idx := i * per_vert + k
			if idx >= bones.size() or idx >= weights.size():
				break
			var w := weights[idx]
			if w <= 0.0:
				continue
			var b := bones[idx]
			if b < 0 or b >= mats.size():
				continue
			var m: Transform3D = mats[b]
			acc += (m * V[i]) * w
			if not N.is_empty():
				nacc += (m.basis * N[i]) * w
		out_v[i] = base * acc
		if not N.is_empty():
			out_n[i] = (base.basis * nacc).normalized()
	return [out_v, out_n]

# --- Raster -------------------------------------------------------------------

static func _raster_mesh(mi: MeshInstance3D, img: Image, depth: PackedFloat32Array, eye: Vector3, fwd: Vector3, right: Vector3, up: Vector3, focal: float, light: Vector3, px_w: int, px_h: int) -> void:
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		if arr.size() < 9:
			continue
		var posed := _posed(mi, s)
		var V: PackedVector3Array = posed[0]
		var N: PackedVector3Array = posed[1]
		if V.is_empty():
			continue
		var UV := PackedVector2Array()
		if arr.size() > Mesh.ARRAY_TEX_UV and arr[Mesh.ARRAY_TEX_UV] != null:
			UV = arr[Mesh.ARRAY_TEX_UV]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if I.is_empty():
			I = PackedInt32Array()
			for i in V.size():
				I.append(i)
		var mat := mi.get_active_material(s)
		var base := _albedo(mat)
		var timg := _tex_image(_tex_of(mat))
		var view := PackedVector3Array()
		view.resize(V.size())
		var vnorm := PackedVector3Array()
		vnorm.resize(V.size())
		for i in V.size():
			var p: Vector3 = V[i]
			var d: Vector3 = p - eye
			view[i] = Vector3(d.dot(right), d.dot(up), d.dot(fwd))
			if i < N.size():
				vnorm[i] = Vector3(N[i].dot(right), N[i].dot(up), N[i].dot(fwd))
		var t := 0
		while t + 2 < I.size():
			_tri(view, vnorm, UV, I[t], I[t + 1], I[t + 2], base, timg, img, depth, focal, light, px_w, px_h)
			t += 3

static func _tri(view: PackedVector3Array, vnorm: PackedVector3Array, UV: PackedVector2Array, ia: int, ib: int, ic: int, col: Color, timg: Image, img: Image, depth: PackedFloat32Array, focal: float, light: Vector3, px_w: int, px_h: int) -> void:
	var a: Vector3 = view[ia]
	var b: Vector3 = view[ib]
	var c: Vector3 = view[ic]
	if a.z < 0.05 or b.z < 0.05 or c.z < 0.05:
		return
	var geo_n := (b - a).cross(c - a)
	if geo_n.length_squared() < 1e-12:
		return
	geo_n = geo_n.normalized()
	# A triangle facing away is the back of the cloth; the game's character material is
	# double sided and shades it with the flipped normal, so do the same instead of dropping it.
	# (Single-sided props simply get their far faces overdrawn by the near ones.)
	var has_n := vnorm.size() > ic
	var uva := Vector2.ZERO
	var uvb := Vector2.ZERO
	var uvc := Vector2.ZERO
	var has_uv := timg != null and UV.size() > ic
	if has_uv:
		uva = UV[ia]
		uvb = UV[ib]
		uvc = UV[ic]
	var ax := px_w * 0.5 + a.x * focal / a.z
	var ay := px_h * 0.5 - a.y * focal / a.z
	var bx := px_w * 0.5 + b.x * focal / b.z
	var by := px_h * 0.5 - b.y * focal / b.z
	var cx := px_w * 0.5 + c.x * focal / c.z
	var cy := px_h * 0.5 - c.y * focal / c.z
	var x0 := maxi(0, int(floor(minf(ax, minf(bx, cx)))))
	var x1 := mini(px_w - 1, int(ceil(maxf(ax, maxf(bx, cx)))))
	var y0 := maxi(0, int(floor(minf(ay, minf(by, cy)))))
	var y1 := mini(px_h - 1, int(ceil(maxf(ay, maxf(by, cy)))))
	if x1 < x0 or y1 < y0:
		return
	var area := (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
	if absf(area) < 1e-6:
		return
	var inv := 1.0 / area
	var iza := 1.0 / a.z
	var izb := 1.0 / b.z
	var izc := 1.0 / c.z
	for py in range(y0, y1 + 1):
		for px in range(x0, x1 + 1):
			var fx := px + 0.5
			var fy := py + 0.5
			var w0 := ((bx - fx) * (cy - fy) - (by - fy) * (cx - fx)) * inv
			var w1 := ((cx - fx) * (ay - fy) - (cy - fy) * (ax - fx)) * inv
			var w2 := 1.0 - w0 - w1
			if w0 < -0.001 or w1 < -0.001 or w2 < -0.001:
				continue
			var iz := w0 * iza + w1 * izb + w2 * izc
			if iz <= 0.0:
				continue
			var z := 1.0 / iz
			var idx := py * px_w + px
			if z >= depth[idx]:
				continue
			var alb := col
			if has_uv:
				var uv := (uva * w0 + uvb * w1 + uvc * w2) / z
				# Same perspective-correct interpolation the GPU does, then the atlas.
				var uv_n := (uva * w0 * iza + uvb * w1 * izb + uvc * w2 * izc) / iz
				alb = _sample(timg, uv_n)
				if alb.a < 0.35:
					continue
			var nrm := geo_n
			if has_n:
				nrm = (vnorm[ia] * w0 + vnorm[ib] * w1 + vnorm[ic] * w2)
				if nrm.length_squared() > 1e-12:
					nrm = nrm.normalized()
					if nrm.dot(geo_n) < 0.0:
						nrm = -nrm
			var ndl := clampf(nrm.dot(light) * 0.5 + 0.5, 0.0, 1.0)
			var dir := (a * w0 + b * w1 + c * w2)
			var ndv := 1.0
			if dir.length_squared() > 1e-9:
				ndv = clampf(nrm.dot(-dir.normalized()), 0.0, 1.0)
			var edge := pow(1.0 - ndv, 3.0)
			var fill := 0.34
			var rim := Vector3(0.30, 0.30, 0.30) * edge * 0.08
			var rgb := Color(
				clampf(alb.r * (fill + 0.95 * ndl) + rim.x, 0.0, 1.0),
				clampf(alb.g * (fill + 0.95 * ndl) + rim.y, 0.0, 1.0),
				clampf(alb.b * (fill + 0.95 * ndl) + rim.z, 0.0, 1.0))
			depth[idx] = z
			img.set_pixel(px, py, rgb)
