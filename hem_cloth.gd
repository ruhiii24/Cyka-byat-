extends Node3D
# --- Cloth motion for Rukia's outfits -------------------------------------------------------
# The reaper model (rukia_reaper_v7_rigged.glb) has cloth bones:
#   skirt.L / skirt.R / skirt.F / skirt.B      one root bone per skirt panel
#   skirt.*.tip                                one bend bone down each panel
#   sleeve.L / sleeve.R                        one root bone per wide sleeve
#   sleeve.*.tip                               one bend bone down each sleeve
# The school model only has the four skirt roots, so the same code drives it and quietly
# skips whatever bone that rig does not have.
#
# Every bone is moved by a small spring: the skirt panels lag behind her when she runs, throw
# out on a turn, flare on a jump or fall, and drift a little at idle; the sleeve cloth drags
# behind the arms and settles by itself. The springs are simple vectors (cheap on a phone),
# and each pose keeps the bone's own rest rotation by putting the turn above the parent's
# current pose, so the panel hangs the right way round (see the old hem notes).

const SKIRT_ROOTS := ["skirt.L", "skirt.R", "skirt.F", "skirt.B"]
const SKIRT_TIPS := ["skirt.L.tip", "skirt.R.tip", "skirt.F.tip", "skirt.B.tip"]
const SKIRT_FALLBACK := [19, 23, 24, 25]
const SLEEVE_ROOTS := ["sleeve.L", "sleeve.R"]
const SLEEVE_TIPS := ["sleeve.L.tip", "sleeve.R.tip"]
# Outward direction of each panel in the skeleton's own space (it faces +Z).
const PANEL_OUT := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]

const REF_SPEED := 4.5       # her run speed: the bends are scaled against this

# Skirt root (the whole panel turns at the hip).
const STIFFNESS := 24.0
const DAMPING := 5.0
const TILT_TRAIL := 0.11     # radians of lag at full run, for the hem as a whole
const TILT_TURN := 0.05      # radians the hem is thrown by a hard turn
const TILT_GRAVITY := 0.10   # how far the hem hangs off a tilted body
const IDLE_SWAY := 0.02      # a slow drift so the hem is never dead still
const MAX_BEND := 0.17       # radians at the hip: past this the hem rises over her shins
# Skirt tip (the lower cloth bends relative to the panel root).
const TIP_STIFFNESS := 18.0
const TIP_DAMPING := 4.2
const TIP_TRAIL := 0.20
const TIP_TURN := 0.09
const TIP_GRAVITY := 0.13
const TIP_SWAY := 0.03
const MAX_TIP := 0.30
# Outward flare while running / in the air.
const RUN_FLARE := 0.035
const AIR_FLARE := 0.16
const TIP_AIR_FLARE := 0.12
const FLARE_STIFFNESS := 14.0
const FLARE_DAMPING := 5.0

# Sleeves.
const SLEEVE_STIFFNESS := 16.0
const SLEEVE_DAMPING := 3.5
const SLEEVE_DRAG := 0.85     # lag per metre/second of arm swing
const SLEEVE_TRAIL := 0.07    # lag from her own running speed
const SLEEVE_GRAVITY := 0.09
const SLEEVE_SWAY := 0.025
const MAX_SLEEVE := 0.24
const SLEEVE_TIP_STIFFNESS := 12.0
const SLEEVE_TIP_DAMPING := 3.0
const SLEEVE_TIP_DRAG := 0.65
const SLEEVE_TIP_GRAVITY := 0.12
const SLEEVE_TIP_SWAY := 0.035
const MAX_SLEEVE_TIP := 0.32

# Collision. The skirt is treated as a cone round the hips and each leg as a thick line from hip
# to knee to foot; a panel is never allowed to hang further in than the leg reaches. Numbers are in
# the model's own units, measured off the reaper mesh: per panel (L, R, F, B), how far the cloth
# stands out at CONE_TOP and how much further for every unit lower.
const CONE_TOP := -0.15
const CONE_AT_TOP := [0.116, 0.116, 0.113, 0.093]
const CONE_SLOPE := [0.47, 0.47, 0.24, 0.32]
const HEM_BOTTOM := -0.36    # below this there is no cloth to run into
const LEG_RADIUS := 0.05
const MAX_PUSH := 0.5        # radians
const SLEEVE_INWARD := 0.04  # how far a sleeve may swing in toward her body, radians

var _skel: Skeleton3D = null
var _roots: Array[Dictionary] = []      # 4 skirt root entries (one per panel)
var _tips: Array[Dictionary] = []       # 4 skirt tip entries, may be empty dictionaries
var _sleeves: Array[Dictionary] = []    # 2 sleeve root entries
var _sleeve_tips: Array[Dictionary] = []  # 2 sleeve tip entries

