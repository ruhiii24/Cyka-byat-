extends SkeletonModifier3D
# Springy bone chains (Coco's tail, Rukia's ahoge). It runs after the animation and after the other
# modifiers: each bone's far end carries a weight in world space that lags, overshoots and settles,
# pulled back toward wherever the animation is holding it. Nothing is written into the clips.

const STEP := 1.0 / 60.0
const MIN_REACH := 0.15     # very short bones swing as if this long (metres), or they just jitter
const JUMP_GAP := 1.0       # a move this big in one frame is a teleport

var bones: PackedStringArray
var stiffness := 110.0
var drag := 8.0
var limit := 0.25           # most one bone may bend away from the animation, radians
var carry := 0.85           # how much of the bone's own movement the weight just rides along with
var floor_node: Node3D = null   # if set, the chain stays above this node's height

var _state := {}

func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or not skel.is_visible_in_tree():
		_state.clear()
		return
	for bone_name in bones:
		var idx := skel.find_bone(bone_name)
		if idx >= 0:
			_swing(skel, idx, delta)

func _swing(skel: Skeleton3D, idx: int, delta: float) -> void:
	var parent := skel.get_bone_parent(idx)
	var above := skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
	var frame := above * skel.get_bone_pose(idx)   # where the animation wants it
	# the far end is the next bone; the last one carries on the way it grew out of its parent
	var rest := skel.get_bone_rest(idx)
	var end: Vector3 = rest.basis.inverse() * rest.origin
	var children := skel.get_bone_children(idx)
	if children.size() > 0:
		end = skel.get_bone_rest(children[0]).origin
	var xf := skel.global_transform
	var start: Vector3 = xf * frame.origin
	var along: Vector3 = xf.basis * (frame.basis * end)
	if along.length() < 0.001:
		return
	var reach := maxf(along.length(), MIN_REACH)
	var target := start + along.normalized() * reach

	if not _state.has(idx) or start.distance_to(_state[idx][2]) > JUMP_GAP:
		_state[idx] = [target, target, start]
		return
	var pos: Vector3 = _state[idx][0]
	var prev: Vector3 = _state[idx][1]
	var moved: Vector3 = start - (_state[idx][2] as Vector3)
	var dt := minf(delta, STEP * 4.0)
	if dt > 0.0:
		var count := maxi(int(ceil(dt / STEP - 0.001)), 1)
		var h := dt / count
		var carried := moved * carry / count
		var keep := exp(-drag * h)
		for i in count:
			var vel := (pos - prev) * keep
			prev = pos + carried
			pos += carried + vel + (target - pos) * stiffness * h * h
			pos = start + (pos - start).normalized() * reach

	var want := along.normalized()
	var dir := (pos - start).normalized()
	var angle := want.angle_to(dir)
	if angle > limit:
		dir = want.slerp(dir, limit / angle).normalized()
	if floor_node != null:
		var low := floor_node.global_position.y + 0.04
		if target.y > low and start.y + dir.y * reach < low:
			dir = (Vector3(dir.x, (low - start.y) / reach, dir.z)).normalized()
	var held := start + dir * reach
	prev += held - pos      # a weight that was cut short does not keep winding up
	_state[idx] = [held, prev, start]

	if want.angle_to(dir) < 0.001:
		return
	var to_skel := xf.basis.orthonormalized().inverse()
	var turn := Quaternion((to_skel * want).normalized(), (to_skel * dir).normalized())
	var pose := frame
	pose.basis = Basis(turn) * frame.basis
	skel.set_bone_global_pose(idx, pose)
