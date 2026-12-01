extends Node3D
# Hem cloth for Rukia's kimono skirt: a separate skinned mesh hung on its own spring
# skeleton, attached to the hips bone, so the skirt swings without deforming the body
# mesh (which is what happened when we rotated the skirt bones in place).
#
# Follows the ribbon.gd pattern: the original mesh is split into a rigid body mesh
# (no skirt, bound to the original skeleton) and a skinned hem mesh (bound to a new
# spring skeleton on the hips bone), and the original mesh is freed. This ensures
# ONLY the physics-driven hem cloth is rendered for the skirt.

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
var _cloth_mesh: MeshInstance3D = null

func build(model: Node3D, material: Material, body_skel: Skeleton3D) -> void:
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
	var is_skirt := _pick_skirt(arr, V)

	# Find hips bone transform to convert vertices to hips space
	var hips_offset := Vector3(0.0, 0.0, 0.0)
	if body_skel != null:
		var hips_idx := body_skel.find_bone("hips")
		if hips_idx >= 0:
			var pos := Vector3.ZERO
			var cur := hips_idx
			while cur >= 0:
				var rest := body_skel.get_bone_rest(cur)
				pos = rest.basis * pos + rest.origin
				cur = body_skel.get_bone_parent(cur)
			hips_offset = pos

	# Create a rigid body mesh (non-skirt vertices) bound to the original skeleton
	_rigid_mesh(mi, body_skel, arr, V, idx, is_skirt, material, T)

	# Attach to hips bone via BoneAttachment3D
	var holder: Node = self
	if body_skel != null:
		var hips_idx := body_skel.find_bone("hips")
		if hips_idx >= 0:
			var ba := BoneAttachment3D.new()
			ba.bone_name = "hips"
			body_skel.add_child(ba)
			holder = ba

	# Create the skinned hem mesh (skirt vertices) bound to spring skeleton on hips
	_skinned_mesh(holder, arr, V, idx, is_skirt, material, T, hips_offset)

	# Free the original mesh so only the new meshes render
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

func _rigid_mesh(original_mi: MeshInstance3D, body_skel: Skeleton3D, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, is_skirt: Dictionary, material: Material, T: Transform3D) -> void:
	# Create a mesh from non-skirt vertices, preserving skin data for animation.
	# Use original vertex positions (not baked) so the mesh is in skeleton-local space.
	var orig_verts := arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var orig_normals := arr[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var orig_tangents := arr[Mesh.ARRAY_TANGENT] as PackedFloat32Array
	var orig_uvs := arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var orig_indices := arr[Mesh.ARRAY_INDEX] as PackedInt32Array
	var orig_bones := arr[Mesh.ARRAY_BONES] as PackedInt32Array
	var orig_weights := arr[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()

	# Find non-skirt vertices
	var non_skirt_verts := []
	for i in V.size():
		if not is_skirt.get(i, false):
			non_skirt_verts.append(i)

	if non_skirt_verts.is_empty():
		return

	# Remap vertices: old index -> new index
	var remap := {}
	for i in non_skirt_verts.size():
		remap[non_skirt_verts[i]] = i

	# Collect triangle indices that only use non-skirt vertices
	var new_indices := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		var v0 = idx[t]
		var v1 = idx[t + 1]
		var v2 = idx[t + 2]
		if not is_skirt.get(v0, false) and not is_skirt.get(v1, false) and not is_skirt.get(v2, false):
			new_indices.append(remap[v0])
			new_indices.append(remap[v1])
			new_indices.append(remap[v2])

	if new_indices.size() < 3:
		return

	# Build vertex data using original (skeleton-local) positions
	for vi in non_skirt_verts:
		verts.append(orig_verts[vi])
		if orig_normals != null and vi < orig_normals.size():
			normals.append(orig_normals[vi])
		else:
			normals.append(Vector3.UP)
		if orig_uvs != null and vi < orig_uvs.size():
			uvs.append(orig_uvs[vi])
		else:
			uvs.append(Vector2.ZERO)

	# Build tangents
	if orig_tangents != null:
		for vi in non_skirt_verts:
			if vi * 4 + 3 < orig_tangents.size():
				tangents.append(orig_tangents[vi * 4])
				tangents.append(orig_tangents[vi * 4 + 1])
				tangents.append(orig_tangents[vi * 4 + 2])
				tangents.append(orig_tangents[vi * 4 + 3])
			else:
				tangents.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 1.0]))

	# Build skin data (copy from original)
	if orig_bones != null and orig_weights != null:
		for vi in non_skirt_verts:
			var b_start = vi * 4
			for j in 4:
				if b_start + j < orig_bones.size():
					bones.append(orig_bones[b_start + j])
					weights.append(orig_weights[b_start + j])

	# Create mesh
	var arrays := _arrays(verts, normals, tangents, uvs, new_indices)
	if bones.size() > 0:
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	# Create MeshInstance3D
	var rigid_mi := MeshInstance3D.new()
	rigid_mi.mesh = m
	if material != null:
		rigid_mi.material_override = material
	rigid_mi.name = "BodyOnly"

	# Bind to original skeleton
	if body_skel != null:
		body_skel.add_child(rigid_mi)
		rigid_mi.skin = original_mi.skin  # reuse original skin
		rigid_mi.skeleton = rigid_mi.get_path_to(body_skel)
	else:
		original_mi.get_parent().add_child(rigid_mi)

func _skinned_mesh(holder: Node, arr: Array, V: PackedVector3Array, idx: PackedInt32Array, is_skirt: Dictionary, material: Material, T: Transform3D, hips_offset: Vector3) -> void:
	var silk := []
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

	var pivots := PackedVector3Array()
	pivots.append(Vector3(0.0, high - hips_offset.y, 0.0))   # waist (top, pinned)
	for s in range(1, SEGMENTS + 1):
		pivots.append(Vector3(0.0, lerpf(high, low, float(s) / float(SEGMENTS)) - hips_offset.y, 0.0))

	var space := Node3D.new()
	space.name = "HemRig"
	holder.add_child(space)
	space.transform = Transform3D.IDENTITY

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
			verts.append(V[vi] - hips_offset)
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
	_cloth_mesh = MeshInstance3D.new()
	_cloth_mesh.mesh = m
	if material != null:
		_cloth_mesh.material_override = material
	_cloth_mesh.scale = Vector3.ONE * 1.005
	space.add_child(_cloth_mesh)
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
	var origin := _cloth_mesh.global_position if _cloth_mesh != null else global_position
	_phase += delta * 3.1
	if not _started:
		_started = true
		_last_origin = origin
		return
	var step := (origin - _last_origin) / delta
	_last_origin = origin
	var speed := step.length()
	var inv := (_cloth_mesh.global_transform.basis if _cloth_mesh != null else global_transform.basis).inverse()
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
