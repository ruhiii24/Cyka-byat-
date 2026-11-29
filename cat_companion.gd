extends CharacterBody3D
# Orange tabby cat: the guide who trots after the player, hops up the ledges the player jumps
# onto, sits down when you stop, and meows now and then. Never fights and never blocks you - she is
# company, so the only job here is "stay close and be cute".
#
# Her body is the user's own low-poly cat (cat_rigged.glb), now with a real Skeleton3D through the
# spine, neck, head and ears. She is sculpted in one sitting pose, so the legs stay as they are and
# the life comes from the parts a cat actually talks with: head turns and tilts, ear flicks,
# breathing, blinking, and a whole-body bounce when she trots.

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
const SLEEP_AFTER := 18.0       # she has been by your side this long without a move: nap time

const CAT_SCENE := preload("res://cat_rigged.glb")
const CAT_SCALE := 1.0          # the mesh is 0.95 m tall sitting at 1x, which puts her head at
                                # Rukia's chest: bigger than the old hand-built cat, but she must
                                # not tower over the player or she stops being a companion
const CAT_FEET := 0.474805      # the GLB's origin is mid-body, so this lifts her feet onto y = 0
const CAT_FACE := PI            # sculpted looking +Z, and the game's forward is -Z

const MEOW_Y := 1.25

const MEOWS := ["meow", "meow ♪", "mrrp", "prrrt", "mew"]

const PS1 := preload("res://ps1.gd")
const Anim := preload("res://anim_lib.gd")

var player: Node3D = null       # set by main.gd before the node enters the tree
var model: Node3D
var fluff: Node3D
var cat_mesh: MeshInstance3D
var skel: Skeleton3D
var anim: AnimationPlayer
var face: Node3D
var meow: Label3D
var meow_t := 0.0
var meow_tween: Tween = null
var hop_t := 0.0
var walk_t := 0.0               # trot cycle
var breath_t := 0.0             # idle cycle, kept apart so stopping does not freeze her
var lean := 0.0
var face_yaw := 0.0
var still_t := 0.0
var _state := ""
var _reaction := ""
var _reaction_t := 0.0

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
	skel = _first_skeleton(cat)
	if skel != null:
		anim = Anim.make_player(cat, skel, _cat_clips())
		var holder := BoneAttachment3D.new()
		holder.bone_name = "head"
		skel.add_child(holder)
		face = preload("res://face.gd").new()
		holder.add_child(face)
		face.setup({
			"eye_l": Vector3(-0.055, 0.200, 0.272),
			"eye_r": Vector3(0.055, 0.200, 0.272),
			"eye_size": Vector2(0.050, 0.030),
			"mouth": Vector3(0.0, 0.152, 0.268),
			"mouth_w": 0.020,
			"skin": Color("d99055"),
			"ink": Color("2a1a12"),
		}, skel, "head")
		_play("idle")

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

func _first_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var found := _first_skeleton(c)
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

