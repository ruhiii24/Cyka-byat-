extends CharacterBody3D
# Orange tabby cat: the guide who trots after the player, hops up the ledges the player jumps
# onto, sits down when you stop, and meows now and then. Never fights and never blocks you - she is
# company, so the only job here is "stay close and be cute".
#
# The body is the user's own cat model. cat_rigged.glb carries its skeleton (four jointed legs,
# tail, spine, neck, head, ears) and every animation: walk, trot, gallop, hop, idle, sit, sleep,
# wave and purr.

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
const SIT_AFTER := 5.0          # cats sit far sooner than they sleep
const SLEEP_AFTER := 20.0
const WALK_SPEED := 2.5         # above this she breaks into a trot, above RUN_SPEED a gallop
const RUN_SPEED := 4.4
const GROUND_SPEED := {"walk": 0.87, "trot": 1.98, "run": 3.4}   # m/s each clip covers at 1x
const LOOPS := ["walk", "trot", "run", "idle", "sit_idle", "sleep", "purr"]

const CAT_SCENE := preload("res://cat_rigged.glb")
const CAT_SCALE := 1.0          # the model stands 0.92 m tall at 1x, head at Rukia's chest
const CAT_FEET := 0.0           # the rig's feet already sit on y = 0
const CAT_FACE := PI            # sculpted looking +Z, and the game's forward is -Z

const MEOW_Y := 1.15

const MEOWS := ["meow", "meow ♪", "mrrp", "prrrt", "mew"]

const PS1 := preload("res://ps1.gd")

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
var lean := 0.0
var face_yaw := 0.0
var still_t := 0.0
var _state := ""
var _reaction := ""
var _reaction_t := 0.0
var _rest := ""              # "" standing, "sit" or "sleep"
var _lock_t := 0.0            # transition clip still playing

func _ready() -> void:
	meow_t = randf_range(3.0, 6.0)   # first meow early, so you notice her straight away

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 0.86
	cs.shape = cap
	cs.position.y = 0.43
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
		anim = _setup_anim(cat)
		var holder := BoneAttachment3D.new()
		holder.bone_name = "head"
		skel.add_child(holder)
		face = preload("res://face.gd").new()
		holder.add_child(face)
		face.setup({
			"eye_l": Vector3(0.019, 0.703, 0.505),
			"eye_r": Vector3(0.130, 0.703, 0.492),
			"eye_size": Vector2(0.072, 0.068),
			"mouth": Vector3(0.075, 0.640, 0.530),
			"show_mouth": false,   # the model has its mouth painted on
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
	fill.position = Vector3(0, 1.0, -0.8)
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
	# Her fur is a painted atlas, so it goes through the character material with smooth shading
	# and mip-mapped filtering, like the rest of the cast. This keeps her fur detail clear
	# instead of the PS1 textured look (flat facets, snapped vertices, nearest filtering).
	if mi.mesh == null:
		return
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if src == null or src.albedo_texture == null:
			continue
		mi.set_surface_override_material(i, PS1.char_mat(src.albedo_texture))

# --- Clips --------------------------------------------------------------------
# Every clip is baked into cat_rigged.glb (walk, trot, run, hop, idle, sit_down, sit_idle,
# stand_up, sleep, greet, purr). Here they only get their loop mode set.

func _setup_anim(root: Node) -> AnimationPlayer:
	var p := _first_player(root)
	if p == null:
		return null
	var base := p.get_node(p.root_node)
	var skel_path := String(base.get_path_to(skel))
	for clip_name in p.get_animation_list():
		var a := p.get_animation(clip_name)
		a.loop_mode = Animation.LOOP_LINEAR if String(clip_name) in LOOPS else Animation.LOOP_NONE
		# The importer may drop tracks that never move; give those bones their rest key, or the
		# previous clip's pose leaks through.
		for i in skel.get_bone_count():
			var path := NodePath("%s:%s" % [skel_path, skel.get_bone_name(i)])
			var rest := skel.get_bone_rest(i)
			if a.find_track(path, Animation.TYPE_ROTATION_3D) < 0:
				var rt := a.add_track(Animation.TYPE_ROTATION_3D)
				a.track_set_path(rt, path)
				a.rotation_track_insert_key(rt, 0.0, rest.basis.get_rotation_quaternion())
			if skel.get_bone_name(i) == "hips" and a.find_track(path, Animation.TYPE_POSITION_3D) < 0:
				var pt := a.add_track(Animation.TYPE_POSITION_3D)
				a.track_set_path(pt, path)
				a.position_track_insert_key(pt, 0.0, rest.origin)
	return p

func _first_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var found := _first_player(c)
		if found != null:
			return found
	return null

# Plays a walking clip at the pace she is really moving, so her paws don't slide on the ground.
func _step(speed: float) -> void:
	var clip := "walk"
	var top := 2.4
	if speed > RUN_SPEED:
		clip = "run"
		top = 1.8
	elif speed > WALK_SPEED:
		clip = "trot"
		top = 2.2
	_play(clip, 0.16)
	if anim != null:
		anim.speed_scale = clampf(speed / float(GROUND_SPEED[clip]), 0.8, top)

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

func _play(clip: String, blend := 0.2) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	anim.speed_scale = 1.0
	if _state == clip and anim.is_playing():
		return
	anim.play(clip, blend)
	_state = clip

func react(id: String) -> void:
	# The cat answers whatever the player just did, so emotes feel like a conversation.
	if anim == null:
		return
	_rest = ""
	match id:
		"wave":
			_reaction = "greet"
			_say_meow()
		"dance":
			_reaction = "purr"
			_say_meow()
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

	model.rotation.y = lerp_angle(model.rotation.y, face_yaw, clampf(TURN * delta, 0.0, 1.0))
	# She banks into a turn instead of pivoting flat, and leans into a gallop.
	var want_lean := clampf(wrapf(face_yaw - model.rotation.y, -PI, PI) * 1.4, -0.22, 0.22) * trot
	lean = lerpf(lean, want_lean, clampf(8.0 * delta, 0.0, 1.0))
	fluff.rotation.z = lean

	# The clips do the stepping, breathing, ear flicks and tail; this only decides which one is right.
	if speed > 0.4:
		still_t = 0.0
	else:
		still_t += delta
	_reaction_t = maxf(_reaction_t - delta, 0.0)
	if _reaction_t <= 0.0:
		_reaction = ""
	_lock_t = maxf(_lock_t - delta, 0.0)

	if _reaction != "":
		_play(_reaction, 0.15)
		return

	if not is_on_floor():
		_rest = ""
		_play("hop", 0.08)
	elif speed > 0.4:
		if _rest != "":
			_rest = ""
			_lock_t = 0.34
			_play("stand_up", 0.1)
		elif _lock_t > 0.0:
			_play("stand_up", 0.1)
		else:
			_step(speed)
	elif _rest == "sleep":
		_play("sleep", 0.4)
	elif _rest == "sit":
		_play("sit_down" if _lock_t > 0.0 else "sit_idle", 0.25)
	elif still_t > SLEEP_AFTER:
		_rest = "sleep"
		_lock_t = 0.6
		_play("sleep", 0.4)
	elif still_t > SIT_AFTER:
		_rest = "sit"
		_lock_t = 0.55
		_play("sit_down", 0.2)
	else:
		_play("idle", 0.25)

	if face != null:
		var sleepy := _rest == "sleep"
		face.call("set_mood", "sleepy" if sleepy else "happy")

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
