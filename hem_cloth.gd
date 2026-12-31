extends Node3D
# --- Spring bones for Rukia's outfits -------------------------------------------------------
# The reaper model (rukia_reaper_v7_rigged.glb) has cloth bones:
#   skirt.L / skirt.R / skirt.F / skirt.B      one root bone per skirt panel
#   skirt.*.tip                                one bend bone down each panel
#   sleeve.L / sleeve.R                        one root bone per wide sleeve
#   sleeve.*.tip                               one bend bone down each sleeve
# The school model only has the four skirt roots, so the same code drives it and quietly
# skips whatever bone that rig does not have.
#
# Each bone carries a weight at its far end that lives in world space. The weight keeps its own
# momentum (so cloth overshoots, settles, swings on a turn and lags on a start), is pulled back
# toward where the animation would hold it, and is then kept outside the legs and body.
# The school model has no tip bones, so whatever a rig does not have is quietly skipped.

const SKIRT_ROOTS := ["skirt.L", "skirt.R", "skirt.F", "skirt.B"]
const SKIRT_TIPS := ["skirt.L.tip", "skirt.R.tip", "skirt.F.tip", "skirt.B.tip"]
const SKIRT_FALLBACK := [19, 23, 24, 25]
const SLEEVE_ROOTS := ["sleeve.L", "sleeve.R"]
const SLEEVE_TIPS := ["sleeve.L.tip", "sleeve.R.tip"]
# Outward direction of each panel in the skeleton's own space (it faces +Z).
# Outward direction of each panel in the skeleton's own space (it faces +Z).
const PANEL_OUT := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]

const REF_SPEED := 4.5       # her run speed
const STEP := 1.0 / 60.0     # the springs always run in steps this small, so slow phones match fast ones
const CARRY := 0.88          # how much of her movement the cloth simply rides along with
const JUMP_GAP := 1.0        # metres in one frame: that is a teleport, so start the springs again

# stiffness pulls toward the animated shape, drag calms the swing, gravity and wind are pushes,
# limit is the most the bone may bend (radians), flap is the small ripple of each running stride.
const SKIRT := {"stiff": 90.0, "drag": 8.0, "gravity": 4.0, "wind": 1.2, "limit": 0.17, "flap": 0.05}
const SKIRT_TIP := {"stiff": 70.0, "drag": 6.5, "gravity": 5.0, "wind": 1.0, "limit": 0.30, "flap": 0.08}
const SLEEVE := {"stiff": 70.0, "drag": 6.5, "gravity": 5.0, "wind": 0.9, "limit": 0.24, "flap": 0.06}
const SLEEVE_TIP := {"stiff": 55.0, "drag": 5.5, "gravity": 6.0, "wind": 0.8, "limit": 0.32, "flap": 0.10}
const FLAP_RATE := 11.6      # radians per second, one cycle per run stride
const AIR_FLARE := 0.10      # the hem opens this much in a jump or fall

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
var _roots: Array[Dictionary] = []        # 4 skirt panels
var _tips: Array[Dictionary] = []         # their lower halves, empty on the school rig
var _sleeves: Array[Dictionary] = []      # 2 sleeves
var _sleeve_tips: Array[Dictionary] = []
var _last := Vector3.ZERO
var _velocity := Vector3.ZERO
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
	for i in 4:
		var r := _entry(SKIRT_ROOTS[i], SKIRT_TIPS[i])
		if r.is_empty() and SKIRT_FALLBACK[i] < skel.get_bone_count():
			r = _make_entry(SKIRT_FALLBACK[i], -1)
		_roots.append(r)
		_tips.append(_entry(SKIRT_TIPS[i], ""))
	for i in 2:
		_sleeves.append(_entry(SLEEVE_ROOTS[i], SLEEVE_TIPS[i]))
		_sleeve_tips.append(_entry(SLEEVE_TIPS[i], ""))

func _entry(bone_name: String, child_name: String) -> Dictionary:
	var idx := _skel.find_bone(bone_name)
	if idx < 0:
		return {}
	return _make_entry(idx, _skel.find_bone(child_name) if child_name != "" else -1)

