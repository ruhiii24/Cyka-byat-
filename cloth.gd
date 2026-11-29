extends Node
# --- Cloth swing ---------------------------------------------------------------
# The skirt and the kimono sleeves hang from hem bones. Instead of simulating each hem bone on its
# own (which shears a pleated skirt into a saw blade, because neighbouring pleats follow different
# bones), the whole hem swings as one piece: a single tilt is applied to every cloth bone.
#
# The tilt is a damped spring pushed by Rukia's own movement - it lags behind when she starts
# walking, keeps swinging for a moment after she stops, lifts a little on a hard landing and sways
# when she turns. Total bend is capped at MAX_ANGLE so cloth can never turn inside out.

const MAX_ANGLE := 0.13          # ~7.5 degrees of hem tilt, enough to read as cloth
const SPRING := 34.0
const DAMPING := 0.55            # velocity kept per 60 Hz step
const BODY_PULL := 0.05          # metres/second of body speed -> radians of tilt
const TURN_PULL := 0.05

var skel: Skeleton3D
var bones: PackedStringArray = []
var _swing := Vector3.ZERO       # axis * angle, in skeleton space
var _swing_vel := Vector3.ZERO
var _last_pos := Vector3.ZERO
var _last_fwd := Vector3.FORWARD
var _vel := Vector3.ZERO
var _started := false

func setup(p_skel: Skeleton3D, bone_chains: Array) -> void:
	skel = p_skel
	for entry in bone_chains:
		for b in entry:
			var name := String(b)
			if skel.find_bone(name) >= 0 and not bones.has(name):
				bones.append(name)
	process_priority = 40        # after the AnimationPlayer has written this frame's pose
	set_process(true)

func _process(delta: float) -> void:
	if skel == null or bones.is_empty():
		return
	var dt := minf(delta, 0.05)
	var xf := skel.global_transform
	var fwd := xf.basis.z.normalized()
	if not _started:
		_last_pos = xf.origin
		_last_fwd = fwd
		_started = true
	var raw_vel := (xf.origin - _last_pos) / maxf(dt, 0.0001)
	_vel = _vel.lerp(raw_vel, clampf(dt * 12.0, 0.0, 1.0))
	var turn := _last_fwd.signed_angle_to(fwd, Vector3.UP) / maxf(dt, 0.0001)
	_last_pos = xf.origin
	_last_fwd = fwd
	# Cloth is dragged opposite to the movement; turning swings it outwards; a drop or a jump
	# lifts it. All of it in skeleton space, where the bones live.
	var drive := Vector3(-_vel.x, -_vel.y * 0.6, -_vel.z) * BODY_PULL
	drive += Vector3.RIGHT * clampf(-turn * TURN_PULL, -0.6, 0.6)
	_swing_vel += (drive - _swing * SPRING) * dt
	_swing_vel *= pow(DAMPING, dt * 60.0)
	_swing += _swing_vel * dt
	_swing = _swing.limit_length(MAX_ANGLE)
	var angle := _swing.length()
	var rot := Quaternion.IDENTITY
	if angle > 0.00001:
		rot = Quaternion(_swing / angle, angle)
	for name in bones:
		var idx := skel.find_bone(name)
		if idx >= 0:
			skel.set_bone_pose_rotation(idx, Anim.local_quat(skel, name, rot))

const Anim := preload("res://anim_lib.gd")
