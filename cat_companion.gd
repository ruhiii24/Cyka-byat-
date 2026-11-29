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

const FUR := Color("e0863f")        # ginger: warm enough to stay ginger under the dusk light
const FUR_DARK := Color("b4661f")   # tabby bands and the backs of the ears
const CREAM := Color("f7ead2")      # chest, muzzle, socks
const NOSE := Color("d98d99")
const PINK := Color("c98c86")       # inside of the ears
const WHISKER := Color("ded2bd")
const EYE := Color("2b1d13")
const BODY_Y := 0.55            # resting height of the body above the feet
const HEAD_Y := 0.64            # head height while trotting; she drops it when sitting
const HEAD_Y_SIT := 0.56
const MEOW_Y := 1.55
const TROT_SWING := 0.45        # front-leg swing in radians; the legs are long now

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

const PS1 := preload("res://ps1.gd")

func _mat(c: Color) -> ShaderMaterial:
	return PS1.mat(c)

func _part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _ball(r: float, seg := 6, rings := 3) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = seg   # 6x3 is about as coarse as a sphere gets before it falls apart
	s.rings = rings
	return s

func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

func _prism(top: float, bottom: float, h: float, seg := 6) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = seg
	c.rings = 1
	return c

func _build_model() -> void:
	model = Node3D.new()
	add_child(model)

	fluff = Node3D.new()
	fluff.position.y = BODY_Y
	model.add_child(fluff)

	# Upright tapered body: narrow at the shoulders, wide over the haunches, so the
	# silhouette under the head reads as a cat sitting rather than a ball of fur.
	_part(fluff, _prism(0.21, 0.31, 0.68), FUR, Vector3(0, 0.02, 0.04))
	_part(fluff, _ball(0.27), FUR, Vector3(0, -0.16, 0.08), Vector3(1.05, 0.9, 1.16))
	# Neck: without it the head floats over the shoulders and she reads as a bobblehead.
	_part(fluff, _prism(0.15, 0.18, 0.26, 6), CREAM, Vector3(0, 0.40, -0.03))
	# Cream front: a soft bib down the chest and a throat patch under the chin. Balls
	# rather than boxes, so the fur edge is a chain of facets, not a plank.
	_part(fluff, _ball(0.20, 6, 3), CREAM, Vector3(0, -0.02, -0.18), Vector3(1.0, 1.35, 0.55))
	_part(fluff, _ball(0.11, 6, 3), CREAM, Vector3(0, 0.30, -0.15), Vector3(1.2, 1.0, 0.7))
	# Tabby bands across the back: thin plates, so they catch the light as flat facets.
	for i in 3:
		var band := _part(fluff, _box(Vector3(0.36 - i * 0.04, 0.035, 0.12)), FUR_DARK,
			Vector3(0, 0.17 - i * 0.13, 0.22 - i * 0.02))
		band.rotation_degrees.x = -14.0 + i * 9.0

	head = Node3D.new()
	head.position = Vector3(0, HEAD_Y, -0.09)
	fluff.add_child(head)
	_part(head, _ball(0.295), FUR, Vector3.ZERO, Vector3(1.15, 0.97, 1.0))
	_part(head, _ball(0.18), FUR, Vector3(0, -0.09, -0.10), Vector3(1.55, 0.85, 1.0))   # wide cheeks
	_part(head, _ball(0.13, 6, 3), CREAM, Vector3(0, -0.13, -0.21), Vector3(1.1, 0.75, 0.85))  # muzzle
	var nose := _part(head, _prism(0.0, 0.05, 0.05, 4), NOSE, Vector3(0, -0.085, -0.29))
	nose.rotation_degrees.x = 90.0
	# Two short dark strokes up the forehead, like the reference's tabby mask.
	for i in 2:
		var stripe := _part(head, _box(Vector3(0.05, 0.02, 0.16)), FUR_DARK,
			Vector3(-0.085 + i * 0.17, 0.21, -0.10))
		stripe.rotation_degrees.x = -18.0
	for sx in [-1.0, 1.0]:
		# Set proud of the skull, or the sphere swallows them and she looks asleep.
		_part(head, _ball(0.075), EYE, Vector3(0.125 * sx, 0.03, -0.275), Vector3(1.0, 1.15, 0.6))
		_part(head, _ball(0.026), Color("ffffff"), Vector3(0.14 * sx, 0.075, -0.305))
		# Ears: big four-sided cones, tipped outward, with the pink lining just inside.
		var ear := _part(head, _prism(0.0, 0.15, 0.28, 4), FUR, Vector3(0.175 * sx, 0.28, 0.01))
		ear.rotation_degrees = Vector3(-6, 0, -15.0 * sx)
		var inner := _part(head, _prism(0.0, 0.09, 0.21, 4), PINK, Vector3(0.173 * sx, 0.275, -0.02))
		inner.rotation_degrees = Vector3(-6, 0, -15.0 * sx)
		# Whiskers: three stiff little sticks a side, the way 1998 drew them.
		for k in 3:
			var w := _part(head, _box(Vector3(0.30, 0.011, 0.011)), WHISKER,
				Vector3(0.17 * sx, -0.15 + k * 0.032, -0.24))
			w.rotation_degrees = Vector3(0, -14.0 * sx, (9.0 - k * 9.0) * sx)

	# Front legs, straight down under the chest; these are the ones that swing.
	for sx in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.position = Vector3(0.125 * sx, 0.0, -0.21)
		fluff.add_child(leg)
		_part(leg, _box(Vector3(0.11, 0.55, 0.11)), FUR, Vector3(0, -0.255, 0))
		_part(leg, _box(Vector3(0.13, 0.10, 0.19)), CREAM, Vector3(0, -0.52, -0.02))
		legs.append(leg)
	# Back paws, tucked under the haunches and never animated.
	for sx in [-1.0, 1.0]:
		_part(fluff, _box(Vector3(0.14, 0.10, 0.22)), CREAM, Vector3(0.21 * sx, -0.49, -0.04))

	# Tail: tapered prisms on a chain of joints, sloping down to rest on the ground.
	var tail_root := Node3D.new()
	tail_root.position = Vector3(0, 0.34, 0.24)
	tail_root.rotation_degrees = Vector3(50, 0, 0)

	# The sun rakes low across the island, so her face and cream bib would sit in blue
	# shadow and read as grey. A small warm light travels with her (1998 games did the
	# same for their heroes) and keeps the ginger orange.
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.88, 0.7)
	fill.light_energy = 0.8
	fill.omni_range = 2.6
	fill.omni_attenuation = 1.4
	fill.shadow_enabled = false
	fill.position = Vector3(0, 1.1, -0.9)
	model.add_child(fill)
	model.add_child(tail_root)
	var parent: Node3D = tail_root
	var steps := [Vector3.ZERO, Vector3(0, 0, 0.12), Vector3(0, 0, 0.11),
		Vector3(0.03, 0, 0.10), Vector3(0.06, 0, 0.08)]
	for i in steps.size():
		var joint := Node3D.new()
		joint.position = steps[i]
		parent.add_child(joint)
		var r := 0.115 - i * 0.012
		var seg := _part(joint, _prism(r * 0.82, r, 0.16, 5), FUR, Vector3.ZERO)
		seg.rotation_degrees.x = 90.0
		tail.append(joint)
		parent = joint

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
		legs[i].rotation.x = sin(walk_t + i * PI) * TROT_SWING * trot

	for i in tail.size():
		tail[i].rotation.y = sin(walk_t * 0.8 + i * 0.6) * 0.12
		tail[i].rotation.x = 0.0

	head.rotation.z = sin(walk_t * 0.4) * 0.06
	# Sitting down when she has caught up and you are standing still.
	var sitting := speed < 0.3 and (player == null or Vector2(player.velocity.x, player.velocity.z).length() < 0.4)
	head.position.y = lerpf(head.position.y, HEAD_Y_SIT if sitting else HEAD_Y, 3.0 * delta)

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
