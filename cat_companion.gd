extends CharacterBody3D
# Orange Persian cat: the guide who trots after the player, hops up the ledges the player jumps
# onto, sits down when you stop, and meows now and then. Never fights and never blocks you - she is
# company, so the only job here is "stay close and be cute".
# Built from primitives like the player, so the project stays code-only.

const SPEED := 6.2
const FOLLOW_DIST := 1.9        # close enough to feel like company, far enough not to trip you
const CATCH_UP := 0.7           # start moving once the gap is this much wider than FOLLOW_DIST
const ACCEL := 20.0
const TURN := 9.0
const GRAVITY := 18.0
const JUMP_VELOCITY := 5.6
const HOP_COOLDOWN := 0.5
const HIGH_ENOUGH := 1.1        # player this far above the cat means "hop up after her"
const TELEPORT_DIST := 26.0     # never lose her: a bigger gap than this and she pops back in
const MEOW_MIN := 7.0
const MEOW_MAX := 17.0

const FUR := Color("e08a45")
const FUR_DARK := Color("c9752f")
const CREAM := Color("fbe3c2")
const NOSE := Color("e98a9c")
const EYE := Color("2b2119")
const BODY_Y := 0.62            # resting height of the fluffy body above the feet
const MEOW_Y := 1.55

const MEOWS := ["meow", "meow ♪", "mrrp", "prrrt", "mew"]

var player: Node3D = null       # set by main.gd before the node enters the tree
var model: Node3D
var fluff: Node3D
var head: Node3D
var tail: Array[Node3D] = []
var legs: Array[Node3D] = []
var meow: Label3D
var meow_t := 0.0
var meow_tween: Tween = null
var hop_t := 0.0
var walk_t := 0.0
var face_yaw := 0.0

func _ready() -> void:
	meow_t = randf_range(3.0, 6.0)   # first meow early, so you notice her straight away

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.32
	cap.height = 0.9
	cs.shape = cap
	cs.position.y = 0.45
	add_child(cs)

	_build_model()

	meow = Label3D.new()
	meow.text = "meow"
	meow.font_size = 64
	meow.outline_size = 18
	meow.pixel_size = 0.005
	meow.modulate = Color(1, 1, 1, 0)
	meow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	meow.no_depth_test = true
	meow.position = Vector3(0, MEOW_Y, 0)
	meow.visible = false
	add_child(meow)

	if player != null and player is PhysicsBody3D:
		# The cat must not shove the player around, or walking together feels like a bug.
		add_collision_exception_with(player)

# --- Model --------------------------------------------------------------------

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	return m

func _part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 8   # chunky faceted look: the whole game is low-poly
	s.rings = 4
	return s

func _build_model() -> void:
	model = Node3D.new()
	add_child(model)

	fluff = Node3D.new()
	fluff.position.y = BODY_Y
	model.add_child(fluff)

	# Persian cats are mostly hair: a round body, a hair ruff, and a skirt of fluff around the legs.
	_part(fluff, _ball(0.5), FUR, Vector3.ZERO, Vector3(1.0, 0.92, 1.25))
	_part(fluff, _ball(0.42), FUR, Vector3(0, -0.12, 0.05), Vector3(1.05, 0.8, 1.0))
	_part(fluff, _ball(0.3), CREAM, Vector3(0, -0.16, -0.3), Vector3(0.85, 0.7, 0.7))

	head = Node3D.new()
	head.position = Vector3(0, 0.52, -0.52)
	fluff.add_child(head)
	_part(head, _ball(0.36), FUR, Vector3.ZERO, Vector3(1.08, 1.0, 1.0))
	_part(head, _ball(0.26), CREAM, Vector3(0, -0.1, -0.16), Vector3(1.0, 0.8, 0.7))  # flat muzzle
	_part(head, _ball(0.05), NOSE, Vector3(0, -0.04, -0.3))
	_part(head, _ball(0.085), EYE, Vector3(-0.15, 0.06, -0.28), Vector3(1.0, 1.15, 0.7))
	_part(head, _ball(0.085), EYE, Vector3(0.15, 0.06, -0.28), Vector3(1.0, 1.15, 0.7))
	_part(head, _ball(0.025), Color("ffffff"), Vector3(-0.17, 0.1, -0.33))
	_part(head, _ball(0.025), Color("ffffff"), Vector3(0.13, 0.1, -0.33))

	for sx in [-1.0, 1.0]:
		var ear := CylinderMesh.new()
		ear.top_radius = 0.0
		ear.bottom_radius = 0.13
		ear.height = 0.2
		ear.radial_segments = 6
		ear.rings = 1
		var e := _part(head, ear, FUR_DARK, Vector3(0.21 * sx, 0.34, 0.02))
		e.rotation_degrees = Vector3(0, 0, -18.0 * sx)

	# Stubby legs, hidden in fluff except when she trots.
	for i in 4:
		var lx := 0.2 if i % 2 == 0 else -0.2
		var lz := -0.3 if i < 2 else 0.34
		var leg := Node3D.new()
		leg.position = Vector3(lx, BODY_Y - 0.22, lz)
		model.add_child(leg)
		_part(leg, _ball(0.11), CREAM, Vector3(0, 0, 0), Vector3(1.0, 1.6, 1.0))
		legs.append(leg)

	# Tail: a chain of shrinking fluff balls, each one a joint for the sway.
	var tail_root := Node3D.new()
	tail_root.position = Vector3(0, BODY_Y + 0.1, 0.55)
	model.add_child(tail_root)
	var parent := tail_root
	for i in 4:
		var joint := Node3D.new()
		joint.position = Vector3(0, 0.16, 0.13) if i > 0 else Vector3.ZERO
		parent.add_child(joint)
		_part(joint, _ball(0.12 - i * 0.02), FUR, Vector3.ZERO, Vector3(1.0, 1.0, 1.5))
		tail.append(joint)
		parent = joint
	tail_root.rotation_degrees = Vector3(-30, 0, 0)

