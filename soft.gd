extends Node
# --- Headless preview renderer ------------------------------------------------
# This machine has no display for Godot to render into, and no GPU driver, so the usual
# "run the game and screenshot it" check is not available here. This file rasterises a scene
# into an Image by hand instead: gather every visible mesh, project its triangles through a
# simple pinhole camera, z-buffer them and flat-shade with one directional light. It is only a
# preview - no textures, no shadows, soft bevels become flat - but it is enough to see whether a
# sword points the right way or a pose is broken. `Image.save_png` works headless, so the result
# is a real file.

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
	if n is MeshInstance3D and n.visible and n.mesh != null:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out

static func _albedo(mi: MeshInstance3D, surf: int) -> Color:
	var m: Material = mi.get_active_material(surf)
	if m == null and mi.material_override != null:
		m = mi.material_override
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
			if v is Texture2D:
				return _tex_avg(v)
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

static func _raster_mesh(mi: MeshInstance3D, img: Image, depth: PackedFloat32Array, eye: Vector3, fwd: Vector3, right: Vector3, up: Vector3, focal: float, light: Vector3, px_w: int, px_h: int) -> void:
	var xf := mi.global_transform
	for s in mi.mesh.get_surface_count():
		var arr := mi.mesh.surface_get_arrays(s)
		if arr.size() < 9:
			continue
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var I: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if I.is_empty():
			I = PackedInt32Array()
			for i in V.size():
				I.append(i)
		var base := _albedo(mi, s)
		var view := PackedVector3Array()
		view.resize(V.size())
		for i in V.size():
			var p: Vector3 = xf * V[i]
			var d: Vector3 = p - eye
			view[i] = Vector3(d.dot(right), d.dot(up), d.dot(fwd))
		var t := 0
		while t + 2 < I.size():
			_tri(view[I[t]], view[I[t + 1]], view[I[t + 2]], base, img, depth, focal, light, px_w, px_h)
			t += 3

static func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color, img: Image, depth: PackedFloat32Array, focal: float, light: Vector3, px_w: int, px_h: int) -> void:
	if a.z < 0.05 or b.z < 0.05 or c.z < 0.05:
		return
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var shade := 0.35 + 0.65 * absf(n.dot(light))
	var rgb := Color(col.r * shade, col.g * shade, col.b * shade)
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
			if z < depth[idx]:
				depth[idx] = z
				img.set_pixel(px, py, rgb)
