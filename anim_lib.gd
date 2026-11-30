extends Node
# --- Animation helpers ---------------------------------------------------------
# Every rigged character builds its clips from this file instead of shipping a pile of
# hand-authored animation resources. One thing matters when writing keys: each bone has its own
# rest orientation, so a raw bone-local rotation means something different on a thigh than on an
# arm. Clips here are written in *character space* instead - X is sideways, Y is up and Z is
# forward - and converted to bone space on the way in, so "swing the leg forward" is the same
# number for every limb, and a rig change (or a bone roll) never silently flips an animation.
#
# A clip spec looks like:
#   {"len": 1.2, "loop": true, "tracks": [
#       {"bone": "thigh.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.3, Vector3(-30, 0, 0)]]},
#       {"bone": "hips",    "pos": [[0.0, Vector3.ZERO], [0.3, Vector3(0, -0.04, 0)]]}]}
# Positions are offsets from the bone's rest position, in bone space.

static func local_rot(skel: Skeleton3D, bone: String, euler_deg: Vector3) -> Quaternion:
	return local_basis(skel, bone, Basis.from_euler(euler_deg * (PI / 180.0)))

static func local_quat(skel: Skeleton3D, bone: String, world: Quaternion) -> Quaternion:
	return local_basis(skel, bone, Basis(world))

static func rest_quat(skel: Skeleton3D, bone: String) -> Quaternion:
	# The rotation that means "this bone stays in its rest pose". A rotation track replaces the bone's
	# rest rotation instead of adding to it, so this is the rest basis, *not* identity: several bones
	# in these rigs are modelled upside down (the thighs sit at 180 degrees), and an identity key
	# snapped them into a flip.
	var idx := skel.find_bone(bone)
	if idx < 0:
		return Quaternion.IDENTITY
	return skel.get_bone_rest(idx).basis.orthonormalized().get_rotation_quaternion()

static func local_basis(skel: Skeleton3D, bone: String, world: Basis) -> Quaternion:
	# Turn a rotation expressed in character space (X sideways, Y up, Z forward) into the value a
	# rotation track has to hold for that bone.
	#
	# A rotation track *replaces* the bone's rest rotation rather than adding to it, so the result has
	# to keep the bone's own rest rotation, and to put the character-space turn in the right place the
	# parent chain's rest orientation has to be divided out first. Both parts were missing before: a
	# clip saying "thigh: no change" wrote identity, which erased the thigh's 180 degree rest flip and
	# folded her legs up over her hips.
	var idx := skel.find_bone(bone)
	if idx < 0:
		return Quaternion.IDENTITY
	var rest := skel.get_bone_rest(idx).basis.orthonormalized()
	var parent := skel.get_bone_parent(idx)
	var above := Basis.IDENTITY
	if parent >= 0:
		above = skel.get_bone_global_rest(parent).basis.orthonormalized()
	return (above.inverse() * world * above * rest).get_rotation_quaternion()

static func clip(skel: Skeleton3D, skel_path: String, spec: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = maxf(float(spec.get("len", 1.0)), 0.05)
	a.loop_mode = Animation.LOOP_LINEAR if bool(spec.get("loop", true)) else Animation.LOOP_NONE
	for t in spec.get("tracks", []):
		var bone := String(t.get("bone", ""))
		var idx := skel.find_bone(bone)
		if idx < 0:
			push_warning("clip: no bone '%s'" % bone)
			continue
		var base := "%s:%s" % [skel_path, bone]
		if t.has("rot"):
			var rt := a.add_track(Animation.TYPE_ROTATION_3D)
			a.track_set_path(rt, NodePath(base))
			a.track_set_interpolation_type(rt, Animation.INTERPOLATION_CUBIC)
			for key in t["rot"]:
				a.rotation_track_insert_key(rt, float(key[0]), local_rot(skel, bone, key[1]))
		if t.has("pos"):
			var pt := a.add_track(Animation.TYPE_POSITION_3D)
			a.track_set_path(pt, NodePath(base))
			a.track_set_interpolation_type(pt, Animation.INTERPOLATION_CUBIC)
			# Clips say things like "drop the hips by 4 cm", but a bone's pose position is measured
			# from its parent, so the rest position has to be added back. Without it a key of 0.045
			# replaced the hips' real height, the body collapsed onto the floor and she walked with
			# her legs buried in the ground.
			var rest_origin := skel.get_bone_rest(idx).origin
			for key in t["pos"]:
				a.position_track_insert_key(pt, float(key[0]), rest_origin + (key[1] as Vector3))
	return a

static func make_player(parent: Node, skel: Skeleton3D, clips: Dictionary) -> AnimationPlayer:
	# Track paths are relative to the AnimationPlayer's own parent, so the player is parked next
	# to the body and the skeleton path is measured from there.
	var p := AnimationPlayer.new()
	p.name = "Anim"
	parent.add_child(p)
	var lib := AnimationLibrary.new()
	var skel_path := String(parent.get_path_to(skel))
	for name in clips:
		lib.add_animation(name, clip(skel, skel_path, clips[name]))
	_neutralise_missing_tracks(lib, clips, skel, skel_path)
	p.add_animation_library("", lib)
	return p

static func _neutralise_missing_tracks(lib: AnimationLibrary, clips: Dictionary, skel: Skeleton3D, skel_path: String) -> void:
	# A clip only writes the bones it mentions; every other bone keeps whatever pose the previous
	# clip left behind. That is how a run's bent elbows or a wave's raised arm used to survive into
	# idle and splay the sleeves. Give every clip an explicit rest key for every animated bone.
	var bones := {}
	for name in clips:
		for t in clips[name].get("tracks", []):
			if t.has("rot"):
				bones[String(t.get("bone", ""))] = true
	for name in clips:
		var a := lib.get_animation(name)
		for bone in bones:
			var path := NodePath("%s:%s" % [skel_path, String(bone)])
			var found := false
			for i in a.get_track_count():
				if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and a.track_get_path(i) == path:
					found = true
					break
			if not found:
				var rt := a.add_track(Animation.TYPE_ROTATION_3D)
				a.track_set_path(rt, path)
				a.track_set_interpolation_type(rt, Animation.INTERPOLATION_LINEAR)
				a.rotation_track_insert_key(rt, 0.0, rest_quat(skel, String(bone)))