func _cat_clips() -> Dictionary:
	var Z := Vector3.ZERO
	return {
		"idle": {"len": 3.4, "loop": true, "tracks": [
			{"bone": "chest", "rot": [[0.0, Z], [1.7, Vector3(1.4, 0, 0)], [3.4, Z]]},
			{"bone": "hips", "pos": [[0.0, Z], [1.7, Vector3(0, 0.006, 0)], [3.4, Z]]},
			{"bone": "neck", "rot": [[0.0, Z], [1.0, Vector3(0, 4, 0)], [2.2, Vector3(0, -5, 0)], [3.4, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.8, Vector3(-2, 6, 3)], [1.6, Vector3(1, 2, -2)], [2.6, Vector3(-1, -7, 2)], [3.4, Z]]},
			{"bone": "ear.L", "rot": [[0.0, Z], [1.1, Z], [1.2, Vector3(0, 0, 14)], [1.35, Z], [3.4, Z]]},
			{"bone": "ear.R", "rot": [[0.0, Z], [2.3, Z], [2.4, Vector3(0, 0, -12)], [2.55, Z], [3.4, Z]]},
		]},
		"trot": {"len": 0.5, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Z], [0.125, Vector3(0, 0.055, 0)], [0.25, Z], [0.375, Vector3(0, 0.055, 0)], [0.5, Z]]},
			{"bone": "spine", "rot": [[0.0, Vector3(-3, 0, 0)], [0.25, Vector3(3, 0, 0)], [0.5, Vector3(-3, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(3, 0, 0)], [0.25, Vector3(-3, 0, 0)], [0.5, Vector3(3, 0, 0)]]},
			{"bone": "neck", "rot": [[0.0, Vector3(-2, 0, 0)], [0.25, Vector3(2, 0, 0)], [0.5, Vector3(-2, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(3, 0, 2)], [0.25, Vector3(-2, 0, -2)], [0.5, Vector3(3, 0, 2)]]},
			{"bone": "ear.L", "rot": [[0.0, Vector3(0, 0, 6)], [0.25, Vector3(0, 0, -4)], [0.5, Vector3(0, 0, 6)]]},
			{"bone": "ear.R", "rot": [[0.0, Vector3(0, 0, -4)], [0.25, Vector3(0, 0, 6)], [0.5, Vector3(0, 0, -4)]]},
		]},
		"hop": {"len": 0.34, "loop": false, "tracks": [
			{"bone": "hips", "pos": [[0.0, Z], [0.12, Vector3(0, 0.07, 0)], [0.34, Z]]},
			{"bone": "spine", "rot": [[0.0, Z], [0.12, Vector3(-8, 0, 0)], [0.34, Z]]},
			{"bone": "neck", "rot": [[0.0, Z], [0.12, Vector3(-5, 0, 0)], [0.34, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.12, Vector3(9, 0, 0)], [0.34, Z]]},
		]},
		"greet": {"len": 1.1, "loop": false, "tracks": [
			{"bone": "neck", "rot": [[0.0, Z], [0.2, Vector3(-10, 0, 0)], [0.9, Vector3(-8, 0, 0)], [1.1, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.2, Vector3(-12, 0, 4)], [0.6, Vector3(-8, 0, -4)], [1.1, Z]]},
			{"bone": "ear.L", "rot": [[0.0, Z], [0.2, Vector3(0, 0, 12)], [1.1, Z]]},
			{"bone": "ear.R", "rot": [[0.0, Z], [0.2, Vector3(0, 0, -12)], [1.1, Z]]},
			{"bone": "hips", "pos": [[0.0, Z], [0.2, Vector3(0, 0.03, 0)], [0.6, Z], [1.1, Z]]},
		]},
		"purr": {"len": 0.5, "loop": true, "tracks": [
			{"bone": "chest", "rot": [[0.0, Z], [0.125, Vector3(1.6, 0, 0)], [0.25, Z], [0.375, Vector3(1.6, 0, 0)], [0.5, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.25, Vector3(1, 3, 0)], [0.5, Z]]},
		]},
		"stretch": {"len": 1.6, "loop": false, "tracks": [
			{"bone": "spine", "rot": [[0.0, Z], [0.5, Vector3(-10, 0, 0)], [1.2, Vector3(-8, 0, 0)], [1.6, Z]]},
			{"bone": "chest", "rot": [[0.0, Z], [0.5, Vector3(-6, 0, 0)], [1.6, Z]]},
			{"bone": "neck", "rot": [[0.0, Z], [0.5, Vector3(-14, 0, 0)], [1.2, Vector3(-10, 0, 0)], [1.6, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.5, Vector3(-16, 0, 0)], [1.2, Vector3(-12, 0, 0)], [1.6, Z]]},
			{"bone": "hips", "pos": [[0.0, Z], [0.5, Vector3(0, -0.03, 0)], [1.6, Z]]},
		]},
		"sleep": {"len": 4.0, "loop": true, "tracks": [
			{"bone": "neck", "rot": [[0.0, Vector3(16, 0, 0)], [2.0, Vector3(18, 0, 0)], [4.0, Vector3(16, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(26, 0, 4)], [2.0, Vector3(29, 0, 4)], [4.0, Vector3(26, 0, 4)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(4, 0, 0)], [2.0, Vector3(6, 0, 0)], [4.0, Vector3(4, 0, 0)]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.015, 0)], [2.0, Vector3(0, -0.02, 0)], [4.0, Vector3(0, -0.015, 0)]]},
			{"bone": "ear.L", "rot": [[0.0, Vector3(0, 0, -10)]]},
			{"bone": "ear.R", "rot": [[0.0, Vector3(0, 0, 10)]]},
		]},
	}

func _play(clip: String, blend := 0.2) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	if _state == clip and anim.is_playing():
		return
	anim.play(clip, blend)
	_state = clip

func react(id: String) -> void:
	# The cat answers whatever the player just did, so emotes feel like a conversation.
	if anim == null:
		return
	match id:
		"wave":
			_reaction = "greet"
			_say_meow()
		"dance":
			_reaction = "purr"
		"cheer":
			_reaction = "hop"
		"heart":
			_reaction = "purr"
			_say_meow()
		_:
			_reaction = "greet"
	_reaction_t = 1.6
	_play(_reaction, 0.12)

func _process(delta: float) -> void:
	if model == null:
		return

	var speed := Vector2(velocity.x, velocity.z).length()
	var trot := clampf(speed / SPEED, 0.0, 1.0)
	walk_t += delta * (5.0 + speed * 1.7)
	breath_t += delta

	model.rotation.y = lerp_angle(model.rotation.y, face_yaw, clampf(TURN * delta, 0.0, 1.0))
	# She is a heavy animal in a stiff pose, so she banks into a turn instead of pivoting flat.
	var want_lean := clampf(wrapf(face_yaw - model.rotation.y, -PI, PI) * 1.4, -0.22, 0.22) * trot
	lean = lerpf(lean, want_lean, clampf(8.0 * delta, 0.0, 1.0))
	fluff.rotation.z = lean

	# The clips do the breathing, ear flicks and head turns; this only decides which one is right.
	if speed > 0.4:
		still_t = 0.0
	else:
		still_t += delta
	_reaction_t = maxf(_reaction_t - delta, 0.0)
	if _reaction_t <= 0.0:
		_reaction = ""
	if _reaction != "":
		_play(_reaction, 0.15)
	elif not is_on_floor():
		_play("hop", 0.08)
	elif speed > 0.4:
		_play("trot", 0.15)
	elif still_t > SLEEP_AFTER:
		_play("sleep", 0.5)
	else:
		_play("idle", 0.3)

	if face != null:
		face.call("set_mood", "sleepy" if (still_t > SLEEP_AFTER and _reaction == "") else "happy")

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
