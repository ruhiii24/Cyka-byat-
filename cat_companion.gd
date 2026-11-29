extends CharacterBody3D
# Orange tabby cat: the guide who trots after the player, hops up the ledges the player jumps
# onto, sits down when you stop, and meows now and then. Never fights and never blocks you - she is
# company, so the only job here is "stay close and be cute".
#
# Her body is the user's own low-poly cat (cat_front_4x_5mb.glb): a single sculpted sitting mesh
# with a painted fur texture and no skeleton. That means the motion has to live in the whole body -
# a bob, a lean into turns, a stretch on the hop - instead of swinging limbs, and the sitting pose
# she is sculpted in is the one she holds whenever she has caught up and you stop.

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

const CAT_SCENE := preload("res://cat_front_4x_5mb.glb")
const CAT_SCALE := 1.0          # the mesh is 0.95 m tall sitting at 1x, which puts her head at
                                # Rukia's chest: bigger than the old hand-built cat, but she must
                                # not tower over the player or she stops being a companion
const CAT_FEET := 0.474805      # the GLB's origin is mid-body, so this lifts her feet onto y = 0
const CAT_FACE := PI            # sculpted looking +Z, and the game's forward is -Z

const BOB := 0.06               # trot bounce, metres
const SQUASH := 0.04            # how much she stretches on each bound
const LEAN := 0.22              # radians she banks into a turn
const BREATH := 0.012           # idle breathing, so a sitting cat still looks alive
const MEOW_Y := 1.25

const MEOWS := ["meow", "meow ♪", "mrrp", "prrrt", "mew"]

const PS1 := preload("res://ps1.gd")

var player: Node3D = null       # set by main.gd before the node enters the tree
var model: Node3D
var fluff: Node3D
var cat_mesh: MeshInstance3D
var meow: Label3D
var meow_t := 0.0
var meow_tween: Tween = null
var hop_t := 0.0
var walk_t := 0.0               # trot cycle
var breath_t := 0.0             # idle cycle, kept apart so stopping does not freeze her
var lean := 0.0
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

func _build_model() -> void:
	model = Node3D.new()
	add_child(model)

	# Bob, lean and breathe on this node, never on the physics body: the collider has to stay
	# upright or she will catch on ledges she should slide over.
	fluff = Node3D.new()
	model.add_child(fluff)

	var cat := CAT_SCENE.instantiate() as Node3D
	cat.rotation.y = CAT_FACE
	cat.scale = Vector3.ONE * CAT_SCALE
	cat.position.y = CAT_FEET * CAT_SCALE
	fluff.add_child(cat)

	cat_mesh = _first_mesh(cat)
	if cat_mesh != null:
		_apply_painted_material(cat_mesh)

	# The sun rakes low across the island, so her painted fur and cream bib would sit in blue
	# shadow and read as grey. A small warm light travels with her (1998 games did the same for
	# their heroes) and keeps the ginger orange from every angle.
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.88, 0.7)
	fill.light_energy = 0.8
	fill.omni_range = 2.6
	fill.omni_attenuation = 1.4
	fill.shadow_enabled = false
	fill.position = Vector3(0, 1.1, -0.9)
	model.add_child(fill)

func _first_mesh(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n
	for c in n.get_children():
		var found := _first_mesh(c)
		if found != null:
			return found
	return null

func _apply_painted_material(mi: MeshInstance3D) -> void:
	# Her fur is a painted atlas, so it goes through the textured PS1 material: nearest sampling
	# (crunchy, not blurred), flat facets and light bands like the rest of the cast, plus a small
	# unlit lift of her own colour so the island's blue shadow cannot tint her grey.
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if src == null or src.albedo_texture == null:
			continue
		mi.set_surface_override_material(i, PS1.mat_textured(src.albedo_texture))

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
	walk_t += delta * (5.0 + speed * 1.7)
	breath_t += delta

	model.rotation.y = lerp_angle(model.rotation.y, face_yaw, clampf(TURN * delta, 0.0, 1.0))
	# She is a heavy animal in a stiff pose, so she banks into a turn instead of pivoting flat.
	var want_lean := clampf(wrapf(face_yaw - model.rotation.y, -PI, PI) * 1.4, -LEAN, LEAN) * trot
	lean = lerpf(lean, want_lean, clampf(8.0 * delta, 0.0, 1.0))
	fluff.rotation.z = lean

	# Trotting is a two-beat bound through the whole body: up, stretch, down. Idle is a slow
	# breath on top of it so the sculpted sitting pose does not look like a statue.
	var bounce := absf(sin(walk_t)) * BOB * trot
	var stretch := sin(walk_t * 2.0) * SQUASH * trot
	var breathing := sin(breath_t * 1.8) * BREATH * (1.0 - trot)
	fluff.position.y = bounce
	fluff.scale = Vector3(1.0 - stretch * 0.5, 1.0 + stretch + breathing, 1.0 - stretch * 0.5)
	# Nose up while she rises off a hop, down while she drops, so the jump reads as effort.
	fluff.rotation.x = clampf(velocity.y, -4.0, 6.0) * 0.02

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