# --- Movement -----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if player == null:
		return

	var gap := player.global_position - global_position
	gap.y = 0.0
	var dist := gap.length()

	if dist > TELEPORT_DIST:
		_pop_next_to_player()
		return

	var wish := Vector3.ZERO
	if dist > FOLLOW_DIST + CATCH_UP:
		wish = gap.normalized() * SPEED * clampf((dist - FOLLOW_DIST) / 6.0, 0.35, 1.0)

	velocity.x = move_toward(velocity.x, wish.x, ACCEL * delta)
	velocity.z = move_toward(velocity.z, wish.z, ACCEL * delta)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	hop_t -= delta
	if is_on_floor() and hop_t <= 0.0:
		var wants_up := player.global_position.y > global_position.y + HIGH_ENOUGH and dist < 8.0
		var blocked := wish.length() > 0.5 and is_on_wall()
		if wants_up or blocked:
			velocity.y = JUMP_VELOCITY
			hop_t = HOP_COOLDOWN

	if wish.length() > 0.1:
		face_yaw = atan2(-wish.x, -wish.z)

	move_and_slide()

func _pop_next_to_player() -> void:
	# Behind the player, not on top of her: +Z of the player's basis is backwards.
	var behind := player.global_transform.basis.z
	behind.y = 0.0
	global_position = player.global_position + behind.normalized() * 2.2 + Vector3(0, 0.2, 0)
	velocity = Vector3.ZERO

# --- Animation ----------------------------------------------------------------

func _process(delta: float) -> void:
	if model == null:
		return

	var speed := Vector2(velocity.x, velocity.z).length()
	var trot := clampf(speed / SPEED, 0.0, 1.0)
	walk_t += delta * (3.0 + speed * 1.7)

	model.rotation.y = lerp_angle(model.rotation.y, face_yaw, clampf(TURN * delta, 0.0, 1.0))
	# Padding along, plus a little squash on each step.
	fluff.position.y = BODY_Y + absf(sin(walk_t)) * 0.05 * trot
	fluff.scale = Vector3(1.0, 1.0 + sin(walk_t * 2.0) * 0.03 * trot, 1.0)

	for i in legs.size():
		legs[i].rotation.x = sin(walk_t + i * PI * 0.5) * 0.7 * trot

	for i in tail.size():
		tail[i].rotation.z = sin(walk_t * 0.8 + i * 0.6) * 0.14
		tail[i].rotation.x = 0.0

	head.rotation.z = sin(walk_t * 0.4) * 0.06
	# Sitting down when she has caught up and you are standing still.
	var sitting := speed < 0.3 and (player == null or Vector2(player.velocity.x, player.velocity.z).length() < 0.4)
	head.position.y = lerpf(head.position.y, 0.42 if sitting else 0.52, 3.0 * delta)

	meow_t -= delta
	if meow_t <= 0.0:
		_say_meow()
		meow_t = randf_range(MEOW_MIN, MEOW_MAX)

func _say_meow() -> void:
	if meow == null:
		return
	meow.text = MEOWS[randi() % MEOWS.size()]
	meow.position.y = MEOW_Y
	meow.modulate = Color(1, 1, 1, 0)
	meow.visible = true
	if meow_tween != null and meow_tween.is_valid():
		meow_tween.kill()
	meow_tween = create_tween()
	meow_tween.tween_property(meow, "modulate:a", 1.0, 0.2)
	meow_tween.parallel().tween_property(meow, "position:y", MEOW_Y + 0.4, 1.3)
	meow_tween.tween_property(meow, "modulate:a", 0.0, 0.5)
	meow_tween.tween_callback(func() -> void: meow.visible = false)
