extends Node3D
# --- Sode no Shirayuki's silk ribbon -------------------------------------------
# The sword export is a single surface: blade, guard, handle and the long white silk ribbon that is
# tied at the guard, spirals down the blade and flies off in an arc past the pommel. All of that was
# one rigid piece, so the ribbon stood there like bent wire no matter how she moved.
#
# This splits the ribbon off the blade and hangs it on two little chains of pivots, one running down
# the coil and one up the loose end, both tied at the point where the silk meets the guard. Each
# pivot is spring-loaded, so the silk lags behind the hand, hangs with gravity, trails when she runs
# and whips through a swing. Blade, guard and handle keep their original geometry and stay rigid.
#
# The export is not one connected strip - it is dozens of small pieces - so "distance along the
# ribbon" cannot be walked over the mesh. Height along the sword is used instead: the ribbon is
# sorted by how far it is from the knot, which is what a hanging chain of pivots needs.

const SEGMENTS := 5          # pivots per chain (down the coil, up the loose arc)
const STIFFNESS := 26.0      # how hard each pivot pulls back to its bend target
const DAMPING := 5.5         # how fast that motion dies out
const TILT := 0.42           # radians of bend at the free end for a full push
const GRAVITY_PULL := 0.50   # how much the ribbon hangs off the blade
const TRAIL := 0.75          # how hard it drags behind when she runs
const DRAG := 0.35           # how hard cornering throws it outward
const IDLE_SWAY := 0.14      # a slow drift, so the coil breathes even when she stands still
const MAX_BEND := 0.70       # never fold the ribbon back through the blade
const RIBBON_RADIUS := 0.10  # model units off the blade's centre line before a piece is ribbon

var _skel: Skeleton3D = null
var _chains: Array = []                # [[bone indices down], [bone indices up]]
var _springs: Array = []               # per chain, per pivot: x = tilt about X, y = tilt about Z
var _speeds: Array = []
var _last_origin := Vector3.ZERO
var _travel := Vector3.ZERO            # last frame's direction of travel, in ribbon space
var _phase := 0.0
var _started := false

func build(model: Node3D, material: Material) -> void:
	var mi := _find_mesh(model)
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() < 1:
		return
	var arr := mi.mesh.surface_get_arrays(0)
	if arr.size() < Mesh.ARRAY_MAX or arr[Mesh.ARRAY_VERTEX] == null:
		return
	# Bake into the model root's space, so "how far off the blade's centre line" is a usable test for
	# the ribbon no matter how the export nests its nodes.
	var T := _to_root(mi, model)
	var V := _baked_verts(arr[Mesh.ARRAY_VERTEX], T)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array()
		for i in V.size():
			idx.append(i)
	var ribbon := _pick_ribbon(V, idx)
	if ribbon.is_empty():
		return

	var space := Node3D.new()
	space.name = "RibbonRig"
	model.add_child(space)
	space.transform = Transform3D.IDENTITY

	_rigid_mesh(space, arr, V, idx, ribbon, material, T)
	_skinned_mesh(space, arr, V, idx, ribbon, material, T)
	mi.queue_free()