# Skirt physics state.
var _spring := Vector2.ZERO
var _speed := Vector2.ZERO
var _tip_spring: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _tip_speed: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _flare: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _flare_v: Array[float] = [0.0, 0.0, 0.0, 0.0]
# Sleeve physics state.
var _sleeve_spring: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _sleeve_speed: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _sleeve_tip_spring: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _sleeve_tip_speed: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _arm_prev: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _arm_started := false
# Stride flap: the springs settle into one fixed lean at a steady run, so without a repeating
# motion on top the cloth looks frozen. Angles are radians at full run.
const FLAP_RATE := 11.6        # radians per second, one cycle per run stride (0.54 s)
const SKIRT_FLAP := 0.07
const SKIRT_TIP_FLAP := 0.12
const SLEEVE_FLAP := 0.09
const SLEEVE_TIP_FLAP := 0.15
var _run_phase := 0.0

# Shared motion state.
var _last := Vector3.ZERO
var _travel := Vector3.ZERO
var _phase := 0.0
var _air := 0.0
var _started := false

func build(skel: Skeleton3D) -> void:
	if skel == null:
		return
	_skel = skel
	_roots.clear()
	_tips.clear()
	_sleeves.clear()
	_sleeve_tips.clear()
	var used_names := false
	for i in 4:
		var r := _entry(SKIRT_ROOTS[i])
		if r.is_empty():
			var idx: int = SKIRT_FALLBACK[i]
			if idx >= 0 and idx < skel.get_bone_count():
				r = _make_entry(idx)
		_roots.append(r)
		if not r.is_empty():
			used_names = true
		var t := _entry(SKIRT_TIPS[i])
		_tips.append(t)
	for i in 2:
		var s := _entry(SLEEVE_ROOTS[i])
		_sleeves.append(s)
		var st: Dictionary = {}
		if not s.is_empty():
			st = _entry(SLEEVE_TIPS[i])
		_sleeve_tips.append(st)
	if not used_names:
		return
	# Keep only live entries for speed; the fixed-size state arrays stay indexed by panel.
	for c in _arm_prev.size():
		_arm_prev[c] = Vector3.ZERO

func _entry(bone_name: String) -> Dictionary:
	var idx := _skel.find_bone(bone_name)
	if idx < 0:
		return {}
	return _make_entry(idx)

