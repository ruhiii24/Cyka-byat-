extends CharacterBody3D
# Bleach-style Hollows: masked minions with a hole in their chest.
# Four looks, all built from low-poly primitives:
#   grunt - tall, thin, long beaked mask
#   beast - four-legged, mask on the front, spikes on its back
#   brute - huge, horned round mask, heavy fists
#   wisp  - small and floating, big oval eyes, no legs
# They wander around where they spawned, chase the player when close, and are
# killed by the player's roll (or by landing on their head).

signal died

const GRAVITY := 18.0
const BODY := Color("2a2433")
const BODY_HI := Color("3a3348")
const MASK := Color("f5f1e6")
const MASK_DIM := Color("ded6c4")
const INK := Color("0a0910")
const EYE := Color("ffcf4d")
const CLAW := Color("e8e0cf")

var kind := "grunt"
var hp := 2
var slow_t := 0.0
var speed := 2.4
var chase_range := 15.0
var home := Vector3.ZERO
var player: Node3D = null
var model: Node3D
var alive := true
var t := 0.0
var wander_t := 0.0
var wander_dir := Vector3.ZERO
var bump_cd := 0.0
var skel: Skeleton3D
var anim: AnimationPlayer
var _clip := ""

func _ready() -> void:
	add_to_group("hollows")
	home = global_position
	_build_body()
	_build_model()
	_build_rig()
	player = get_tree().get_first_node_in_group("player")
	if player == null:
		player = _find_player(get_tree().current_scene)

func _find_player(n: Node) -> Node:
	if n == null:
		return null
	if n.get_script() != null and str(n.get_script().resource_path).ends_with("player.gd"):
		return n
	for c in n.get_children():
		var f := _find_player(c)
		if f != null:
			return f
	return null

# --- Body and movement --------------------------------------------------------

func _build_body() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	if kind == "brute":
		cap.radius = 0.6
		cap.height = 2.0
		cs.position.y = 1.0
		hp = 5
		speed = 1.9
		chase_range = 17.0
	elif kind == "beast":
		cap.radius = 0.45
		cap.height = 1.1
		cs.position.y = 0.55
		hp = 3
		speed = 3.3
		chase_range = 16.0
	elif kind == "wisp":
		cap.radius = 0.38
		cap.height = 1.1
		cs.position.y = 0.75
		hp = 2
		speed = 2.1
		chase_range = 13.0
	else:
		cap.radius = 0.4
		cap.height = 1.5
		cs.position.y = 0.75
		hp = 2
		speed = 2.6
		chase_range = 15.0
	cs.shape = cap
	add_child(cs)

func _physics_process(delta: float) -> void:
	if not alive:
		return
	t += delta
	bump_cd = maxf(bump_cd - delta, 0.0)
	slow_t = maxf(slow_t - delta, 0.0)

	if kind == "wisp":
		velocity.y = sin(t * 2.2) * 0.6   # no gravity: it hovers
	elif is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= GRAVITY * delta

	var dir := Vector3.ZERO
	if player != null and is_instance_valid(player):
		var to: Vector3 = player.global_position - global_position
		to.y = 0.0
		if to.length() < chase_range:
			dir = to.normalized()
	wander_t -= delta
	if dir == Vector3.ZERO:
		if wander_t <= 0.0:
			wander_t = randf_range(1.6, 3.4)
			wander_dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			if (global_position + wander_dir * 3.0 - home).length() > 9.0:
				wander_dir = (home - global_position)
				wander_dir.y = 0.0
				wander_dir = wander_dir.normalized()
		dir = wander_dir
		var slow := 0.35 if slow_t > 0.0 else 1.0   # frozen by Sode no Shirayuki
		velocity.x = move_toward(velocity.x, dir.x * speed * 0.45 * slow, 12.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * speed * 0.45 * slow, 12.0 * delta)
	else:
		var chase := 0.35 if slow_t > 0.0 else 1.0
		velocity.x = move_toward(velocity.x, dir.x * speed * chase, 10.0 * delta)
		velocity.z = move_toward(velocity.z, dir.z * speed * chase, 10.0 * delta)

	move_and_slide()

	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 0.15:
		var want := atan2(flat.x, flat.z)
		model.rotation.y = lerp_angle(model.rotation.y, want, 8.0 * delta)
	_animate(delta)
	_check_player()