func _make_entry(idx: int, child: int) -> Dictionary:
	# Where the far end of the bone is, in its own space. A tip has no child, so it takes the
	# same length again along the bone.
	var end := Vector3(0.0, 0.12, 0.0)
	if child >= 0:
		end = _skel.get_bone_rest(child).origin
	return {
		"idx": idx,
		"parent": _skel.get_bone_parent(idx),
		"rest": _skel.get_bone_rest(idx).basis.orthonormalized(),
		"end": end,
		"pos": Vector3.ZERO,
		"prev": Vector3.ZERO,
		"live": false,
	}

func _process(delta: float) -> void:
	if _skel == null or delta <= 0.0 or _roots.is_empty():
		return
	var origin := _skel.global_position
	if not _started or origin.distance_to(_last) > JUMP_GAP or not _skel.is_visible_in_tree():
		_started = true
		_last = origin
		_velocity = Vector3.ZERO
		for e in _roots + _tips + _sleeves + _sleeve_tips:
			if not e.is_empty():
				e["live"] = false
		return
	var dt := minf(delta, STEP * 4.0)
	var step := origin - _last
	_last = origin
	_velocity = _velocity.lerp(step / delta, clampf(10.0 * delta, 0.0, 1.0))
	var moving := clampf(Vector2(_velocity.x, _velocity.z).length() / REF_SPEED, 0.0, 1.0)
	_air = lerpf(_air, clampf(absf(_velocity.y) / 4.5, 0.0, 1.0), clampf(8.0 * delta, 0.0, 1.0))
	_phase += dt * FLAP_RATE * moving
	var count := maxi(int(ceil(dt / STEP - 0.001)), 1)
	var h := dt / count
	var carried := step * CARRY / count

	for p in 4:
		var root := _roots[p]
		if root.is_empty():
			continue
		var out: Vector3 = PANEL_OUT[p]
		var out2 := Vector2(out.x, out.z)
		var floor_bend := _leg_floor(p, root)
		var flap := (0.5 + 0.5 * sin(_phase + p * PI * 0.5)) * moving
		var bend := _simulate(root, SKIRT, h, count, carried)
		bend = _keep_out(bend, out2, floor_bend)
		_remember(root, bend)
		var drawn := bend + out2 * (flap * float(SKIRT["flap"]) + _air * AIR_FLARE)
		drawn = _keep_out(drawn, out2, floor_bend)
		_set_bend(root, drawn)

		var tip := _tips[p]
		if tip.is_empty():
			continue
		var low := _simulate(tip, SKIRT_TIP, h, count, carried)
		# the tip hangs on top of the root, so the two added together must clear the leg
		low = _keep_out(low, out2, floor_bend - drawn.dot(out2))
		_remember(tip, low)
		var low_flap := (0.5 + 0.5 * sin(_phase + p * PI * 0.5 - 0.9)) * moving
		var low_drawn := low + out2 * (low_flap * float(SKIRT_TIP["flap"]) + _air * AIR_FLARE)
		_set_bend(tip, _keep_out(low_drawn, out2, floor_bend - drawn.dot(out2)))

	for s in 2:
		var root := _sleeves[s]
		if root.is_empty():
			continue
		var side_out := 1.0 if s == 0 else -1.0   # which way is away from her body
		var swing := sin(_phase + s * PI) * moving
		var bend := _outside_body(_simulate(root, SLEEVE, h, count, carried), side_out)
		_remember(root, bend)
		var drawn := _outside_body(bend + Vector2(0.0, swing * float(SLEEVE["flap"])), side_out)
		_set_bend(root, drawn)

		var tip := _sleeve_tips[s]
		if tip.is_empty():
			continue
		var low := _simulate(tip, SLEEVE_TIP, h, count, carried)
		low = _outside_body(drawn + low, side_out) - drawn
		_remember(tip, low)
		var low_drawn := low + Vector2(0.0, sin(_phase + s * PI - 0.9) * moving * float(SLEEVE_TIP["flap"]))
		_set_bend(tip, _outside_body(drawn + low_drawn, side_out) - drawn)