func _make_entry(idx: int) -> Dictionary:
	var parent := _skel.get_bone_parent(idx)
	return {
		"idx": idx,
		"parent": parent,
		"rest": _skel.get_bone_rest(idx).basis.orthonormalized(),
		"parent_rest": _skel.get_bone_global_rest(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY,
	}

func _process(delta: float) -> void:
	if _skel == null or delta <= 0.0:
		return
	if _roots.is_empty():
		return
	_swing(delta)

func _swing(delta: float) -> void:
	_phase += delta * 2.6
	var origin := _skel.global_position
	if not _started:
		_started = true
		_last = origin
		_arm_prev[0] = _bone_world("upper_arm.L")
		_arm_prev[1] = _bone_world("upper_arm.R")
		_arm_started = true
		return
	var step := (origin - _last) / delta
	_last = origin
	var inv := _skel.global_transform.basis.inverse()
	var local := inv * step
	var flat := Vector3(local.x, 0.0, local.z)
	var speed := flat.length()
	var travel := flat / speed if speed > 0.05 else Vector3.ZERO
	var turn := (travel - _travel) / maxf(delta, 0.0001)
	_travel = travel
	var moving := clampf(speed / REF_SPEED, 0.0, 1.0)
	_run_phase += delta * FLAP_RATE * moving
	var gravity := (inv * Vector3.DOWN).normalized()
	var g2 := Vector2(gravity.x, gravity.z)
	# Vertical speed is smoothed so a jump flares the hem and it settles after landing.
	_air = lerpf(_air, clampf(absf(step.y) / 4.5, 0.0, 1.0), clampf(8.0 * delta, 0.0, 1.0))

	# --- Skirt root: one spring for the shared lag, plus a per-panel outward flare. ---
	var want3 := Vector3(-travel.x, 0.0, -travel.z) * TILT_TRAIL * moving
	want3 += Vector3(-turn.x, 0.0, -turn.z).limit_length(1.0) * TILT_TURN
	want3 += Vector3(gravity.x, 0.0, gravity.z) * TILT_GRAVITY
	want3 += Vector3(sin(_phase), 0.0, cos(_phase * 0.83)) * IDLE_SWAY
	_spring = _step_spring(_spring, _speed, Vector2(want3.x, want3.z), STIFFNESS, DAMPING, MAX_BEND, delta)

	for p in 4:
		var root := _roots[p]
		if root.is_empty():
			continue
		var out: Vector3 = PANEL_OUT[p]
		var out2 := Vector2(out.x, out.z)
		# Flare out when running or airborne.
		var flare_want := moving * RUN_FLARE + _air * AIR_FLARE
		_flare_v[p] += (flare_want - _flare[p]) * FLARE_STIFFNESS * delta
		_flare_v[p] *= exp(-FLARE_DAMPING * delta)
		_flare[p] = clampf(_flare[p] + _flare_v[p] * delta, 0.0, 0.30)
		var root_bend := _spring + out2 * (_flare[p] * 0.5)
		# 0..1, so a panel only ever swings outward and never into the legs.
		var flap := 0.5 + 0.5 * sin(_run_phase + p * PI * 0.5)
		root_bend += out2 * (flap * SKIRT_FLAP * moving)
		var floor_bend := _leg_floor(p, root)
		root_bend += out2 * maxf(floor_bend - root_bend.dot(out2), 0.0)
		var root_basis := _set_bend(root, root_bend)

		# Tip: lags more than the root and bends the lower hem.
		var tip := _tips[p]
		if tip.is_empty():
			continue
		var tip_want3 := Vector3(-travel.x, 0.0, -travel.z) * TIP_TRAIL * moving
		tip_want3 += Vector3(-turn.x, 0.0, -turn.z).limit_length(1.0) * TIP_TURN
		tip_want3 += Vector3(gravity.x, 0.0, gravity.z) * TIP_GRAVITY
		tip_want3 += out * (_air * TIP_AIR_FLARE + moving * RUN_FLARE)
		tip_want3 += Vector3(sin(_phase * 0.9 + p * 1.7), 0.0, cos(_phase * 0.7 + p * 2.1)) * TIP_SWAY
		_tip_spring[p] = _step_spring(_tip_spring[p], _tip_speed[p], Vector2(tip_want3.x, tip_want3.z), TIP_STIFFNESS, TIP_DAMPING, MAX_TIP, delta)
		var tip_flap := 0.5 + 0.5 * sin(_run_phase + p * PI * 0.5 - 0.9)
		var tip_bend := _tip_spring[p] + out2 * (tip_flap * SKIRT_TIP_FLAP * moving)
		# The tip hangs on top of the root, so the two added together must clear the leg.
		tip_bend += out2 * maxf(floor_bend - (root_bend + tip_bend).dot(out2), 0.0)
		_set_bend(tip, tip_bend, root_basis)

	# --- Sleeves: drag behind the arm swing and her own movement. ---
	_swing_sleeves(delta, inv, local, gravity, g2, travel, moving)

func _swing_sleeves(delta: float, inv: Basis, _local: Vector3, _gravity: Vector3, g2: Vector2, travel: Vector3, moving: float) -> void:
	for s in 2:
		var root := _sleeves[s]
		if root.is_empty():
			continue
		var side := "L" if s == 0 else "R"
		var arm_pos := _bone_world("upper_arm." + side)
		var arm_vel := Vector3.ZERO
		if _arm_started:
			arm_vel = (arm_pos - _arm_prev[s]) / delta
			if arm_vel.length() > 3.0:
				arm_vel = arm_vel.normalized() * 3.0
		_arm_prev[s] = arm_pos
		var arm_local := inv * arm_vel
		var arm2 := Vector2(arm_local.x, arm_local.z)
		var want := -arm2 * SLEEVE_DRAG + g2 * SLEEVE_GRAVITY
		want += Vector2(-travel.x, -travel.z) * SLEEVE_TRAIL * moving
		want += Vector2(sin(_phase * 0.8 + s * 1.9), cos(_phase * 0.65 + s * 2.3)) * SLEEVE_SWAY
		_sleeve_spring[s] = _step_spring(_sleeve_spring[s], _sleeve_speed[s], want, SLEEVE_STIFFNESS, SLEEVE_DAMPING, MAX_SLEEVE, delta)
		var swing := sin(_run_phase + s * PI) * moving
		var side_out := 1.0 if s == 0 else -1.0   # which way is away from her body
		var root_bend := _outside_body(_sleeve_spring[s] + Vector2(0.0, swing * SLEEVE_FLAP), side_out)
		var root_basis := _set_bend(root, root_bend)

		var tip := _sleeve_tips[s]
		if tip.is_empty():
			continue
		var tip_want := -arm2 * SLEEVE_TIP_DRAG + g2 * SLEEVE_TIP_GRAVITY
		tip_want += Vector2(-travel.x, -travel.z) * SLEEVE_TRAIL * 0.7 * moving
		tip_want += Vector2(sin(_phase * 0.75 + 1.3 + s * 1.7), cos(_phase * 0.6 + s * 2.6)) * SLEEVE_TIP_SWAY
		_sleeve_tip_spring[s] = _step_spring(_sleeve_tip_spring[s], _sleeve_tip_speed[s], tip_want, SLEEVE_TIP_STIFFNESS, SLEEVE_TIP_DAMPING, MAX_SLEEVE_TIP, delta)
		var tip_swing := sin(_run_phase + s * PI - 0.9) * moving
		var tip_bend := _sleeve_tip_spring[s] + Vector2(0.0, tip_swing * SLEEVE_TIP_FLAP)
		_set_bend(tip, _outside_body(root_bend + tip_bend, side_out) - root_bend, root_basis)

func _outside_body(bend: Vector2, side_out: float) -> Vector2:
	bend.x = side_out * maxf(bend.x * side_out, -SLEEVE_INWARD)
	return bend

# The least outward swing (radians, can be negative) that keeps a skirt panel outside the legs as
# they are posed right now. -MAX_PUSH means nothing is near it.
func _leg_floor(p: int, root: Dictionary) -> float:
	var hips: int = root["parent"]
	# the cone is measured off the reaper's long hem; the school skirt has no tip bones and is
	# left as it was
	if hips < 0 or _tips[p].is_empty():
		return -MAX_PUSH
	# into the hips' own frame, so a bob, a lean or sitting down does not count as a leg moving
	var to_hips := _skel.get_bone_global_rest(hips) * _skel.get_bone_global_pose(hips).affine_inverse()
	var pivot_y := _skel.get_bone_global_rest(int(root["idx"])).origin.y
	var out: Vector3 = PANEL_OUT[p]
	var need := -MAX_PUSH
	for side in ["L", "R"]:
		# a side panel only meets the leg on its own side
		if (p == 0 and side == "R") or (p == 1 and side == "L"):
			continue
		var thigh := _skel.find_bone("thigh." + side)
		var shin := _skel.find_bone("shin." + side)
		var foot := _skel.find_bone("foot." + side)
		if thigh < 0 or shin < 0 or foot < 0:
			continue
		var hip_at := to_hips * _skel.get_bone_global_pose(thigh).origin
		var knee_at := to_hips * _skel.get_bone_global_pose(shin).origin
		var foot_at := to_hips * _skel.get_bone_global_pose(foot).origin
		for point in [hip_at.lerp(knee_at, 0.6), knee_at, knee_at.lerp(foot_at, 0.5), foot_at]:
			var at: Vector3 = point
			var drop := pivot_y - at.y
			if at.y < HEM_BOTTOM or drop < 0.04:
				continue
			var cloth: float = CONE_AT_TOP[p] + CONE_SLOPE[p] * (CONE_TOP - at.y)
			need = maxf(need, asin(clampf((at.dot(out) + LEG_RADIUS - cloth) / drop, -0.95, 0.95)))
	return minf(need, MAX_PUSH)

func _step_spring(cur: Vector2, vel: Vector2, want: Vector2, stiff: float, damp: float, limit: float, delta: float) -> Vector2:
	vel += (want - cur) * stiff * delta
	vel *= exp(-damp * delta)
	return (cur + vel * delta).limit_length(limit)

func _bone_world(bone_name: String) -> Vector3:
	var idx := _skel.find_bone(bone_name)
	if idx < 0:
		return _skel.global_position
	return _skel.global_transform * _skel.get_bone_global_pose(idx).origin

func _set_bend(entry: Dictionary, s: Vector2, parent_basis: Basis = Basis()) -> Basis:
	# Turn the bone toward s (skeleton space X/Z) around its own pivot, on top of the parent's
	# current pose, so an animated arm or hip carries the cloth turn with it. Returns the bone's
	# new skeleton-space basis so a tip bone can stack on its root.
	var idx: int = entry["idx"]
	var rest: Basis = entry["rest"]
	var above: Basis
	if parent_basis == Basis():
		var parent: int = entry["parent"]
		above = _skel.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	else:
		above = parent_basis
	if s.length() < 0.0005:
		_skel.set_bone_pose_rotation(idx, rest.get_rotation_quaternion())
		return above * rest
	var dir := Vector3(s.x, 0.0, s.y).normalized()
	var axis := Vector3.DOWN.cross(dir).normalized()
	if axis.length_squared() < 0.0001:
		_skel.set_bone_pose_rotation(idx, rest.get_rotation_quaternion())
		return above * rest
	var bend := Basis(axis, minf(s.length(), 0.5))
	var pose := above.inverse() * bend * above * rest
	_skel.set_bone_pose_rotation(idx, pose.get_rotation_quaternion())
	return bend * above * rest
