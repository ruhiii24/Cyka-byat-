extends Node
# --- Cloth ---------------------------------------------------------------------
# The skirts, the kimono hem and the reaper's big sleeves hang from hem bones (skirt.F/B/L/R and
# sleeve.L/R). Each of those bones is a damped spring that lags behind the body:
#
#   * inertia   - the cloth is left behind when she starts moving, and keeps going when she stops
#   * turn      - swinging her body flings the hem outwards
#   * gravity   - the hem falls back down into place instead of staying where it was thrown
#   * collision - a hem bone is pushed out of the thigh it would otherwise cut through
#
# Neighbouring pleats are pulled back towards the chain's average swing (SHARE), because letting
# every pleat move independently turns a pleated skirt into a saw blade.

const MAX_ANGLE := 0.15          # ~8.6 degrees; kept small so the hem cannot fold or sprout wings
const SPRING := 20.0             # pull back to rest
const DAMPING := 0.90            # velocity kept per 60 Hz step
const INERTIA := 0.4             # body speed -> swing, in radians per metre/second
const TURN_PULL := 0.30
const GRAVITY_PULL := 1.2
const SHARE := 0.45              # how much of a bone's own swing survives the pleat smoothing
const TIP := 0.17                # how far down a hem bone the cloth surface is checked
const LEG_CLEAR := 0.085         # clearance kept from the leg bones


var skel: Skeleton3D
var _chains: Array = []          # [{"bones": PackedStringArray, "legs": bool}]
var _swing := {}                 # bone -> axis * angle (radians, skeleton space)
var _vel := {}
var _body := Vector3.ZERO
var _prev := Vector3.ZERO
var _fwd := Vector3.FORWARD
var _started := false
var _legs: Array = []            # [[from, to], ...] in skeleton space

func setup(p_skel: Skeleton3D, bone_chains: Array) -> void:
	skel = p_skel
	for entry in bone_chains:
		var chain := {"bones": PackedStringArray(), "legs": true}
		var bones_list: Array = []
		if entry is Dictionary:
			bones_list = (entry as Dictionary).get("bones", [])
			chain["legs"] = bool((entry as Dictionary).get("legs", true))
		else:
			bones_list = entry
		var names := PackedStringArray()
		for b in bones_list:
			var nm := String(b)
			if skel.find_bone(nm) >= 0 and not names.has(nm):
				names.append(nm)
				_swing[nm] = Vector3.ZERO
				_vel[nm] = Vector3.ZERO
		chain["bones"] = names        # PackedStringArray is a value type: assign it back
		if names.size() > 0:
			_chains.append(chain)
	process_priority = 40        # after the AnimationPlayer has written this frame's pose
	set_process(true)

func _process(delta: float) -> void:
	# Disabled: rotating the skirt/sleeve bones deforms the skinned mesh and
	# ruins the kimono. The rest pose is used instead.
	return
	var dt := minf(delta, 0.05)
	var xf := skel.global_transform
	var pos := xf.origin
	var fwd := xf.basis.z.normalized()
	if not _started:
		_prev = pos
		_fwd = fwd
		_started = true
	var raw := (pos - _prev) / maxf(dt, 0.0001)
	_body = _body.lerp(raw, clampf(dt * 10.0, 0.0, 1.0))
	var turn := _fwd.signed_angle_to(fwd, Vector3.UP) / maxf(dt, 0.0001)
	_prev = pos
	_fwd = fwd
	# Work in the skeleton's own axes so the answer does not change when she turns around.
	var travel := xf.basis.inverse() * _body
	_collect_legs()

	for chain in _chains:
		var bones: PackedStringArray = chain["bones"]
		var acc := Vector3.ZERO
		var fresh := {}
		for nm in bones:
			var s: Vector3 = _swing.get(nm, Vector3.ZERO)
			var v: Vector3 = _vel.get(nm, Vector3.ZERO)
			# The swing must stay in the horizontal plane: a vertical component spins the
			# bone around its own (down) axis and twists the pleats instead of swinging
			# them. Gravity's hang is already in the rest pose, so it does not need to
			# be re-driven here.
			var drive := Vector3(-travel.x, 0.0, -travel.z) * INERTIA
			drive += Vector3.FORWARD * clampf(-turn * TURN_PULL * 0.02, -0.5, 0.5)
			v += (drive - s * SPRING) * dt
			v *= pow(DAMPING, dt * 60.0)
			fresh[nm] = v
			acc += v
		var avg: Vector3 = acc / float(maxi(bones.size(), 1))
		for nm in bones:
			var own: Vector3 = fresh[nm]
			var blended := own.lerp(avg, SHARE)
			_vel[nm] = blended
			var next: Vector3 = ((_swing[nm] as Vector3) + blended * dt)
			next.y = 0.0
			_swing[nm] = next.limit_length(MAX_ANGLE)

	for chain in _chains:
		var bones: PackedStringArray = chain["bones"]
		var collide := bool(chain["legs"])
		for nm in bones:
			var idx := skel.find_bone(nm)
			if idx < 0:
				continue
			var s: Vector3 = _swing.get(nm, Vector3.ZERO)
			var angle := s.length()
			var rot := Quaternion.IDENTITY
			if angle > 0.00001:
				rot = Quaternion(s / angle, angle)
			if collide:
				rot = _clear_legs(idx, rot)
			# set_bone_pose_rotation is an OFFSET from the rest pose (global =
			# parent * rest * pose), not a replacement, so the animation-track
			# helper (which folds `rest` in for the replace convention) must not
			# be used here: it double-applies the rest and twists the pleats.
			# Convert the skeleton-space swing to the bone's local offset instead.
			var rest_b: Basis = skel.get_bone_rest(idx).basis.orthonormalized()
			var parent_i := skel.get_bone_parent(idx)
			var above_b := Basis.IDENTITY
			if parent_i >= 0:
				above_b = skel.get_bone_global_rest(parent_i).basis.orthonormalized()
			var pose_b: Basis = rest_b.inverse() * above_b.inverse() * Basis(rot) * above_b * rest_b
			skel.set_bone_pose_rotation(idx, pose_b.get_rotation_quaternion())

func _collect_legs() -> void:
	_legs.clear()
	for side in ["L", "R"]:
		var thigh := skel.find_bone("thigh." + side)
		var foot := skel.find_bone("foot." + side)
		if thigh < 0 or foot < 0:
			continue
		_legs.append([skel.get_bone_global_pose(thigh).origin, skel.get_bone_global_pose(foot).origin])

func _clear_legs(idx: int, rot: Quaternion) -> Quaternion:
	if _legs.is_empty():
		return rot
	var rest := skel.get_bone_global_rest(idx)
	var down: Vector3 = rest.basis.y.normalized()
	var origin: Vector3 = skel.get_bone_global_rest(idx).origin
	for seg in _legs:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var tip := origin + (Basis(rot) * down) * TIP
		var near: Vector3 = Geometry3D.get_closest_point_to_segment(tip, a, b)
		var away := tip - near
		var dist := away.length()
		if dist < 0.0001 or dist >= LEG_CLEAR:
			continue
		# Rotate the hem away from the leg, just far enough to clear it.
		var push := away / dist
		var axis := down.cross(push)
		if axis.length_squared() < 0.0001:
			continue
		var need := acos(clampf(down.dot(push), -1.0, 1.0))
		rot = Quaternion(axis.normalized(), clampf(need, 0.0, 0.6)) * rot
	return rot