func _to_root(n: Node, root: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var walk := n
	while walk != null and walk != root:
		if walk is Node3D:
			t = (walk as Node3D).transform * t
		walk = walk.get_parent()
	return t

func _find_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var found := _find_mesh(c)
		if found != null:
			return found
	return null

func _baked_verts(V: PackedVector3Array, T: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(V.size())
	for i in V.size():
		out[i] = T * V[i]
	return out

# --- Which vertices are the ribbon --------------------------------------------

func _pick_ribbon(V: PackedVector3Array, idx: PackedInt32Array) -> Dictionary:
	# Pieces of the model, grouped by connectivity. A piece whose centre sits well off the blade's
	# centre line is silk; a thin plate crossing that line is the guard and stays rigid.
	var parent := PackedInt32Array()
	parent.resize(V.size())
	for i in V.size():
		parent[i] = i
	for t in range(0, idx.size(), 3):
		_union(parent, idx[t], idx[t + 1])
		_union(parent, idx[t + 1], idx[t + 2])
	var groups := {}
	for i in V.size():
		var r := _find(parent, i)
		if not groups.has(r):
			groups[r] = []
		(groups[r] as Array).append(i)
	var axis := _blade_axis(V)
	var is_ribbon := {}
	var out := {}
	for k in groups:
		var list: Array = groups[k]
		var box := AABB(V[list[0]], Vector3.ZERO)
		var radial := 0.0
		for i in list:
			box = box.expand(V[i])
			radial += Vector2(V[i].x - axis.x, V[i].z - axis.y).length()
		radial /= float(list.size())
		var size := box.size
		var guard := size.y < 0.05 and maxf(size.x, size.z) > 0.25
		var silk := radial > RIBBON_RADIUS and not guard
		is_ribbon[k] = silk
		for i in list:
			out[i] = silk
	return out

func _blade_axis(V: PackedVector3Array) -> Vector2:
	# The blade is most of the model, so the mean of its vertices is its centre line.
	var sx := 0.0
	var sz := 0.0
	for v in V:
		sx += v.x
		sz += v.z
	var n := maxf(float(V.size()), 1.0)
	return Vector2(sx / n, sz / n)

# --- The two meshes -----------------------------------------------------------

func _rigid_mesh(space: Node3D, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, ribbon: Dictionary, material: Material, T: Transform3D) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var remap := {}
	for t in range(0, idx.size(), 3):
		if ribbon.get(idx[t], false):
			continue
		for q in 3:
			var vi := idx[t + q]
			if remap.has(vi):
				indices.append(remap[vi])
				continue
			remap[vi] = verts.size()
			indices.append(verts.size())
			verts.append(V[vi])
			normals.append(_normal(arr, vi, T))
			tangents.append_array(_tangent(arr, vi, T))
			uvs.append(_uv(arr, vi))
	if verts.is_empty():
		return
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(verts, normals, tangents, uvs, indices))
	_attach(space, m, material)

func _skinned_mesh(space: Node3D, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, ribbon: Dictionary, material: Material, T: Transform3D) -> void:
	var silk := []
	var axis := _blade_axis(V)
	var knot := -1
	var knot_r := INF
	for i in V.size():
		if not ribbon.get(i, false):
			continue
		silk.append(i)
		var r := Vector2(V[i].x - axis.x, V[i].z - axis.y).length()
		if r < knot_r:
			knot_r = r
			knot = i
	if knot < 0:
		return
	var y0 := V[knot].y
	var low := y0
	var high := y0
	for i in silk:
		low = minf(low, V[i].y)
		high = maxf(high, V[i].y)

	# Bone 0 is the knot. Then one chain runs down the coil and one up the loose arc, both hanging
	# off bone 0, so the silk is pinned where it is tied and free everywhere else.
	var pivots := PackedVector3Array([V[knot]])
	for s in range(1, SEGMENTS + 1):
		pivots.append(_nearest_y(V, silk, lerpf(y0, low, float(s) / float(SEGMENTS))))
	for s in range(1, SEGMENTS + 1):
		pivots.append(_nearest_y(V, silk, lerpf(y0, high, float(s) / float(SEGMENTS))))

	_skel = Skeleton3D.new()
	_skel.name = "RibbonSkeleton"
	space.add_child(_skel)
	for b in pivots.size():
		_skel.add_bone("silk_%d" % b)
	for b in range(1, pivots.size()):
		var parent := 0
		if b > SEGMENTS and b > SEGMENTS + 1:
			parent = b - 1
		elif b <= SEGMENTS:
			parent = b - 1
		_skel.set_bone_parent(b, parent)
	for b in pivots.size():
		# Godot keeps rests parent-relative, so this is the step from the parent pivot.
		var above: Vector3 = pivots[_skel.get_bone_parent(b)] if b > 0 else Vector3.ZERO
		_skel.set_bone_rest(b, Transform3D(Basis(), pivots[b] - above))
	var skin := Skin.new()
	for b in pivots.size():
		skin.add_bind(b, Transform3D(Basis(), pivots[b]).affine_inverse())
	_chains = [[], []]
	for s in range(1, SEGMENTS + 1):
		(_chains[0] as Array).append(s)
		(_chains[1] as Array).append(SEGMENTS + s)
	_springs = [[], []]
	_speeds = [[], []]
	for c in 2:
		for s in SEGMENTS:
			(_springs[c] as Array).append(Vector2.ZERO)
			(_speeds[c] as Array).append(Vector2.ZERO)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var remap := {}
	for t in range(0, idx.size(), 3):
		if not ribbon.get(idx[t], false):
			continue
		for q in 3:
			var vi := idx[t + q]
			if remap.has(vi):
				indices.append(remap[vi])
				continue
			remap[vi] = verts.size()
			indices.append(verts.size())
			verts.append(V[vi])
			normals.append(_normal(arr, vi, T))
			tangents.append_array(_tangent(arr, vi, T))
			uvs.append(_uv(arr, vi))
			var dy := V[vi].y - y0
			var span := y0 - low if dy < 0.0 else high - y0
			var f := clampf(absf(dy) / maxf(span, 0.0001), 0.0, 1.0) * float(SEGMENTS)
			var k := clampi(int(floor(f)), 0, SEGMENTS - 1)
			var w: float = f - floorf(f)
			var first := 1 if dy < 0.0 else SEGMENTS + 1
			var b0 := 0 if k == 0 else first + k - 1
			var b1 := first + k
			bones.append_array(PackedInt32Array([b0, b1, b0, b0]))
			weights.append_array(PackedFloat32Array([1.0 - w, w, 0.0, 0.0]))
	if verts.is_empty():
		return

	var arrays := _arrays(verts, normals, tangents, uvs, indices)
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := _attach(space, m, material)
	mi.skin = skin
	mi.skeleton = mi.get_path_to(_skel)

func _nearest_y(V: PackedVector3Array, silk: Array, y: float) -> Vector3:
	var best := -1
	var best_d := INF
	for i in silk:
		var d := absf(V[i].y - y)
		if d < best_d:
			best_d = d
			best = i
	return V[best] if best >= 0 else Vector3.ZERO

func _arrays(verts: PackedVector3Array, normals: PackedVector3Array, tangents: PackedFloat32Array, uvs: PackedVector2Array, indices: PackedInt32Array) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	if tangents.size() == verts.size() * 4:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays

func _attach(space: Node3D, m: ArrayMesh, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	if material != null:
		mi.material_override = material
	space.add_child(mi)
	return mi

func _normal(arr: Array, i: int, T: Transform3D) -> Vector3:
	if arr[Mesh.ARRAY_NORMAL] == null:
		return Vector3.UP
	return (T.basis * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array)[i]).normalized()

func _tangent(arr: Array, i: int, T: Transform3D) -> PackedFloat32Array:
	if arr.size() <= Mesh.ARRAY_TANGENT or arr[Mesh.ARRAY_TANGENT] == null:
		return PackedFloat32Array([1.0, 0.0, 0.0, 1.0])
	var t: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT]
	var v := (T.basis * Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])).normalized()
	return PackedFloat32Array([v.x, v.y, v.z, t[i * 4 + 3]])