func _animate(delta: float) -> void:
	# The body's life now comes from bone animation, not from shaking the whole model about.
	if kind == "wisp":
		model.position.y = sin(t * 2.2 + 1.0) * 0.12   # it hovers, so the root may float
	var speed := Vector2(velocity.x, velocity.z).length()
	_play("walk" if speed > 0.3 else "idle", 0.2)

func _play(clip: String, blend := 0.2) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	if _clip == clip and anim.is_playing():
		return
	anim.play(clip, blend)
	_clip = clip

func _check_player() -> void:
	if player == null or not is_instance_valid(player):
		return
	var pd: Vector3 = player.global_position - global_position
	pd.y = 0.0
	if pd.length() > 1.25:
		return
	if bump_cd <= 0.0:
		bump_cd = 0.8
		if player.has_method("bump"):
			player.call("bump", pd.normalized(), 8.0)

# --- Death --------------------------------------------------------------------

# Only the sword hurts them: no punching, no rolling through them.
func hurt(dmg: int) -> void:
	if not alive:
		return
	hp -= dmg
	GodFeel.hit_stop(0.05, 0.05)
	GodFeel.shake_3d(0.4)
	if hp <= 0:
		kill()
		return
	var tw := create_tween()
	tw.tween_property(model, "scale", Vector3(1.16, 0.88, 1.16), 0.07)
	tw.tween_property(model, "scale", Vector3.ONE, 0.13)

func freeze(seconds: float) -> void:
	slow_t = maxf(slow_t, seconds)

func kill() -> void:
	if not alive:
		return
	alive = false
	remove_from_group("hollows")
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	died.emit()
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(model, "scale", Vector3(1.3, 0.05, 1.3), 0.28)
	tw.tween_property(model, "rotation:y", model.rotation.y + 2.4, 0.28)
	tw.chain().tween_callback(queue_free)

# --- Models -------------------------------------------------------------------

const PS1 := preload("res://ps1.gd")

func _mat(c: Color) -> ShaderMaterial:
	return PS1.mat(c)

func _glow(c: Color) -> ShaderMaterial:
	return PS1.glow(c, 1.8)

