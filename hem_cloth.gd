extends Node3D
# Hem cloth for Rukia's kimono skirt: a separate skinned mesh hung on its own spring
# skeleton, so the hem swings without deforming the body mesh (which is what happened
# when we rotated the skirt bones in place).

const SKIRT_BONES := [19, 23, 24, 25]   # skirt.L/R/F/B in the reaper skeleton
const SEGMENTS := 4                      # pivot rings from waist to hem
const STIFFNESS := 20.0
const DAMPING := 4.0
const TILT := 0.35
const GRAVITY_PULL := 0.40
const TRAIL := 0.60
const DRAG := 0.25
const IDLE_SWAY := 0.10
const MAX_BEND := 0.50

var _skel: Skeleton3D = null
var _chains: Array = []
var _springs: Array = []
var _speeds: Array = []
var _last_origin := Vector3.ZERO
var _travel := Vector3.ZERO
var _phase := 0.0
var _started := false
var _body_mesh: MeshInstance3D = null
var _cloth_mesh: MeshInstance3D = null

func build(model: Node3D, material: Material) -> void:
	var mi := _find_mesh(model)
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() < 1:
		return
	var arr := mi.mesh.surface_get_arrays(0)
	if arr.size() < Mesh.ARRAY_MAX or arr[Mesh.ARRAY_VERTEX] == null:
		return
	var T := _to_root(mi, model)
	var V := _baked_verts(arr[Mesh.ARRAY_VERTEX], T)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array()
		for i in V.size():
			idx.append(i)
	# Determine which vertices are skirt (weighted to SKIRT_BONES)
	var is_skirt := _pick_skirt(arr, V)
	# Split into body (rigid) and skirt (cloth)
	var space := Node3D.new()
	space.name = "HemRig"
	model.add_child(space)
	space.transform = Transform3D.IDENTITY
	# Keep the original mesh (animated) and add a separate cloth mesh on top.
	# The cloth mesh is slightly scaled up to avoid z-fighting with the original.
	_skinned_mesh(space, arr, V, idx, is_skirt, material, T)
	if _cloth_mesh != null:
		_cloth_mesh.scale = Vector3.ONE * 1.005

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

func _pick_skirt(arr: Array, V: PackedVector3Array) -> Dictionary:
	var out := {}
	if arr[Mesh.ARRAY_BONES] == null:
		return out
	var bones_arr := arr[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights_arr := arr[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	var n_verts := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for vi in n_verts:
		var is_s := false
		for j in 4:
			var bi := bones_arr[vi * 4 + j]
			var w := weights_arr[vi * 4 + j]
			if w > 0.3 and SKIRT_BONES.has(bi):
				is_s = true
				break
		out[vi] = is_s
	return out

func _rigid_mesh(space: Node3D, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, is_skirt: Dictionary, material: Material, T: Transform3D) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var remap := {}
	for t in range(0, idx.size(), 3):
		if is_skirt.get(idx[t], false):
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
	_body_mesh = _attach(space, m, material)

func _skinned_mesh(space: Node3D, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, is_skirt: Dictionary, material: Material, T: Transform3D) -> void:
	var silk := []
	var y0 := 0.0
	var low := INF
	var high := -INF
	for i in V.size():
		if not is_skirt.get(i, false):
			continue
		silk.append(i)
		low = minf(low, V[i].y)
		high = maxf(high, V[i].y)
	if silk.is_empty():
		return
	y0 = (low + high) * 0.5
	# Create pivots along the vertical axis
	var pivots := PackedVector3Array()
	pivots.append(Vector3(0.0, high, 0.0))   # waist (top, pinned)
	for s in range(1, SEGMENTS + 1):
		pivots.append(Vector3(0.0, lerpf(high, low, float(s) / float(SEGMENTS)), 0.0))
	_skel = Skeleton3D.new()
	_skel.name = "HemSkeleton"
	space.add_child(_skel)
	for b in pivots.size():
		_skel.add_bone("hem_%d" % b)
	for b in range(1, pivots.size()):
		_skel.set_bone_parent(b, b - 1)
	for b in pivots.size():
		var above: Vector3 = pivots[_skel.get_bone_parent(b)] if b > 0 else Vector3.ZERO
		_skel.set_bone_rest(b, Transform3D(Basis(), pivots[b] - above))
	var skin := Skin.new()
	for b in pivots.size():
		skin.add_bind(b, Transform3D(Basis(), pivots[b]).affine_inverse())
	_chains = [[]]
	for s in range(1, SEGMENTS + 1):
		(_chains[0] as Array).append(s)
	_springs = [[]]
	_speeds = [[]]
	for s in SEGMENTS:
		(_springs[0] as Array).append(Vector2.ZERO)
		(_speeds[0] as Array).append(Vector2.ZERO)
	# Build the skinned mesh
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var remap := {}
	for t in range(0, idx.size(), 3):
		if not is_skirt.get(idx[t], false):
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
			var f := clampf((high - V[vi].y) / maxf(high - low, 0.0001), 0.0, 1.0) * float(SEGMENTS)
			var k := clampi(int(floor(f)), 0, SEGMENTS - 1)
			var w: float = f - floorf(f)
			var b0 := 0 if k == 0 else k
			var b1 := k + 1
			if b1 > SEGMENTS:
				b1 = SEGMENTS
			bones.append_array(PackedInt32Array([b0, b1, 0, 0]))
			weights.append_array(PackedFloat32Array([1.0 - w, w, 0.0, 0.0]))
	if verts.is_empty():
		return
	var arrays := _arrays(verts, normals, tangents, uvs, indices)
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_cloth_mesh = _attach(space, m, material)
	_cloth_mesh.skin = skin
	_cloth_mesh.skeleton = _cloth_mesh.get_path_to(_skel)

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
	var push := Vector3(gravity.x, 0.0, gravity.z) * GRAVITY_PULL
	push += Vector3(-travel.x, 0.0, -travel.z) * clampf(speed * TRAIL, 0.0, 1.4)
	push += Vector3(-turn.x, 0.0, -turn.z).limit_length(1.5) * DRAG
	push += Vector3(sin(_phase), 0.0, cos(_phase * 0.77)) * IDLE_SWAY
	var target := Vector2(push.z, -push.x)
	var bones: Array = _chains[0]
	var n := bones.size()
	for k in n:
		var share := float(k + 1) / float(n)
		var want := (target * TILT * share).limit_length(MAX_BEND)
		var springs: Array = _springs[0]
		var speeds: Array = _speeds[0]
		var v: Vector2 = speeds[k]
		v += (want - (springs[k] as Vector2)) * STIFFNESS * delta
		v *= exp(-DAMPING * delta)
		speeds[k] = v
		var a: Vector2 = ((springs[k] as Vector2) + v * delta).limit_length(MAX_BEND)
		springs[k] = a
		var q := Quaternion(Vector3.RIGHT, a.x) * Quaternion(Vector3.BACK, a.y)
		_skel.set_bone_pose_rotation(int(bones[k]), q)
