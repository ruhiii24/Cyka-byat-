extends Node3D
# --- Rukia's kimono hem -----------------------------------------------------------
# The reaper's kimono is one continuous skinned mesh: its skirt panels are weighted to four
# skirt bones hanging off the hips. Cutting the skirt out into a second mesh left a ring of
# missing triangles at the waist and tore the fabric wherever a vertex was only partly
# weighted to the skirt, so the garment is left whole and animated where it already lives:
# every panel bone turns a little each frame on its own spring.
#
# That gives the hem the motion a skirt needs - it lags behind her when she runs, throws out
# when she turns, flares when she is airborne - while the painted weights keep the waist
# closed and the pleats shaded as the artist drew them.
#
# A bone pose rotation *replaces* the bone's local rest rotation, and these skirt bones are
# modelled hanging down (their rest basis already holds a ~183 degree turn). Writing a pose
# built only from the turn therefore threw that 183 degree rest away and snapped every panel
# inside out, which is what turned the kimono into rags. The turn has to be inserted above the
# bone and the bone's own rest rotation kept, exactly like anim_lib.local_basis does for clips.

const SKIRT_BONES := ["skirt.L", "skirt.R", "skirt.F", "skirt.B"]
const SKIRT_FALLBACK := [19, 23, 24, 25]   # the same panels by index, for a rig with no names
const REF_SPEED := 4.5       # her run speed: the bend above is scaled against this
const STIFFNESS := 24.0
const DAMPING := 5.0
const TILT_TRAIL := 0.14     # radians of lag at full run, at the back of the hem
const TILT_TURN := 0.10      # radians thrown outward by a hard turn
const TILT_GRAVITY := 0.22   # how far the hem hangs off a tilted body
const FLARE := 0.05          # panels open away from the legs as she picks up speed
const IDLE_SWAY := 0.03      # a slow drift so the hem is never dead still
const MAX_BEND := 0.22       # radians at the hip: a panel is rigid, so more than this creases it

var _skel: Skeleton3D = null
var _bones: Array[int] = []
var _rest_local: Array[Basis] = []   # the bone's rest rotation, relative to its parent
var _parent_rest: Array[Basis] = []  # the parent's rest rotation, in skeleton space
var _outward: Array[Vector3] = []
var _springs: Array[Vector2] = []
var _speeds: Array[Vector2] = []
var _last := Vector3.ZERO
var _travel := Vector3.ZERO
var _phase := 0.0
var _started := false

func build(skel: Skeleton3D) -> void:
	if skel == null:
		return
	_skel = skel
	var hips := skel.find_bone("hips")
	var hips_rest := skel.get_bone_global_rest(hips).origin if hips >= 0 else Vector3.ZERO
	for name in SKIRT_BONES:
		var idx := skel.find_bone(name)
		if idx >= 0:
			_bones.append(idx)
	if _bones.is_empty():
		for idx in SKIRT_FALLBACK:
			if idx >= 0 and idx < skel.get_bone_count():
				_bones.append(idx)
	for idx in _bones:
		var rest := skel.get_bone_global_rest(idx)
		_rest_local.append(skel.get_bone_rest(idx).basis.orthonormalized())
		var parent := skel.get_bone_parent(idx)
		_parent_rest.append(skel.get_bone_global_rest(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY)
		# Which way this panel hangs off the body, so it can open outward from her.
		var out := rest.origin - hips_rest
		out.y = 0.0
		_outward.append(out.normalized() if out.length() > 0.001 else Vector3.ZERO)
		_springs.append(Vector2.ZERO)
		_speeds.append(Vector2.ZERO)

func _process(delta: float) -> void:
	if _skel == null or _bones.is_empty() or delta <= 0.0:
		return
	_swing(delta)

func _swing(delta: float) -> void:
	# Everything is measured in the skeleton's own space, so walking the character round the
	# island does not swing the skirt the wrong way, and the same numbers work for any rig.
	var origin := _skel.global_position
	_phase += delta * 2.6
	if not _started:
		_started = true
		_last = origin
		return
	var step := (origin - _last) / delta
	_last = origin
	var inv := _skel.global_transform.basis.inverse()
	var local := inv * step
	var speed := step.length()
	var travel := Vector3.ZERO
	if speed > 0.05:
		travel = local.normalized()
	var turn := (travel - _travel) / maxf(delta, 0.0001)
	_travel = travel
	var gravity := (inv * Vector3.DOWN).normalized()
	var moving := clampf(speed / REF_SPEED, 0.0, 1.0)
	var trail := TILT_TRAIL * moving
	var spin := Vector3(-turn.x, 0.0, -turn.z).limit_length(1.0) * TILT_TURN
	var sag := Vector3(gravity.x, 0.0, gravity.z) * TILT_GRAVITY
	# Speed and being in the air both open the hem away from the legs.
	var flare := FLARE * moving + FLARE * clampf(absf(local.y) * 0.5, 0.0, 1.0)
	for i in _bones.size():
		# The panel in front of her is pressed against the legs while the one behind catches the
		# air, so the lag is strongest on the half of the skirt she is moving away from.
		var lead := _outward[i].dot(travel)
		var share := 0.35 + 0.65 * clampf(-lead, 0.0, 1.0)
		var sway := Vector3(sin(_phase + float(i) * 1.7), 0.0, cos(_phase * 0.83 + float(i) * 2.1)) * IDLE_SWAY
		var want3 := Vector3(-travel.x, 0.0, -travel.z) * trail * share + spin + sag + _outward[i] * flare + sway
		var want := Vector2(want3.x, want3.z)
		var v := _speeds[i]
		v += (want - _springs[i]) * STIFFNESS * delta
		v *= exp(-DAMPING * delta)
		_speeds[i] = v
		var s := (_springs[i] + v * delta).limit_length(MAX_BEND)
		_springs[i] = s
		_set_tilt(i, s)

func _set_tilt(i: int, s: Vector2) -> void:
	if s.length() < 0.0005:
		# "No bend" is the bone's own rest rotation, never identity: identity would drop the
		# panel's 183 degree rest and flip it up over her head.
		_skel.set_bone_pose_rotation(_bones[i], _rest_local[i].get_rotation_quaternion())
		return
	var dir := Vector3(s.x, 0.0, s.y).normalized()
	# The panels point down, so turning them about (down x wanted direction) swings the hem in
	# that direction instead of twisting it.
	var axis := Vector3.DOWN.cross(dir).normalized()
	if axis.length_squared() < 0.0001:
		return
	# The turn is expressed in skeleton space, but the pose rotation lives above the bone and
	# *replaces* its rest rotation, so the turn goes above the parent's rest basis and the bone's
	# own rest rotation is multiplied back on the right:
	# pose = parent_rest^-1 * turn * parent_rest * bone_rest
	var bend := Basis(axis, minf(s.length(), MAX_BEND))
	var above := _parent_rest[i]
	var pose := above.inverse() * bend * above * _rest_local[i]
	_skel.set_bone_pose_rotation(_bones[i], pose.get_rotation_quaternion())
