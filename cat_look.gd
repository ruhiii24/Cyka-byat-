extends SkeletonModifier3D
# Coco looks up at Rukia while he is standing or sitting near her. Runs after the animation and
# only turns his neck and head, so the clips themselves are not changed.

const LOOK_AT := 1.3            # metres above her feet: about her eyes
const NEAR := 6.0
const FACE_YAW := 0.29          # the sculpted head already sits this far round (radians)
const MAX_YAW := 1.1
const GIVE_UP_YAW := 1.9        # further behind than this and he stops trying
const MAX_UP := 0.6
const MAX_DOWN := 0.2
const STATES := ["idle", "sit_down", "sit_idle", "greet", "purr"]

var cat: Node                   # the companion that owns this skeleton
var _weight := 0.0
var _yaw := 0.0
var _pitch := 0.0

func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or cat == null or cat.player == null:
		return
	var neck := skel.find_bone("neck")
	var head := skel.find_bone("head")
	if neck < 0 or head < 0:
		return
	var to_skel := skel.global_transform.affine_inverse()
	var aim: Vector3 = cat.player.global_position + Vector3(0, LOOK_AT, 0)
	var d: Vector3 = to_skel * aim - skel.get_bone_global_pose(head).origin
	var yaw := wrapf(atan2(d.x, d.z) - FACE_YAW, -PI, PI)   # the model looks along +Z
	var pitch := atan2(d.y, Vector2(d.x, d.z).length())
	var near: bool = cat.global_position.distance_to(cat.player.global_position) < NEAR
	var on: bool = near and cat._state in STATES and absf(yaw) < GIVE_UP_YAW
	_weight = move_toward(_weight, 1.0 if on else 0.0, delta * 2.5)
	var blend := 1.0 - exp(-8.0 * delta)
	if on:
		_yaw = lerpf(_yaw, clampf(yaw, -MAX_YAW, MAX_YAW), blend)
		_pitch = lerpf(_pitch, clampf(pitch, -MAX_DOWN, MAX_UP), blend)
	if _weight <= 0.0:
		return
	var turn := Basis(Vector3.UP, FACE_YAW + _yaw) * Basis(Vector3.RIGHT, -_pitch) * Basis(Vector3.UP, -FACE_YAW)
	var q := turn.get_rotation_quaternion()
	var w := smoothstep(0.0, 1.0, _weight)
	_turn(skel, neck, Quaternion.IDENTITY.slerp(q, 0.45 * w))
	_turn(skel, head, Quaternion.IDENTITY.slerp(q, 0.55 * w))

func _turn(skel: Skeleton3D, bone: int, q: Quaternion) -> void:
	var t := skel.get_bone_global_pose(bone)
	t.basis = Basis(q) * t.basis
	skel.set_bone_global_pose(bone, t)