# Where the bone starts and which way the animation would point it, both in skeleton space.
func _held(e: Dictionary) -> Array:
	var parent: int = e["parent"]
	var above := _skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
	var frame := above * _skel.get_bone_rest(int(e["idx"]))
	var reach: Vector3 = frame.basis * (e["end"] as Vector3)
	return [frame.origin, reach]

# Moves the weight on the end of the bone and returns how far the bone has bent, as a skeleton
# space X/Z vector in radians.
func _simulate(e: Dictionary, k: Dictionary, h: float, count: int, carried: Vector3) -> Vector2:
	var held := _held(e)
	var xf := _skel.global_transform
	var start: Vector3 = xf * (held[0] as Vector3)
	var rest_end: Vector3 = xf * ((held[0] as Vector3) + (held[1] as Vector3))
	var length := start.distance_to(rest_end)
	if not e["live"]:
		e["live"] = true
		e["pos"] = rest_end
		e["prev"] = rest_end
		return Vector2.ZERO
	var pos: Vector3 = e["pos"]
	var prev: Vector3 = e["prev"]
	var keep := exp(-float(k["drag"]) * h)
	# gravity is already part of the sculpted shape, so only the change when she tilts counts
	var tilted := Vector3.DOWN - xf.basis.orthonormalized() * Vector3.DOWN
	for i in count:
		var vel := (pos - prev) * keep
		prev = pos + carried
		var push := (rest_end - pos) * float(k["stiff"])
		push += tilted * float(k["gravity"])
		push -= Vector3(_velocity.x, 0.0, _velocity.z) * float(k["wind"])
		pos += carried + vel + push * h * h
		pos = start + (pos - start).normalized() * length
	e["pos"] = pos
	e["prev"] = prev
	var to_skel := xf.basis.inverse()
	var from := (held[1] as Vector3).normalized()
	var to := (to_skel * (pos - start)).normalized()
	var axis := from.cross(to)
	if axis.length_squared() < 0.000001:
		return Vector2.ZERO
	var turn := axis.normalized().cross(Vector3.DOWN) * from.angle_to(to)
	return Vector2(turn.x, turn.z).limit_length(float(k["limit"]))

# Stops the weight where the bend was cut short, so cloth that hit a leg or its limit does not
# keep winding up behind it.
func _remember(e: Dictionary, bend: Vector2) -> void:
	var held := _held(e)
	var xf := _skel.global_transform
	var start: Vector3 = xf * (held[0] as Vector3)
	var reach: Vector3 = held[1]
	var length := (xf.basis * reach).length()
	var dir := reach.normalized()
	if bend.length() > 0.0005:
		dir = Basis(Vector3.DOWN.cross(Vector3(bend.x, 0.0, bend.y)).normalized(), bend.length()) * dir
	var want := start + (xf.basis * dir).normalized() * length
	var pos: Vector3 = e["pos"]
	if pos.distance_to(want) > length * 0.12:
		e["prev"] = (e["prev"] as Vector3) + (want - pos)
		e["pos"] = want

func _keep_out(bend: Vector2, out2: Vector2, floor_bend: float) -> Vector2:
	return bend + out2 * maxf(floor_bend - bend.dot(out2), 0.0)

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

func _set_bend(e: Dictionary, s: Vector2) -> void:
	# Turn the bone toward s (skeleton space X/Z) around its own pivot, on top of the parent's
	# current pose, so an animated arm or hip carries the cloth turn with it.
	var idx: int = e["idx"]
	var rest: Basis = e["rest"]
	var parent: int = e["parent"]
	var above := _skel.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	if s.length() < 0.0005:
		_skel.set_bone_pose_rotation(idx, rest.get_rotation_quaternion())
		return
	var axis := Vector3.DOWN.cross(Vector3(s.x, 0.0, s.y)).normalized()
	var bend := Basis(axis, minf(s.length(), 0.5))
	_skel.set_bone_pose_rotation(idx, (above.inverse() * bend * above * rest).get_rotation_quaternion())