func _uv(arr: Array, i: int) -> Vector2:
	if arr.size() <= Mesh.ARRAY_TEX_UV or arr[Mesh.ARRAY_TEX_UV] == null:
		return Vector2.ZERO
	return (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[i]

# --- Springs ------------------------------------------------------------------

func _process(delta: float) -> void:
	if _skel == null or delta <= 0.0:
		return
	_bend(delta)

func _bend(delta: float) -> void:
	var origin := global_position
	_phase += delta * 3.1
	if not _started:
		_started = true
		_last_origin = origin
		return
	# Everything is worked out in the ribbon's own space, so the answer does not change as she turns
	# or as the hand swings the sword.
	var step := (origin - _last_origin) / delta
	_last_origin = origin
	var speed := step.length()
	var inv := global_transform.basis.inverse()
	var travel := Vector3.ZERO
	if speed > 0.05:
		travel = (inv * step).normalized()
	var turn := (travel - _travel) / maxf(delta, 0.0001)
	_travel = travel
	var gravity := (inv * Vector3.DOWN).normalized()
	# Only the part of gravity across the ribbon can bend it - along the blade it would only compress.
	var push := Vector3(gravity.x, 0.0, gravity.z) * GRAVITY_PULL
	push += Vector3(-travel.x, 0.0, -travel.z) * clampf(speed * TRAIL, 0.0, 1.4)
	push += Vector3(-turn.x, 0.0, -turn.z).limit_length(1.5) * DRAG
	push += Vector3(sin(_phase), 0.0, cos(_phase * 0.77)) * IDLE_SWAY
	var target := Vector2(push.z, -push.x)
	for c in _chains.size():
		var bones: Array = _chains[c]
		var n := bones.size()
		for k in n:
			var share := float(k + 1) / float(n)
			var want := (target * TILT * share).limit_length(MAX_BEND)
			var springs: Array = _springs[c]
			var speeds: Array = _speeds[c]
			var v: Vector2 = speeds[k]
			v += (want - (springs[k] as Vector2)) * STIFFNESS * delta
			v *= exp(-DAMPING * delta)
			speeds[k] = v
			var a: Vector2 = ((springs[k] as Vector2) + v * delta).limit_length(MAX_BEND)
			springs[k] = a
			var q := Quaternion(Vector3.RIGHT, a.x) * Quaternion(Vector3.BACK, a.y)
			_skel.set_bone_pose_rotation(int(bones[k]), q)

# --- Connectivity -------------------------------------------------------------

func _find(p: PackedInt32Array, a: int) -> int:
	while p[a] != a:
		p[a] = p[p[a]]
		a = p[a]
	return a

func _union(p: PackedInt32Array, a: int, b: int) -> void:
	var ra := _find(p, a)
	var rb := _find(p, b)
	if ra != rb:
		p[ra] = rb
