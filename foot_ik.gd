extends SkeletonModifier3D
# Foot IK + ground alignment. It runs after the animation each frame and its changes are thrown
# away again after skinning, so it never piles up and never edits the clips themselves.
# Each foot keeps the lift the animation gave it, measured from the ground actually under that
# foot instead of from the bottom of the capsule. On flat ground nothing is changed at all.

const MAX_STEP := 0.35        # metres a foot may be raised or lowered
const DEAD_ZONE := 0.012      # smaller height errors are left to the animation
const MAX_TILT := 0.5         # radians, about 29 degrees
const PLANT_LIFT := 0.16      # a foot lifted this far above its standing height stops tilting

var player: CharacterBody3D
var _weight := 0.0
var _offset := {"L": 0.0, "R": 0.0}
var _normal := {"L": Vector3.UP, "R": Vector3.UP}

func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or player == null or not skel.is_visible_in_tree():
		return
	var on: bool = player.is_on_floor() and not player.climbing and player.wall_mode == "" \
			and not player.rolling and not player._sitting
	_weight = move_toward(_weight, 1.0 if on else 0.0, delta * 6.0)
	if _weight <= 0.0:
		_offset = {"L": 0.0, "R": 0.0}
		return
	var to_world := skel.global_transform
	var to_skel := to_world.affine_inverse()
	var base_y := player.global_position.y
	var ankles := {}
	var feet := {}
	var blend := 1.0 - exp(-15.0 * delta)
	for side in ["L", "R"]:
		var foot := skel.find_bone("foot." + side)
		if foot < 0 or skel.find_bone("thigh." + side) < 0 or skel.find_bone("shin." + side) < 0:
			return
		var pose := skel.get_bone_global_pose(foot)
		ankles[side] = to_world * pose.origin
		feet[side] = pose.basis
		var found := _ground(ankles[side], base_y)
		_offset[side] = lerpf(_offset[side], found[0], blend)
		_normal[side] = (_normal[side] as Vector3).slerp(found[1], blend).normalized()

	# Lower the hips far enough for the lower foot to reach the ground.
	var drop := minf(0.0, minf(_offset["L"], _offset["R"])) * _weight
	if drop < -DEAD_ZONE:
		var hips := skel.find_bone("hips")
		if hips >= 0:
			var h := skel.get_bone_global_pose(hips)
			h.origin += to_skel.basis * Vector3(0, drop, 0)
			skel.set_bone_global_pose(hips, h)

	for side in ["L", "R"]:
		var lift: float = _offset[side] * _weight
		var target: Vector3 = to_skel * (ankles[side] + Vector3(0, lift, 0))
		var foot := skel.find_bone("foot." + side)
		if skel.get_bone_global_pose(foot).origin.distance_to(target) > DEAD_ZONE / to_world.basis.get_scale().y:
			_solve_leg(skel, side, target)
		# The sole keeps the angle the animation gave it, then leans with the ground while planted.
		var sole_y: float = (to_world * (skel.get_bone_global_rest(foot).origin)).y
		var planted := 1.0 - clampf((ankles[side].y - sole_y) / PLANT_LIFT, 0.0, 1.0)
		var n: Vector3 = (to_world.basis.orthonormalized().inverse() * (_normal[side] as Vector3)).normalized()
		var tilt := Quaternion.IDENTITY
		if n.angle_to(Vector3.UP) > 0.03:
			var full := Quaternion(Vector3.UP, n)
			var limit := minf(1.0, MAX_TILT / full.get_angle())
			tilt = Quaternion.IDENTITY.slerp(full, limit * planted * _weight)
		var f := skel.get_bone_global_pose(foot)
		f.basis = Basis(tilt) * (feet[side] as Basis)
		skel.set_bone_global_pose(foot, f)

# Height of the ground under a foot compared with the capsule's base, and its slope.
func _ground(ankle: Vector3, base_y: float) -> Array:
	var q := PhysicsRayQueryParameters3D.create(
			Vector3(ankle.x, base_y + 0.6, ankle.z), Vector3(ankle.x, base_y - 0.6, ankle.z))
	q.exclude = [player.get_rid()]
	var hit := player.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.collider is CharacterBody3D or hit.normal.y < 0.6:
		return [0.0, Vector3.UP]
	var height: float = hit.position.y - base_y
	if absf(height) > MAX_STEP:     # a ledge edge or a wall: leave the foot where it was
		return [0.0, Vector3.UP]
	return [height, hit.normal]

# Two-bone IK: bend the knee to the right length, then swing the whole leg onto the target.
func _solve_leg(skel: Skeleton3D, side: String, target: Vector3) -> void:
	var thigh := skel.find_bone("thigh." + side)
	var shin := skel.find_bone("shin." + side)
	var foot := skel.find_bone("foot." + side)
	var t := skel.get_bone_global_pose(thigh)
	var s := skel.get_bone_global_pose(shin)
	var hip := t.origin
	var knee := s.origin
	var ankle := skel.get_bone_global_pose(foot).origin
	var a := hip.distance_to(knee)
	var b := knee.distance_to(ankle)
	var d := clampf(hip.distance_to(target), absf(a - b) + 0.001, a + b - 0.0001)
	# The hinge is the leg's own sideways axis, so the knee always bends forwards and never flips.
	var hinge: Vector3 = (t.basis.orthonormalized()
			* skel.get_bone_global_rest(thigh).basis.orthonormalized().inverse() * Vector3.RIGHT).normalized()
	var upper := (knee - hip).slide(hinge).normalized()
	var lower := (ankle - knee).slide(hinge).normalized()
	var bend := upper.signed_angle_to(lower, hinge)
	var wanted := acos(clampf((d * d - a * a - b * b) / (2.0 * a * b), -1.0, 1.0))
	s.basis = Basis(hinge, wanted - bend) * s.basis
	skel.set_bone_global_pose(shin, s)
	var reached := skel.get_bone_global_pose(foot).origin
	var swing := Quaternion((reached - hip).normalized(), (target - hip).normalized())
	t.basis = Basis(swing) * t.basis
	skel.set_bone_global_pose(thigh, t)
