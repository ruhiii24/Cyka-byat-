extends CharacterBody3D
# Orange tabby cat: the guide who trots after the player, hops up the ledges the player jumps
# onto, sits down when you stop, and meows now and then. Never fights and never blocks you - she is
# company, so the only job here is "stay close and be cute".
#
# She is a real four-legged animal: cat_rigged.glb carries a Skeleton3D with four jointed legs,
# paws, a tail chain, spine, neck, head and ears. Her painted head is the original sculpt; the
# standing body was built around it. Every step below comes from leg curves, not from sliding a
# statue about: a four-beat walk, a diagonal trot, a bunched gallop, and a sit when you stand still.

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
const WALK_SPEED := 4.4         # above this she breaks into a trot, above RUN_SPEED a gallop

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
		anim = _make_anim(cat, _cat_clips())
		var holder := BoneAttachment3D.new()
		holder.bone_name = "head"
		skel.add_child(holder)
		face = preload("res://face.gd").new()
		holder.add_child(face)
		face.setup({
			"eye_l": Vector3(-0.094, 0.662, 0.262),
			"eye_r": Vector3(0.094, 0.662, 0.262),
			"eye_size": Vector2(0.040, 0.024),
			"mouth": Vector3(0.0, 0.588, 0.300),
			"mouth_w": 0.021,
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

# --- Clip builder -------------------------------------------------------------
# Godot stores a bone's pose rotation as its full local rotation, so a clip that keys a bone has to
# carry that bone's rest orientation too, and a key that is left out leaves the bone lying flat
# along its parent. Her bones also do not share their parent's axes (the hips point backwards, the
# legs straight down), so the cat builds her own animations here instead of borrowing the biped
# helper: each bone keeps its rest orientation and is turned by the character-space angle a clip
# asks for. Positions are written as offsets from the rest position.

func _bone_quat(bone: String, euler_deg: Vector3) -> Quaternion:
	var idx := skel.find_bone(bone)
	if idx < 0:
		return Quaternion.IDENTITY
	var rest_local := skel.get_bone_rest(idx).basis.orthonormalized().get_rotation_quaternion()
	var parent_basis := Basis.IDENTITY
	var p := skel.get_bone_parent(idx)
	if p >= 0:
		parent_basis = skel.get_bone_global_rest(p).basis.orthonormalized()
	var world := Basis.from_euler(euler_deg * (PI / 180.0))
	return ((parent_basis.inverse() * world * parent_basis) * Basis(rest_local)).get_rotation_quaternion()

func _make_anim(root: Node3D, clips: Dictionary) -> AnimationPlayer:
	var p := AnimationPlayer.new()
	p.name = "Anim"
	root.add_child(p)
	var lib := AnimationLibrary.new()
	var skel_path := String(root.get_path_to(skel))
	var rot_bones := {}
	var pos_bones := {}
	for clip_name in clips:
		for t in clips[clip_name].get("tracks", []):
			if t.has("rot"):
				rot_bones[String(t.get("bone", ""))] = true
			if t.has("pos"):
				pos_bones[String(t.get("bone", ""))] = true
	for clip_name in clips:
		var spec: Dictionary = clips[clip_name]
		var a := Animation.new()
		a.length = maxf(float(spec.get("len", 1.0)), 0.05)
		a.loop_mode = Animation.LOOP_LINEAR if bool(spec.get("loop", true)) else Animation.LOOP_NONE
		for t in spec.get("tracks", []):
			var bone := String(t.get("bone", ""))
			var idx := skel.find_bone(bone)
			if idx < 0:
				continue
			var bone_path := NodePath("%s:%s" % [skel_path, bone])
			if t.has("rot"):
				var rt := a.add_track(Animation.TYPE_ROTATION_3D)
				a.track_set_path(rt, bone_path)
				a.track_set_interpolation_type(rt, Animation.INTERPOLATION_CUBIC)
				for key in t["rot"]:
					a.rotation_track_insert_key(rt, float(key[0]), _bone_quat(bone, key[1]))
			if t.has("pos"):
				var pt := a.add_track(Animation.TYPE_POSITION_3D)
				a.track_set_path(pt, bone_path)
				a.track_set_interpolation_type(pt, Animation.INTERPOLATION_CUBIC)
				var rest_origin := skel.get_bone_rest(idx).origin
				for key in t["pos"]:
					a.position_track_insert_key(pt, float(key[0]), rest_origin + (key[1] as Vector3))
		# a clip only writes the bones it mentions, so every other animated bone gets its rest key
		# or the previous clip's pose leaks through
		for bone in rot_bones:
			var rest_path := NodePath("%s:%s" % [skel_path, String(bone)])
			var has_rot := false
			for i in a.get_track_count():
				if a.track_get_type(i) == Animation.TYPE_ROTATION_3D and a.track_get_path(i) == rest_path:
					has_rot = true
					break
			if not has_rot:
				var idx2 := skel.find_bone(String(bone))
				if idx2 < 0:
					continue
				var rt2 := a.add_track(Animation.TYPE_ROTATION_3D)
				a.track_set_path(rt2, rest_path)
				a.rotation_track_insert_key(rt2, 0.0, skel.get_bone_rest(idx2).basis.orthonormalized().get_rotation_quaternion())
		for bone in pos_bones:
			var rest_path2 := NodePath("%s:%s" % [skel_path, String(bone)])
			var has_pos := false
			for i in a.get_track_count():
				if a.track_get_type(i) == Animation.TYPE_POSITION_3D and a.track_get_path(i) == rest_path2:
					has_pos = true
					break
			if not has_pos:
				var idx3 := skel.find_bone(String(bone))
				if idx3 < 0:
					continue
				var pt2 := a.add_track(Animation.TYPE_POSITION_3D)
				a.track_set_path(pt2, rest_path2)
				a.position_track_insert_key(pt2, 0.0, skel.get_bone_rest(idx3).origin)
		lib.add_animation(clip_name, a)
	p.add_animation_library("", lib)
	return p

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

# --- Clips --------------------------------------------------------------------
# Clips are written in character space (X sideways, Y up, Z forward) and turned into bone space by
# anim_lib.gd, so a negative X on a leg always swings it forward. Gaits are curves sampled around a
# closed 0..1 cycle; the phase argument shifts a limb's part of the stride, which is how a walk
# visits the four legs in sequence and a trot pairs them diagonally.

func _sample(curve: Array, p: float) -> Vector3:
	var q := fposmod(p, 1.0)
	for i in curve.size() - 1:
		var a: Array = curve[i]
		var b: Array = curve[i + 1]
		var p0: float = float(a[0])
		var p1: float = float(b[0])
		if q >= p0 and q <= p1:
			var f := 0.0 if is_equal_approx(p1, p0) else (q - p0) / (p1 - p0)
			return (a[1] as Vector3).lerp(b[1] as Vector3, f)
	return curve[curve.size() - 1][1] as Vector3

func _track(bone: String, curve: Array, phase: float, length: float, steps := 8) -> Dictionary:
	var keys := []
	for i in steps + 1:
		var p := float(i) / steps
		keys.append([p * length, _sample(curve, p - phase)])
	return {"bone": bone, "rot": keys}

func _legs(upper: Array, knee: Array, paw: Array, phase_off: float, length: float, steps := 8) -> Array:
	# front-left is phase 0; the walk visits front-left, hind-right, front-right, hind-left
	return [
		_track("upperleg.L", upper, phase_off, length, steps),
		_track("lowerleg.L", knee, phase_off, length, steps),
		_track("paw.L", paw, phase_off, length, steps),
		_track("thigh.R", upper, phase_off + 0.25, length, steps),
		_track("shin.R", knee, phase_off + 0.25, length, steps),
		_track("hindpaw.R", paw, phase_off + 0.25, length, steps),
		_track("upperleg.R", upper, phase_off + 0.5, length, steps),
		_track("lowerleg.R", knee, phase_off + 0.5, length, steps),
		_track("paw.R", paw, phase_off + 0.5, length, steps),
		_track("thigh.L", upper, phase_off + 0.75, length, steps),
		_track("shin.L", knee, phase_off + 0.75, length, steps),
		_track("hindpaw.L", paw, phase_off + 0.75, length, steps),
	]

func _trot_legs(upper: Array, knee: Array, paw: Array, length: float, steps := 8) -> Array:
	# diagonal pairs move together: front-left with hind-right, front-right with hind-left
	return [
		_track("upperleg.L", upper, 0.0, length, steps),
		_track("lowerleg.L", knee, 0.0, length, steps),
		_track("paw.L", paw, 0.0, length, steps),
		_track("thigh.R", upper, 0.0, length, steps),
		_track("shin.R", knee, 0.0, length, steps),
		_track("hindpaw.R", paw, 0.0, length, steps),
		_track("upperleg.R", upper, 0.5, length, steps),
		_track("lowerleg.R", knee, 0.5, length, steps),
		_track("paw.R", paw, 0.5, length, steps),
		_track("thigh.L", upper, 0.5, length, steps),
		_track("shin.L", knee, 0.5, length, steps),
		_track("hindpaw.L", paw, 0.5, length, steps),
	]

func _tail(length: float, lift: float, sway: float, speed_off: float) -> Array:
	# each segment lags the one before it, so the tail follows rather than snaps
	var out := []
	var bones := ["tail.1", "tail.2", "tail.3", "tail.4"]
	for i in bones.size():
		var amp := sway * (1.0 + 0.35 * i)
		var curve := [
			[0.0, Vector3(lift, 0, -amp)],
			[0.25, Vector3(lift - 1.0, 0, 0)],
			[0.5, Vector3(lift, 0, amp)],
			[0.75, Vector3(lift - 1.0, 0, 0)],
			[1.0, Vector3(lift, 0, -amp)],
		]
		out.append(_track(bones[i], curve, speed_off * i, length, 8))
	return out

func _cat_clips() -> Dictionary:
	var Z := Vector3.ZERO
	var clips := {}

	# --- walk: four beats, a small body bob each time a paw lands
	var wl := 0.78
	var w_up := [
		[0.0, Vector3(-20, 0, 0)], [0.2, Vector3(-6, 0, 0)], [0.45, Vector3(16, 0, 0)],
		[0.62, Vector3(20, 0, 0)], [0.8, Vector3(6, 0, 0)], [1.0, Vector3(-20, 0, 0)],
	]
	var w_kn := [
		[0.0, Vector3(8, 0, 0)], [0.45, Vector3(5, 0, 0)], [0.62, Vector3(36, 0, 0)],
		[0.85, Vector3(26, 0, 0)], [1.0, Vector3(8, 0, 0)],
	]
	var w_pw := [
		[0.0, Vector3(-8, 0, 0)], [0.45, Vector3(10, 0, 0)], [0.7, Vector3(0, 0, 0)],
		[1.0, Vector3(-8, 0, 0)],
	]
	var w_bob := [
		[0.0, Vector3(0, -0.006, 0)], [0.25, Vector3(0, 0.008, 0)], [0.5, Vector3(0, -0.006, 0)],
		[0.75, Vector3(0, 0.008, 0)], [1.0, Vector3(0, -0.006, 0)],
	]
	var w_chest := [
		[0.0, Vector3(1.5, -3, 0)], [0.5, Vector3(1.5, 3, 0)], [1.0, Vector3(1.5, -3, 0)],
	]
	var w_head := [
		[0.0, Vector3(2, -2, 1)], [0.25, Vector3(0, 0, 0)], [0.5, Vector3(2, 2, -1)],
		[0.75, Vector3(0, 0, 0)], [1.0, Vector3(2, -2, 1)],
	]
	clips["walk"] = {"len": wl, "loop": true, "tracks":
		_legs(w_up, w_kn, w_pw, 0.0, wl) + [
			{"bone": "hips", "pos": _track("hips", w_bob, 0.0, wl, 8)["rot"]},
			_track("chest", w_chest, 0.0, wl),
			_track("head", w_head, 0.0, wl),
		] + _tail(wl, -3, 7, 0.1)}

	# --- trot: diagonal pairs, a livelier bounce
	var tl := 0.46
	var t_up := [
		[0.0, Vector3(-26, 0, 0)], [0.2, Vector3(-4, 0, 0)], [0.5, Vector3(22, 0, 0)],
		[0.68, Vector3(26, 0, 0)], [0.85, Vector3(4, 0, 0)], [1.0, Vector3(-26, 0, 0)],
	]
	var t_kn := [
		[0.0, Vector3(12, 0, 0)], [0.5, Vector3(6, 0, 0)], [0.68, Vector3(48, 0, 0)],
		[0.9, Vector3(30, 0, 0)], [1.0, Vector3(12, 0, 0)],
	]
	var t_pw := [
		[0.0, Vector3(-10, 0, 0)], [0.5, Vector3(14, 0, 0)], [0.75, Vector3(2, 0, 0)],
		[1.0, Vector3(-10, 0, 0)],
	]
	var t_bob := [
		[0.0, Vector3(0, -0.012, 0)], [0.25, Vector3(0, 0.016, 0)], [0.5, Vector3(0, -0.012, 0)],
		[0.75, Vector3(0, 0.016, 0)], [1.0, Vector3(0, -0.012, 0)],
	]
	var t_chest := [
		[0.0, Vector3(3, -5, 0)], [0.25, Vector3(3, 0, 0)], [0.5, Vector3(3, 5, 0)],
		[0.75, Vector3(3, 0, 0)], [1.0, Vector3(3, -5, 0)],
	]
	var t_head := [
		[0.0, Vector3(3, -3, 2)], [0.25, Vector3(-1, 0, 0)], [0.5, Vector3(3, 3, -2)],
		[0.75, Vector3(-1, 0, 0)], [1.0, Vector3(3, -3, 2)],
	]
	clips["trot"] = {"len": tl, "loop": true, "tracks":
		_trot_legs(t_up, t_kn, t_pw, tl) + [
			{"bone": "hips", "pos": _track("hips", t_bob, 0.0, tl, 8)["rot"]},
			_track("chest", t_chest, 0.0, tl),
			_track("head", t_head, 0.0, tl),
		] + _tail(tl, -6, 10, 0.12)}

	# --- gallop: front legs bunch, spine flexes, body stretches and gathers
	var gl := 0.36
	var g_up := [
		[0.0, Vector3(-34, 0, 0)], [0.25, Vector3(-10, 0, 0)], [0.5, Vector3(28, 0, 0)],
		[0.7, Vector3(34, 0, 0)], [0.88, Vector3(6, 0, 0)], [1.0, Vector3(-34, 0, 0)],
	]
	var g_kn := [
		[0.0, Vector3(20, 0, 0)], [0.5, Vector3(10, 0, 0)], [0.7, Vector3(62, 0, 0)],
		[0.9, Vector3(40, 0, 0)], [1.0, Vector3(20, 0, 0)],
	]
	var g_pw := [
		[0.0, Vector3(-14, 0, 0)], [0.5, Vector3(18, 0, 0)], [0.75, Vector3(4, 0, 0)],
		[1.0, Vector3(-14, 0, 0)],
	]
	var g_spine := [
		[0.0, Vector3(-4, 0, 0)], [0.25, Vector3(6, 0, 0)], [0.5, Vector3(-4, 0, 0)],
		[0.75, Vector3(6, 0, 0)], [1.0, Vector3(-4, 0, 0)],
	]
	var g_bob := [
		[0.0, Vector3(0, 0.01, 0)], [0.2, Vector3(0, -0.02, 0)], [0.45, Vector3(0, 0.03, 0)],
		[0.7, Vector3(0, -0.01, 0)], [0.85, Vector3(0, 0.012, 0)], [1.0, Vector3(0, 0.01, 0)],
	]
	clips["run"] = {"len": gl, "loop": true, "tracks":
		_trot_legs(g_up, g_kn, g_pw, gl) + [
			{"bone": "hips", "pos": _track("hips", g_bob, 0.0, gl, 10)["rot"]},
			_track("spine", g_spine, 0.0, gl),
			_track("chest", g_spine, 0.25, gl),
			_track("head", g_spine, 0.5, gl),
		] + _tail(gl, -14, 14, 0.14)}

	# --- air: legs gathered under her, tail up for balance
	clips["hop"] = {"len": 0.42, "loop": false, "tracks": [
		{"bone": "hips", "pos": [[0.0, Z], [0.12, Vector3(0, 0.02, 0)], [0.42, Z]]},
		{"bone": "upperleg.L", "rot": [[0.0, Z], [0.12, Vector3(-30, 0, 0)], [0.42, Z]]},
		{"bone": "upperleg.R", "rot": [[0.0, Z], [0.12, Vector3(-30, 0, 0)], [0.42, Z]]},
		{"bone": "lowerleg.L", "rot": [[0.0, Z], [0.12, Vector3(46, 0, 0)], [0.42, Z]]},
		{"bone": "lowerleg.R", "rot": [[0.0, Z], [0.12, Vector3(46, 0, 0)], [0.42, Z]]},
		{"bone": "thigh.L", "rot": [[0.0, Z], [0.12, Vector3(26, 0, 0)], [0.42, Z]]},
		{"bone": "thigh.R", "rot": [[0.0, Z], [0.12, Vector3(26, 0, 0)], [0.42, Z]]},
		{"bone": "shin.L", "rot": [[0.0, Z], [0.12, Vector3(-28, 0, 0)], [0.42, Z]]},
		{"bone": "shin.R", "rot": [[0.0, Z], [0.12, Vector3(-28, 0, 0)], [0.42, Z]]},
		{"bone": "spine", "rot": [[0.0, Z], [0.12, Vector3(-8, 0, 0)], [0.42, Z]]},
		{"bone": "head", "rot": [[0.0, Z], [0.12, Vector3(8, 0, 0)], [0.42, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Z], [0.12, Vector3(-18, 0, 0)], [0.42, Z]]},
		{"bone": "tail.2", "rot": [[0.0, Z], [0.12, Vector3(-12, 0, 0)], [0.42, Z]]},
	]}

	# --- idle: breathing, ear flicks, slow look around, tail tip ticking
	clips["idle"] = {"len": 3.6, "loop": true, "tracks": [
		{"bone": "chest", "rot": [[0.0, Z], [1.8, Vector3(1.6, 0, 0)], [3.6, Z]]},
		{"bone": "hips", "pos": [[0.0, Z], [1.8, Vector3(0, 0.005, 0)], [3.6, Z]]},
		{"bone": "neck", "rot": [[0.0, Z], [1.0, Vector3(0, 5, 0)], [2.3, Vector3(0, -6, 0)], [3.6, Z]]},
		{"bone": "head", "rot": [[0.0, Z], [0.8, Vector3(-2, 7, 3)], [1.7, Vector3(1, 2, -2)], [2.7, Vector3(-1, -8, 2)], [3.6, Z]]},
		{"bone": "ear.L", "rot": [[0.0, Z], [1.1, Z], [1.18, Vector3(0, 0, 16)], [1.32, Z], [3.6, Z]]},
		{"bone": "ear.R", "rot": [[0.0, Z], [2.3, Z], [2.38, Vector3(0, 0, -14)], [2.52, Z], [3.6, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Vector3(-4, 0, -6)], [1.2, Vector3(-4, 0, 6)], [2.4, Vector3(-4, 0, -6)], [3.6, Vector3(-4, 0, 6)]]},
		{"bone": "tail.2", "rot": [[0.0, Vector3(-3, 0, 4)], [1.2, Vector3(-3, 0, -6)], [2.4, Vector3(-3, 0, 4)], [3.6, Vector3(-3, 0, -6)]]},
		{"bone": "tail.3", "rot": [[0.0, Vector3(-2, 0, -8)], [1.2, Vector3(-2, 0, 8)], [2.4, Vector3(-2, 0, -8)], [3.6, Vector3(-2, 0, 8)]]},
		{"bone": "tail.4", "rot": [[0.0, Vector3(0, 0, 10)], [1.2, Vector3(0, 0, -10)], [2.4, Vector3(0, 0, 10)], [3.6, Vector3(0, 0, -10)]]},
	]}

	# --- sit: she settles into a loaf - front legs tucked, haunches folded, tail curled round
	clips["sit_down"] = {"len": 0.55, "loop": false, "tracks": [
		{"bone": "hips", "pos": [[0.0, Z], [0.55, Vector3(0, -0.115, -0.01)]]},
		{"bone": "hips", "rot": [[0.0, Z], [0.55, Vector3(-4, 0, 0)]]},
		{"bone": "upperleg.L", "rot": [[0.0, Z], [0.55, Vector3(22, 0, 6)]]},
		{"bone": "upperleg.R", "rot": [[0.0, Z], [0.55, Vector3(22, 0, -6)]]},
		{"bone": "lowerleg.L", "rot": [[0.0, Z], [0.55, Vector3(34, 0, 0)]]},
		{"bone": "lowerleg.R", "rot": [[0.0, Z], [0.55, Vector3(34, 0, 0)]]},
		{"bone": "paw.L", "rot": [[0.0, Z], [0.55, Vector3(-46, 0, 0)]]},
		{"bone": "paw.R", "rot": [[0.0, Z], [0.55, Vector3(-46, 0, 0)]]},
		{"bone": "thigh.L", "rot": [[0.0, Z], [0.55, Vector3(-34, 0, 8)]]},
		{"bone": "thigh.R", "rot": [[0.0, Z], [0.55, Vector3(-34, 0, -8)]]},
		{"bone": "shin.L", "rot": [[0.0, Z], [0.55, Vector3(62, 0, 0)]]},
		{"bone": "shin.R", "rot": [[0.0, Z], [0.55, Vector3(62, 0, 0)]]},
		{"bone": "hindpaw.L", "rot": [[0.0, Z], [0.55, Vector3(-26, 0, 0)]]},
		{"bone": "hindpaw.R", "rot": [[0.0, Z], [0.55, Vector3(-26, 0, 0)]]},
		{"bone": "chest", "rot": [[0.0, Z], [0.55, Vector3(4, 0, 0)]]},
		{"bone": "head", "rot": [[0.0, Z], [0.55, Vector3(-5, 0, 0)]]},
		{"bone": "tail.1", "rot": [[0.0, Z], [0.55, Vector3(8, 0, 26)]]},
		{"bone": "tail.2", "rot": [[0.0, Z], [0.55, Vector3(6, 0, 34)]]},
		{"bone": "tail.3", "rot": [[0.0, Z], [0.55, Vector3(4, 0, 30)]]},
		{"bone": "tail.4", "rot": [[0.0, Z], [0.55, Vector3(0, 0, 20)]]},
	]}

	clips["sit_idle"] = {"len": 3.8, "loop": true, "tracks": [
		{"bone": "hips", "pos": [[0.0, Vector3(0, -0.115, -0.01)], [1.9, Vector3(0, -0.121, -0.01)], [3.8, Vector3(0, -0.115, -0.01)]]},
		{"bone": "hips", "rot": [[0.0, Vector3(-4, 0, 0)]]},
		{"bone": "upperleg.L", "rot": [[0.0, Vector3(22, 0, 6)]]},
		{"bone": "upperleg.R", "rot": [[0.0, Vector3(22, 0, -6)]]},
		{"bone": "lowerleg.L", "rot": [[0.0, Vector3(34, 0, 0)]]},
		{"bone": "lowerleg.R", "rot": [[0.0, Vector3(34, 0, 0)]]},
		{"bone": "paw.L", "rot": [[0.0, Vector3(-46, 0, 0)]]},
		{"bone": "paw.R", "rot": [[0.0, Vector3(-46, 0, 0)]]},
		{"bone": "thigh.L", "rot": [[0.0, Vector3(-34, 0, 8)]]},
		{"bone": "thigh.R", "rot": [[0.0, Vector3(-34, 0, -8)]]},
		{"bone": "shin.L", "rot": [[0.0, Vector3(62, 0, 0)]]},
		{"bone": "shin.R", "rot": [[0.0, Vector3(62, 0, 0)]]},
		{"bone": "hindpaw.L", "rot": [[0.0, Vector3(-26, 0, 0)]]},
		{"bone": "hindpaw.R", "rot": [[0.0, Vector3(-26, 0, 0)]]},
		{"bone": "chest", "rot": [[0.0, Vector3(4, 0, 0)], [1.9, Vector3(6, 0, 0)], [3.8, Vector3(4, 0, 0)]]},
		{"bone": "neck", "rot": [[0.0, Z], [1.2, Vector3(0, 7, 0)], [2.6, Vector3(0, -7, 0)], [3.8, Z]]},
		{"bone": "head", "rot": [[0.0, Vector3(-5, 0, 0)], [1.2, Vector3(-4, 9, 0)], [2.6, Vector3(-6, -9, 0)], [3.8, Vector3(-5, 0, 0)]]},
		{"bone": "ear.L", "rot": [[0.0, Z], [2.0, Z], [2.08, Vector3(0, 0, 15)], [2.22, Z], [3.8, Z]]},
		{"bone": "ear.R", "rot": [[0.0, Z], [0.9, Z], [0.98, Vector3(0, 0, -12)], [1.12, Z], [3.8, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Vector3(8, 0, 22)], [1.9, Vector3(8, 0, 32)], [3.8, Vector3(8, 0, 22)]]},
		{"bone": "tail.2", "rot": [[0.0, Vector3(6, 0, 30)], [1.9, Vector3(6, 0, 42)], [3.8, Vector3(6, 0, 30)]]},
		{"bone": "tail.3", "rot": [[0.0, Vector3(4, 0, 26)], [1.9, Vector3(4, 0, 38)], [3.8, Vector3(4, 0, 26)]]},
		{"bone": "tail.4", "rot": [[0.0, Vector3(0, 0, 16)], [1.9, Vector3(0, 0, 28)], [3.8, Vector3(0, 0, 16)]]},
	]}

	clips["stand_up"] = {"len": 0.38, "loop": false, "tracks": [
		{"bone": "hips", "pos": [[0.0, Vector3(0, -0.115, -0.01)], [0.38, Z]]},
		{"bone": "hips", "rot": [[0.0, Vector3(-4, 0, 0)], [0.38, Z]]},
		{"bone": "upperleg.L", "rot": [[0.0, Vector3(22, 0, 6)], [0.38, Z]]},
		{"bone": "upperleg.R", "rot": [[0.0, Vector3(22, 0, -6)], [0.38, Z]]},
		{"bone": "lowerleg.L", "rot": [[0.0, Vector3(34, 0, 0)], [0.38, Z]]},
		{"bone": "lowerleg.R", "rot": [[0.0, Vector3(34, 0, 0)], [0.38, Z]]},
		{"bone": "paw.L", "rot": [[0.0, Vector3(-46, 0, 0)], [0.38, Z]]},
		{"bone": "paw.R", "rot": [[0.0, Vector3(-46, 0, 0)], [0.38, Z]]},
		{"bone": "thigh.L", "rot": [[0.0, Vector3(-34, 0, 8)], [0.38, Z]]},
		{"bone": "thigh.R", "rot": [[0.0, Vector3(-34, 0, -8)], [0.38, Z]]},
		{"bone": "shin.L", "rot": [[0.0, Vector3(62, 0, 0)], [0.38, Z]]},
		{"bone": "shin.R", "rot": [[0.0, Vector3(62, 0, 0)], [0.38, Z]]},
		{"bone": "hindpaw.L", "rot": [[0.0, Vector3(-26, 0, 0)], [0.38, Z]]},
		{"bone": "hindpaw.R", "rot": [[0.0, Vector3(-26, 0, 0)], [0.38, Z]]},
		{"bone": "chest", "rot": [[0.0, Vector3(4, 0, 0)], [0.38, Z]]},
		{"bone": "head", "rot": [[0.0, Vector3(-5, 0, 0)], [0.38, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Vector3(8, 0, 26)], [0.38, Z]]},
		{"bone": "tail.2", "rot": [[0.0, Vector3(6, 0, 34)], [0.38, Z]]},
		{"bone": "tail.3", "rot": [[0.0, Vector3(4, 0, 30)], [0.38, Z]]},
		{"bone": "tail.4", "rot": [[0.0, Vector3(0, 0, 20)], [0.38, Z]]},
	]}

	# --- asleep: chin down, ears slack, tail wrapped, slow deep breathing
	clips["sleep"] = {"len": 4.4, "loop": true, "tracks": [
		{"bone": "hips", "pos": [[0.0, Vector3(0, -0.125, -0.01)], [2.2, Vector3(0, -0.131, -0.01)], [4.4, Vector3(0, -0.125, -0.01)]]},
		{"bone": "hips", "rot": [[0.0, Vector3(-6, 0, 0)]]},
		{"bone": "thigh.L", "rot": [[0.0, Vector3(-34, 0, 10)]]},
		{"bone": "thigh.R", "rot": [[0.0, Vector3(-34, 0, -10)]]},
		{"bone": "shin.L", "rot": [[0.0, Vector3(64, 0, 0)]]},
		{"bone": "shin.R", "rot": [[0.0, Vector3(64, 0, 0)]]},
		{"bone": "hindpaw.L", "rot": [[0.0, Vector3(-26, 0, 0)]]},
		{"bone": "hindpaw.R", "rot": [[0.0, Vector3(-26, 0, 0)]]},
		{"bone": "upperleg.L", "rot": [[0.0, Vector3(24, 0, 6)]]},
		{"bone": "upperleg.R", "rot": [[0.0, Vector3(24, 0, -6)]]},
		{"bone": "lowerleg.L", "rot": [[0.0, Vector3(36, 0, 0)]]},
		{"bone": "lowerleg.R", "rot": [[0.0, Vector3(36, 0, 0)]]},
		{"bone": "paw.L", "rot": [[0.0, Vector3(-48, 0, 0)]]},
		{"bone": "paw.R", "rot": [[0.0, Vector3(-48, 0, 0)]]},
		{"bone": "chest", "rot": [[0.0, Vector3(6, 0, 0)], [2.2, Vector3(9, 0, 0)], [4.4, Vector3(6, 0, 0)]]},
		{"bone": "neck", "rot": [[0.0, Vector3(24, 0, 0)], [2.2, Vector3(27, 0, 0)], [4.4, Vector3(24, 0, 0)]]},
		{"bone": "head", "rot": [[0.0, Vector3(20, 0, 5)], [2.2, Vector3(23, 0, 5)], [4.4, Vector3(20, 0, 5)]]},
		{"bone": "ear.L", "rot": [[0.0, Vector3(0, 0, -12)]]},
		{"bone": "ear.R", "rot": [[0.0, Vector3(0, 0, 12)]]},
		{"bone": "tail.1", "rot": [[0.0, Vector3(9, 0, 28)]]},
		{"bone": "tail.2", "rot": [[0.0, Vector3(7, 0, 40)]]},
		{"bone": "tail.3", "rot": [[0.0, Vector3(5, 0, 36)]]},
		{"bone": "tail.4", "rot": [[0.0, Vector3(0, 0, 24)]]},
	]}

	# --- reactions: she answers the player's emotes
	clips["greet"] = {"len": 1.1, "loop": false, "tracks": [
		{"bone": "neck", "rot": [[0.0, Z], [0.2, Vector3(-12, 0, 0)], [0.9, Vector3(-9, 0, 0)], [1.1, Z]]},
		{"bone": "head", "rot": [[0.0, Z], [0.2, Vector3(-14, 0, 5)], [0.6, Vector3(-9, 0, -5)], [1.1, Z]]},
		{"bone": "ear.L", "rot": [[0.0, Z], [0.2, Vector3(0, 0, 14)], [1.1, Z]]},
		{"bone": "ear.R", "rot": [[0.0, Z], [0.2, Vector3(0, 0, -14)], [1.1, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Z], [0.2, Vector3(-16, 0, 0)], [0.7, Vector3(-10, 0, 10)], [1.1, Z]]},
		{"bone": "tail.2", "rot": [[0.0, Z], [0.3, Vector3(-12, 0, 0)], [1.1, Z]]},
	]}

	clips["purr"] = {"len": 0.7, "loop": true, "tracks": [
		{"bone": "chest", "rot": [[0.0, Z], [0.175, Vector3(2.2, 0, 0)], [0.35, Z], [0.525, Vector3(2.2, 0, 0)], [0.7, Z]]},
		{"bone": "head", "rot": [[0.0, Z], [0.35, Vector3(1, 4, 0)], [0.7, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Vector3(-4, 0, -8)], [0.35, Vector3(-4, 0, 8)], [0.7, Vector3(-4, 0, -8)]]},
		{"bone": "tail.2", "rot": [[0.0, Vector3(-3, 0, 8)], [0.35, Vector3(-3, 0, -8)], [0.7, Vector3(-3, 0, 8)]]},
		{"bone": "tail.3", "rot": [[0.0, Vector3(-2, 0, -10)], [0.35, Vector3(-2, 0, 10)], [0.7, Vector3(-2, 0, -10)]]},
	]}

	clips["stretch"] = {"len": 1.8, "loop": false, "tracks": [
		{"bone": "spine", "rot": [[0.0, Z], [0.5, Vector3(-12, 0, 0)], [1.4, Vector3(-9, 0, 0)], [1.8, Z]]},
		{"bone": "chest", "rot": [[0.0, Z], [0.5, Vector3(-8, 0, 0)], [1.8, Z]]},
		{"bone": "neck", "rot": [[0.0, Z], [0.5, Vector3(-16, 0, 0)], [1.4, Vector3(-11, 0, 0)], [1.8, Z]]},
		{"bone": "head", "rot": [[0.0, Z], [0.5, Vector3(-18, 0, 0)], [1.4, Vector3(-13, 0, 0)], [1.8, Z]]},
		{"bone": "upperleg.L", "rot": [[0.0, Z], [0.5, Vector3(-26, 0, 0)], [1.4, Vector3(-20, 0, 0)], [1.8, Z]]},
		{"bone": "upperleg.R", "rot": [[0.0, Z], [0.5, Vector3(-26, 0, 0)], [1.4, Vector3(-20, 0, 0)], [1.8, Z]]},
		{"bone": "hips", "pos": [[0.0, Z], [0.5, Vector3(0, -0.04, 0)], [1.4, Vector3(0, -0.03, 0)], [1.8, Z]]},
		{"bone": "tail.1", "rot": [[0.0, Z], [0.5, Vector3(-22, 0, 0)], [1.4, Vector3(-16, 0, 0)], [1.8, Z]]},
		{"bone": "tail.2", "rot": [[0.0, Z], [0.6, Vector3(-16, 0, 0)], [1.8, Z]]},
	]}
	return clips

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
			_play("run" if speed > 4.6 else ("walk" if speed < WALK_SPEED else "trot"), 0.16)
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
