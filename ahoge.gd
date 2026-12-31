extends Object
# Both of Rukia's models have the ahoge sculpted as part of the hair, with no bone of its own.
# This adds two bones at the end of the skeleton (so no existing bone number changes) and hands
# them only the hair that sticks out above the top of her head. The model files are not edited.

const SHAPES := {
	# base of the strand, height of its middle, and the box it sits in (model units)
	"reaper": {"base": Vector3(0.012, 0.455, 0.022), "mid": 0.473, "x": Vector2(-0.036, 0.048), "z": Vector2(-0.008, 0.042)},
	"school": {"base": Vector3(0.016, 0.498, 0.018), "mid": 0.515, "x": Vector2(-0.022, 0.053), "z": Vector2(-0.014, 0.047)},
}
const BONES := ["ahoge.1", "ahoge.2"]

static func add(id: String, body: Node, skel: Skeleton3D) -> bool:
	var head := skel.find_bone("head")
	if head < 0 or not SHAPES.has(id) or skel.find_bone(BONES[0]) >= 0:
		return false
	var shape: Dictionary = SHAPES[id]
	var base: Vector3 = shape["base"]
	var mid := Vector3(base.x + 0.006, shape["mid"], base.z)

	var head_rest := skel.get_bone_global_rest(head)
	var one_rest := Transform3D(Basis(), base)
	var two_rest := Transform3D(Basis(), mid)
	var one := _new_bone(skel, BONES[0], head, head_rest.affine_inverse() * one_rest)
	var two := _new_bone(skel, BONES[1], one, one_rest.affine_inverse() * two_rest)

	for c in body.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		var src := mi.mesh as ArrayMesh
		if src == null or mi.skin == null:
			continue
		var skin := mi.skin.duplicate() as Skin
		var bind_one := skin.get_bind_count()
		skin.add_bind(one, one_rest.affine_inverse())
		skin.set_bind_name(bind_one, BONES[0])
		skin.add_bind(two, two_rest.affine_inverse())
		skin.set_bind_name(bind_one + 1, BONES[1])
		var head_bind := _bind_of(skin, skel, head)
		var out := ArrayMesh.new()
		for s in src.get_surface_count():
			var arrays := src.surface_get_arrays(s)
			_reweight(arrays, shape, head_bind, bind_one)
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(s, src.surface_get_material(s))
		mi.mesh = out
		mi.skin = skin
	return true

static func _new_bone(skel: Skeleton3D, bone_name: String, parent: int, rest: Transform3D) -> int:
	var idx := skel.get_bone_count()
	skel.add_bone(bone_name)
	skel.set_bone_parent(idx, parent)
	skel.set_bone_rest(idx, rest)
	skel.reset_bone_pose(idx)
	return idx

static func _bind_of(skin: Skin, skel: Skeleton3D, bone: int) -> int:
	for b in skin.get_bind_count():
		if skin.get_bind_name(b) == skel.get_bone_name(bone) or (skin.get_bind_name(b) == &"" and skin.get_bind_bone(b) == bone):
			return b
	return -1

static func _reweight(arrays: Array, shape: Dictionary, head_bind: int, bind_one: int) -> void:
	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones := arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights := arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	if head_bind < 0 or bones == null or weights == null or bones.size() != verts.size() * 4:
		return
	var base: Vector3 = shape["base"]
	var mid: float = shape["mid"]
	var box_x: Vector2 = shape["x"]
	var box_z: Vector2 = shape["z"]
	for v in verts.size():
		var p := verts[v]
		if p.y <= base.y or p.x < box_x.x or p.x > box_x.y or p.z < box_z.x or p.z > box_z.y:
			continue
		var on_head := 0.0
		for k in 4:
			if bones[v * 4 + k] == head_bind:
				on_head += weights[v * 4 + k]
		if on_head < 0.9:
			continue
		var w := smoothstep(base.y, base.y + 0.012, p.y)
		var tip := smoothstep(mid - 0.004, mid + 0.012, p.y)
		var put_bones := [head_bind, bind_one, bind_one + 1, 0]
		var put_weights := [1.0 - w, w * (1.0 - tip), w * tip, 0.0]
		for k in 4:
			bones[v * 4 + k] = put_bones[k]
			weights[v * 4 + k] = put_weights[k]
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