func _ball(parent: Node3D, color: Color, pos: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radial_segments = 8
	sm.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = sm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _tube(parent: Node3D, r_top: float, r_bot: float, h: float, color: Color, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 7
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi

func _spike(parent: Node3D, r: float, h: float, color: Color, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	return _tube(parent, 0.0, r, h, color, pos, rot)

func _build_model() -> void:
	model = Node3D.new()
	model.name = "Model"
	add_child(model)
	if kind == "beast":
		_build_beast()
	elif kind == "brute":
		_build_brute()
	elif kind == "wisp":
		_build_wisp()
	else:
		_build_grunt()

func _eye(parent: Node3D, pos: Vector3, scl: Vector3) -> void:
	_ball(parent, INK, pos, scl)
	var g := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radial_segments = 6
	sm.rings = 3
	g.mesh = sm
	g.material_override = _glow(EYE)
	g.position = pos + Vector3(0, 0, 0.035)
	g.scale = scl * 0.5
	parent.add_child(g)

func _hole(parent: Node3D, pos: Vector3, r: float) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = 0.05
	cm.radial_segments = 9
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = _mat(INK)
	mi.position = pos
	mi.rotation_degrees = Vector3(90, 0, 0)
	parent.add_child(mi)

# Tall thin hollow with a long beaked mask.
func _build_grunt() -> void:
	_tube(model, 0.07, 0.09, 0.7, BODY_HI, Vector3(-0.15, 0.35, 0))
	_tube(model, 0.07, 0.09, 0.7, BODY_HI, Vector3(0.15, 0.35, 0))
	_tube(model, 0.26, 0.46, 1.15, BODY, Vector3(0, 0.95, 0))
	_ball(model, BODY, Vector3(-0.3, 1.35, 0), Vector3(0.5, 0.45, 0.5))
	_ball(model, BODY, Vector3(0.3, 1.35, 0), Vector3(0.5, 0.45, 0.5))
	_tube(model, 0.07, 0.07, 0.75, BODY, Vector3(-0.36, 1.0, 0.02), Vector3(0, 0, -8))
	_tube(model, 0.07, 0.07, 0.75, BODY, Vector3(0.36, 1.0, 0.02), Vector3(0, 0, 8))
	for s in [-1.0, 1.0]:
		for k in 3:
			_spike(model, 0.02, 0.16, CLAW, Vector3(0.36 * s, 0.62, 0.06 + k * 0.045 - 0.045), Vector3(180, 0, 0))
	_hole(model, Vector3(0, 1.12, 0.3), 0.15)
	_tube(model, 0.12, 0.14, 0.1, BODY_HI, Vector3(0, 1.5, 0))
	_ball(model, MASK, Vector3(0, 1.78, 0.02), Vector3(0.62, 0.78, 0.66))
	_spike(model, 0.16, 0.62, MASK, Vector3(0, 1.74, 0.42), Vector3(90, 0, 0))
	_ball(model, MASK_DIM, Vector3(-0.2, 1.95, -0.22), Vector3(0.16, 0.22, 0.2))
	_ball(model, MASK_DIM, Vector3(0.2, 1.95, -0.22), Vector3(0.16, 0.22, 0.2))
	_eye(model, Vector3(-0.16, 1.86, 0.34), Vector3(0.16, 0.2, 0.12))
	_eye(model, Vector3(0.16, 1.86, 0.34), Vector3(0.16, 0.2, 0.12))

# Four-legged beast with a mask where a face should be and spikes on its back.
func _build_beast() -> void:
	_ball(model, BODY, Vector3(0, 0.75, -0.1), Vector3(1.05, 0.95, 1.9))
	_ball(model, BODY_HI, Vector3(0, 0.6, -0.5), Vector3(0.9, 0.7, 1.2))
	for p in [Vector3(-0.42, 0.28, 0.55), Vector3(0.42, 0.28, 0.55), Vector3(-0.42, 0.28, -0.7), Vector3(0.42, 0.28, -0.7)]:
		_tube(model, 0.08, 0.1, 0.56, BODY_HI, p)
		for k in 3:
			_spike(model, 0.015, 0.12, CLAW, p + Vector3((k - 1) * 0.05, -0.3, 0.06), Vector3(180, 0, 0))
	for i in 5:   # spikes along the spine
		var z := -0.85 + i * 0.4
		_spike(model, 0.09, 0.36 - i * 0.03, MASK_DIM, Vector3(0, 1.1, z), Vector3(-12, 0, 0))
	_ball(model, MASK, Vector3(0, 0.86, 0.78), Vector3(0.92, 0.66, 0.6))
	_spike(model, 0.2, 0.5, MASK, Vector3(0, 0.7, 1.05), Vector3(104, 0, 0))
	_ball(model, MASK_DIM, Vector3(-0.2, 1.02, 0.62), Vector3(0.14, 0.16, 0.16))
	_ball(model, MASK_DIM, Vector3(0.2, 1.02, 0.62), Vector3(0.14, 0.16, 0.16))
	_eye(model, Vector3(-0.2, 0.95, 0.92), Vector3(0.15, 0.16, 0.1))
	_eye(model, Vector3(0.2, 0.95, 0.92), Vector3(0.15, 0.16, 0.1))
	_tube(model, 0.05, 0.07, 0.7, BODY, Vector3(0, 0.9, -1.15), Vector3(-55, 0, 0))
	_hole(model, Vector3(0, 0.78, -0.05), 0.17)

# Big slow brute: heavy fists on the floor and a horned round mask.
func _build_brute() -> void:
	_ball(model, BODY, Vector3(0, 1.05, 0), Vector3(1.35, 1.1, 1.0))
	_ball(model, BODY_HI, Vector3(0, 0.9, 0.32), Vector3(0.85, 0.7, 0.55))
	for s in [-1.0, 1.0]:
		_tube(model, 0.15, 0.17, 0.5, BODY_HI, Vector3(0.24 * s, 0.25, 0))
		_tube(model, 0.2, 0.24, 0.85, BODY, Vector3(0.62 * s, 0.95, 0.06), Vector3(0, 0, 10 * s))
		_ball(model, BODY_HI, Vector3(0.66 * s, 0.5, 0.12), Vector3(0.5, 0.46, 0.5))
		for k in 3:
			_spike(model, 0.02, 0.14, CLAW, Vector3(0.66 * s + (k - 1) * 0.07, 0.34, 0.24), Vector3(180, 0, 0))
	_hole(model, Vector3(0, 1.15, 0.5), 0.2)
	_ball(model, MASK, Vector3(0, 1.92, 0.05), Vector3(0.95, 0.9, 0.78))
	_spike(model, 0.13, 0.42, MASK, Vector3(-0.36, 2.35, 0.0), Vector3(0, 0, 24))
	_spike(model, 0.13, 0.42, MASK, Vector3(0.36, 2.35, 0.0), Vector3(0, 0, -24))
	_ball(model, MASK_DIM, Vector3(-0.24, 2.02, -0.3), Vector3(0.18, 0.24, 0.2))
	_ball(model, MASK_DIM, Vector3(0.24, 2.02, -0.3), Vector3(0.18, 0.24, 0.2))
	_eye(model, Vector3(-0.22, 1.95, 0.52), Vector3(0.2, 0.24, 0.14))
	_eye(model, Vector3(0.22, 1.95, 0.52), Vector3(0.2, 0.24, 0.14))
	_tube(model, 0.02, 0.09, 0.3, INK, Vector3(0, 1.66, 0.5), Vector3(90, 0, 0))

# Small floating hollow: no legs, ragged tail, huge oval eyes.
func _build_wisp() -> void:
	_ball(model, BODY, Vector3(0, 1.0, 0), Vector3(0.9, 1.0, 0.85))
	for i in 4:   # ragged cloth hanging under it
		var a := TAU * float(i) / 4.0
		_spike(model, 0.1, 0.55, BODY, Vector3(cos(a) * 0.16, 0.5, sin(a) * 0.16), Vector3(180, 0, 0) + Vector3(cos(a) * 10, 0, sin(a) * 10))
	_tube(model, 0.03, 0.1, 0.5, BODY_HI, Vector3(0, 0.35, -0.1), Vector3(180, 0, 0))
	for s in [-1.0, 1.0]:
		_tube(model, 0.04, 0.06, 0.4, BODY, Vector3(0.36 * s, 1.15, 0.02), Vector3(0, 0, 22 * s))
	_ball(model, MASK, Vector3(0, 1.35, 0.12), Vector3(0.92, 0.78, 0.5))
	_eye(model, Vector3(-0.2, 1.42, 0.35), Vector3(0.24, 0.3, 0.14))
	_eye(model, Vector3(0.2, 1.42, 0.35), Vector3(0.24, 0.3, 0.14))
	_hole(model, Vector3(0, 1.02, 0.26), 0.12)

# --- Rig ----------------------------------------------------------------------
# Every part is hung on a bone, so the walk is a real skeleton swinging limbs instead of a model
# sliding across the floor. The bone table is per kind, in model space, feet at y = 0.

const Rig := preload("res://rig.gd")
const AnimLib := preload("res://anim_lib.gd")

func _bone_defs() -> Array:
	var d: Array = []
	match kind:
		"beast":
			d = [
				{"name": "root", "head": Vector3(0, 0, 0), "tail": Vector3(0, 0.3, 0), "parent": ""},
				{"name": "body", "head": Vector3(0, 0.75, -0.1), "tail": Vector3(0, 1.0, -0.1), "parent": "root"},
				{"name": "head", "head": Vector3(0, 0.86, 0.55), "tail": Vector3(0, 0.9, 1.2), "parent": "body"},
				{"name": "leg.FL", "head": Vector3(-0.42, 0.5, 0.55), "tail": Vector3(-0.42, 0.05, 0.55), "parent": "body"},
				{"name": "leg.FR", "head": Vector3(0.42, 0.5, 0.55), "tail": Vector3(0.42, 0.05, 0.55), "parent": "body"},
				{"name": "leg.BL", "head": Vector3(-0.42, 0.5, -0.7), "tail": Vector3(-0.42, 0.05, -0.7), "parent": "body"},
				{"name": "leg.BR", "head": Vector3(0.42, 0.5, -0.7), "tail": Vector3(0.42, 0.05, -0.7), "parent": "body"},
			]
		"brute":
			d = [
				{"name": "root", "head": Vector3(0, 0, 0), "tail": Vector3(0, 0.4, 0), "parent": ""},
				{"name": "hips", "head": Vector3(0, 0.9, 0), "tail": Vector3(0, 1.5, 0), "parent": "root"},
				{"name": "chest", "head": Vector3(0, 1.5, 0), "tail": Vector3(0, 2.1, 0), "parent": "hips"},
				{"name": "head", "head": Vector3(0, 2.1, 0.05), "tail": Vector3(0, 2.8, 0.05), "parent": "chest"},
				{"name": "arm.L", "head": Vector3(-0.9, 2.0, 0), "tail": Vector3(-0.66, 0.5, 0.12), "parent": "chest"},
				{"name": "arm.R", "head": Vector3(0.9, 2.0, 0), "tail": Vector3(0.66, 0.5, 0.12), "parent": "chest"},
				{"name": "leg.L", "head": Vector3(-0.24, 0.55, 0), "tail": Vector3(-0.24, 0.02, 0), "parent": "hips"},
				{"name": "leg.R", "head": Vector3(0.24, 0.55, 0), "tail": Vector3(0.24, 0.02, 0), "parent": "hips"},
			]
		"wisp":
			d = [
				{"name": "root", "head": Vector3(0, 0.4, 0), "tail": Vector3(0, 0.8, 0), "parent": ""},
				{"name": "body", "head": Vector3(0, 0.8, 0), "tail": Vector3(0, 1.3, 0), "parent": "root"},
				{"name": "head", "head": Vector3(0, 1.3, 0.1), "tail": Vector3(0, 1.7, 0.1), "parent": "body"},
				{"name": "arm.L", "head": Vector3(-0.3, 1.2, 0.02), "tail": Vector3(-0.42, 1.35, 0.02), "parent": "body"},
				{"name": "arm.R", "head": Vector3(0.3, 1.2, 0.02), "tail": Vector3(0.42, 1.35, 0.02), "parent": "body"},
			]
		_:
			d = [
				{"name": "root", "head": Vector3(0, 0, 0), "tail": Vector3(0, 0.4, 0), "parent": ""},
				{"name": "hips", "head": Vector3(0, 0.6, 0), "tail": Vector3(0, 1.05, 0), "parent": "root"},
				{"name": "chest", "head": Vector3(0, 1.05, 0), "tail": Vector3(0, 1.5, 0), "parent": "hips"},
				{"name": "head", "head": Vector3(0, 1.5, 0.02), "tail": Vector3(0, 2.0, 0.02), "parent": "chest"},
				{"name": "arm.L", "head": Vector3(-0.36, 1.3, 0.02), "tail": Vector3(-0.36, 0.62, 0.06), "parent": "chest"},
				{"name": "arm.R", "head": Vector3(0.36, 1.3, 0.02), "tail": Vector3(0.36, 0.62, 0.06), "parent": "chest"},
				{"name": "leg.L", "head": Vector3(-0.15, 0.65, 0), "tail": Vector3(-0.15, 0.05, 0), "parent": "hips"},
				{"name": "leg.R", "head": Vector3(0.15, 0.65, 0), "tail": Vector3(0.15, 0.05, 0), "parent": "hips"},
			]
	return d

func _build_rig() -> void:
	var defs := _bone_defs()
	skel = Rig.make_skeleton(model, defs)
	Rig.attach_parts(model, skel, defs)
	anim = AnimLib.make_player(model, skel, _clips())
	_play("idle", 0.0)

func _clips() -> Dictionary:
	var Z := Vector3.ZERO
	if kind == "wisp":
		return {
			"idle": {"len": 3.0, "loop": true, "tracks": [
				{"bone": "body", "rot": [[0.0, Z], [1.5, Vector3(4, 0, 2)], [3.0, Z]]},
				{"bone": "head", "rot": [[0.0, Z], [0.8, Vector3(0, 6, 0)], [2.2, Vector3(0, -6, 0)], [3.0, Z]]},
				{"bone": "arm.L", "rot": [[0.0, Vector3(0, 0, 10)], [1.5, Vector3(0, 0, -6)], [3.0, Vector3(0, 0, 10)]]},
				{"bone": "arm.R", "rot": [[0.0, Vector3(0, 0, -6)], [1.5, Vector3(0, 0, 10)], [3.0, Vector3(0, 0, -6)]]},
			]},
			"walk": {"len": 1.1, "loop": true, "tracks": [
				{"bone": "body", "rot": [[0.0, Vector3(5, 0, 0)], [0.55, Vector3(-5, 0, 0)], [1.1, Vector3(5, 0, 0)]]},
				{"bone": "head", "rot": [[0.0, Vector3(-4, 0, 0)], [0.55, Vector3(4, 0, 0)], [1.1, Vector3(-4, 0, 0)]]},
				{"bone": "arm.L", "rot": [[0.0, Vector3(-18, 0, 8)], [1.1, Vector3(18, 0, 8)]]},
				{"bone": "arm.R", "rot": [[0.0, Vector3(18, 0, -8)], [1.1, Vector3(-18, 0, -8)]]},
			]},
		}
	if kind == "beast":
		return {
			"idle": {"len": 2.6, "loop": true, "tracks": [
				{"bone": "body", "rot": [[0.0, Z], [1.3, Vector3(2, 0, 0)], [2.6, Z]]},
				{"bone": "head", "rot": [[0.0, Z], [0.9, Vector3(-3, 5, 0)], [2.0, Vector3(2, -4, 0)], [2.6, Z]]},
			]},
			"walk": {"len": 0.9, "loop": true, "tracks": [
				{"bone": "body", "pos": [[0.0, Z], [0.225, Vector3(0, 0.03, 0)], [0.45, Z], [0.675, Vector3(0, 0.03, 0)], [0.9, Z]]},
				{"bone": "leg.FL", "rot": [[0.0, Vector3(-22, 0, 0)], [0.45, Vector3(22, 0, 0)], [0.9, Vector3(-22, 0, 0)]]},
				{"bone": "leg.BR", "rot": [[0.0, Vector3(-22, 0, 0)], [0.45, Vector3(22, 0, 0)], [0.9, Vector3(-22, 0, 0)]]},
				{"bone": "leg.FR", "rot": [[0.0, Vector3(22, 0, 0)], [0.45, Vector3(-22, 0, 0)], [0.9, Vector3(22, 0, 0)]]},
				{"bone": "leg.BL", "rot": [[0.0, Vector3(22, 0, 0)], [0.45, Vector3(-22, 0, 0)], [0.9, Vector3(22, 0, 0)]]},
				{"bone": "head", "rot": [[0.0, Vector3(2, 0, 3)], [0.45, Vector3(2, 0, -3)], [0.9, Vector3(2, 0, 3)]]},
			]},
		}
	return {
		"idle": {"len": 2.8, "loop": true, "tracks": [
			{"bone": "chest", "rot": [[0.0, Z], [1.4, Vector3(1, 0, 2.5)], [2.8, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.8, Vector3(-2, 5, 0)], [2.0, Vector3(1, -6, 2)], [2.8, Z]]},
			{"bone": "arm.L", "rot": [[0.0, Z], [1.4, Vector3(2, 0, 3)], [2.8, Z]]},
			{"bone": "arm.R", "rot": [[0.0, Z], [1.4, Vector3(-2, 0, -3)], [2.8, Z]]},
		]},
		"walk": {"len": 1.0, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Z], [0.25, Vector3(0, 0.035, 0)], [0.5, Z], [0.75, Vector3(0, 0.035, 0)], [1.0, Z]]},
			{"bone": "leg.L", "rot": [[0.0, Vector3(-24, 0, 0)], [0.5, Vector3(24, 0, 0)], [1.0, Vector3(-24, 0, 0)]]},
			{"bone": "leg.R", "rot": [[0.0, Vector3(24, 0, 0)], [0.5, Vector3(-24, 0, 0)], [1.0, Vector3(24, 0, 0)]]},
			{"bone": "arm.L", "rot": [[0.0, Vector3(16, 0, 0)], [0.5, Vector3(-16, 0, 0)], [1.0, Vector3(16, 0, 0)]]},
			{"bone": "arm.R", "rot": [[0.0, Vector3(-16, 0, 0)], [0.5, Vector3(16, 0, 0)], [1.0, Vector3(-16, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(0, 5, 0)], [0.5, Vector3(0, -5, 0)], [1.0, Vector3(0, 5, 0)]]},
		]},
	}
