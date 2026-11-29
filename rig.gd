extends Node
# --- Part rigs for the code-built creatures -------------------------------------
# The Hollows and the floor guardians are assembled from loose MeshInstance3D parts, so they get a
# real Skeleton3D the same way an imported character does: a small bone table is built at the
# creature's own proportions, every part is reparented onto the bone it belongs to, and the
# AnimationPlayer then drives bones instead of moving whole models about.

static func make_skeleton(parent: Node3D, defs: Array) -> Skeleton3D:
	var s := Skeleton3D.new()
	s.name = "Rig"
	parent.add_child(s)
	var by_name := {}
	for d in defs:
		var i := s.add_bone(String(d["name"]))
		by_name[d["name"]] = i
		if d.get("parent", "") != "":
			s.set_bone_parent(i, int(by_name[d["parent"]]))
		var head: Vector3 = d["head"]
		var tail: Vector3 = d["tail"]
		var up := (tail - head)
		if up.length() < 0.001:
			up = Vector3.UP
		up = up.normalized()
		var origin := head
		if d.get("parent", "") != "":
			var pdef: Dictionary = defs[s.get_bone_parent(i)]
			origin = head - (pdef["head"] as Vector3)
		s.set_bone_rest(i, Transform3D(Basis(Quaternion(Vector3.UP, up)), origin))
	return s

static func attach_parts(model: Node3D, skel: Skeleton3D, defs: Array, skip: Array = []) -> void:
	# One BoneAttachment3D per bone, created on demand; parts keep their place because the offset is
	# converted into the bone's own space before reparenting.
	var holders := {}
	var parts: Array[MeshInstance3D] = []
	_collect(model, parts)
	for mi in parts:
		if skip.has(mi.name):
			continue
		var pos := mi.position
		var best := 0
		var best_d := INF
		for i in defs.size():
			var d: Dictionary = defs[i]
			var a: Vector3 = d["head"]
			var b: Vector3 = d["tail"]
			var dist := pos.distance_to(Geometry3D.get_closest_point_to_segment(pos, a, b))
			if dist < best_d:
				best_d = dist
				best = i
		var bone := String(defs[best]["name"])
		var holder: BoneAttachment3D = holders.get(bone, null)
		if holder == null:
			holder = BoneAttachment3D.new()
			holder.name = "Bone_" + bone
			holder.bone_name = bone
			skel.add_child(holder)
			holders[bone] = holder
		var rest := skel.get_bone_rest(skel.find_bone(bone))
		mi.get_parent().remove_child(mi)
		mi.position = rest.basis.inverse() * (pos - rest.origin)
		holder.add_child(mi)

static func _collect(n: Node, out: Array[MeshInstance3D]) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			out.append(c)
		_collect(c, out)
