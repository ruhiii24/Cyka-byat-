extends CharacterBody3D
# The floor guardian: one big Hollow per floor, meaner and larger each time.
# It stalks the player, winds up (glowing eyes, a growing ring on the ground) and slams, which
# shoves her back. Only the white sword hurts it. Its health bar and name sit on their own
# CanvasLayer so they vanish with it. main.gd spawns it after the key chest is opened.

signal died

const GRAVITY := 20.0
const BODY := Color("262034")
const BODY_HI := Color("3a3049")
const MASK := Color("f7f3e8")
const MASK_DIM := Color("ded5c3")
const INK := Color("090810")
const EYE := Color("ff5d5d")
const CLAW := Color("ece3cf")
const BAR_FILL := Color("e0566b")

const SLAM_RANGE := 4.4
const SLAM_RADIUS := 6.4
const BUMP_RANGE := 2.4

var tier := 0
var boss_name := "Mask-Breaker"
var hp := 12
var max_hp := 12
var speed := 3.1
var alive := true
var player: Node3D = null

var model: Node3D
var arm_l: Node3D
var arm_r: Node3D
var eye_mat_l: ShaderMaterial
var eye_mat_r: ShaderMaterial

var t := 0.0
var slow_t := 0.0
var attack_cd := 2.2
var windup := 0.0
var bump_cd := 0.0
var scale_mul := 1.15
var skel: Skeleton3D
var anim: AnimationPlayer
var _clip := ""
var slam_t := 0.0

var _layer: CanvasLayer
var _bar_bg: ColorRect
var _bar_fill: ColorRect
var _name_label: Label

func _ready() -> void:
	add_to_group("bosses")
	hp = 12 + tier * 6
	max_hp = hp
	speed = 3.1 + tier * 0.3
	scale_mul = 1.15 + tier * 0.12
	_build_body()
	_build_model()
	_build_rig()
	_build_bar()
	player = get_tree().get_first_node_in_group("player")

# --- Body ---------------------------------------------------------------------

func _build_body() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.68 * scale_mul
	cap.height = 2.6 * scale_mul
	cs.shape = cap
	cs.position.y = 1.3 * scale_mul
	add_child(cs)

func _physics_process(delta: float) -> void:
	if not alive:
		return
	t += delta
	slow_t = maxf(slow_t - delta, 0.0)
	attack_cd = maxf(attack_cd - delta, 0.0)
	bump_cd = maxf(bump_cd - delta, 0.0)

	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y -= GRAVITY * delta

	var to := Vector3.ZERO
	var dist := 999.0
	if player != null and is_instance_valid(player):
		to = player.global_position - global_position
		to.y = 0.0
		dist = to.length()

	if windup > 0.0:
		windup -= delta
		velocity.x = move_toward(velocity.x, 0.0, 30.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 30.0 * delta)
		if windup <= 0.0:
			_slam()
	else:
		# no wandering: the guardian walks straight at her
		var dir := to.normalized() if dist > 0.01 else Vector3.ZERO
		var spd := speed * (0.4 if slow_t > 0.0 else 1.0)
		if dist > 2.6:
			velocity.x = move_toward(velocity.x, dir.x * spd, 12.0 * delta)
			velocity.z = move_toward(velocity.z, dir.z * spd, 12.0 * delta)
		else:
			velocity.x = move_toward(velocity.x, 0.0, 20.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 20.0 * delta)
		if dist <= SLAM_RANGE and attack_cd <= 0.0:
			_start_windup()
		elif dist <= BUMP_RANGE:
			_shove(to, 11.0)

	move_and_slide()

	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 0.2:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(flat.x, flat.z), 6.0 * delta)
	elif dist < 60.0:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(to.x, to.z), 4.0 * delta)
	_animate(delta)
	_update_bar()

func _shove(dir: Vector3, force: float) -> void:
	if bump_cd > 0.0 or dir.length() < 0.01:
		return
	bump_cd = 0.7
	if player.has_method("bump"):
		player.call("bump", dir.normalized(), force)

# --- Slam attack --------------------------------------------------------------

func _start_windup() -> void:
	windup = 0.7
	attack_cd = 3.2
	PS1.set_energy(eye_mat_l, 3.4)
	PS1.set_energy(eye_mat_r, 3.4)
	_ring(1.2, SLAM_RADIUS, Color(0.95, 0.45, 0.45, 0.55), 0.7)

func _slam() -> void:
	slam_t = 0.4
	PS1.set_energy(eye_mat_l, 1.8)
	PS1.set_energy(eye_mat_r, 1.8)
	_ring(0.6, SLAM_RADIUS * 1.5, Color(0.85, 0.9, 1.0, 0.7), 0.45)
	_ring(0.4, SLAM_RADIUS, Color(0.95, 0.5, 0.5, 0.6), 0.35)
	if player == null or not is_instance_valid(player):
		return
	var d: Vector3 = player.global_position - global_position
	d.y = 0.0
	if d.length() <= SLAM_RADIUS * 2.5:
		GodFeel.shake_3d(0.75)
	if d.length() <= SLAM_RADIUS:
		bump_cd = 0.0
		_shove(d, 16.0)

func _ring(from_r: float, to_r: float, color: Color, dur: float) -> void:
	if get_parent() == null:
		return
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.06
	cm.radial_segments = 28
	ring.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = global_position + Vector3(0, 0.12, 0)
	ring.scale = Vector3(from_r, 1.0, from_r)
	get_parent().add_child(ring)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(to_r, 1.0, to_r), dur)
	tw.tween_property(mat, "albedo_color:a", 0.0, dur)
	tw.chain().tween_callback(ring.queue_free)

# --- Animation ----------------------------------------------------------------

func _animate(delta: float) -> void:
	# The guardian's weight is in its skeleton now: the robe sways, the arms lift for a wind-up
	# and drop on the slam, all on bones instead of a tweened model node.
	slam_t = maxf(slam_t - delta, 0.0)
	if windup > 0.0:
		_play("windup", 0.2)
	elif slam_t > 0.0:
		_play("slam", 0.08)
	else:
		_play("idle", 0.3)

func _play(clip: String, blend := 0.25) -> void:
	if anim == null or not anim.has_animation(clip):
		return
	if _clip == clip and anim.is_playing():
		return
	anim.play(clip, blend)
	_clip = clip

# --- Damage -------------------------------------------------------------------

func hurt(dmg: int) -> void:
	if not alive:
		return
	hp -= dmg
	GodFeel.hit_stop(0.07, 0.05)
	GodFeel.shake_3d(0.45)
	if hp <= 0:
		kill()
		return
	_update_bar()
	var tw := create_tween()
	tw.tween_property(model, "scale", Vector3(1.1, 0.9, 1.1) * scale_mul, 0.07)
	tw.tween_property(model, "scale", Vector3.ONE * scale_mul, 0.14)

func freeze(seconds: float) -> void:
	slow_t = maxf(slow_t, seconds)

func kill() -> void:
	if not alive:
		return
	alive = false
	hp = 0
	remove_from_group("bosses")
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	_update_bar()
	if _layer != null:
		_layer.visible = false
	died.emit()
	_ring(0.6, 7.0, Color(0.8, 0.9, 1.0, 0.65), 0.6)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(model, "scale", Vector3(1.4, 0.06, 1.4) * scale_mul, 0.55)
	tw.tween_property(model, "rotation:y", model.rotation.y + 3.2, 0.55)
	tw.chain().tween_callback(queue_free)

# --- Health bar ---------------------------------------------------------------

func _build_bar() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 6
	add_child(_layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root)

	_name_label = Label.new()
	_name_label.text = boss_name
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 22)
	_name_label.add_theme_color_override("font_color", Color("ffe8e8"))
	_name_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_name_label.add_theme_constant_override("shadow_offset_x", 2)
	_name_label.add_theme_constant_override("shadow_offset_y", 2)
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_name_label)

	_bar_bg = ColorRect.new()
	_bar_bg.color = Color(0.06, 0.04, 0.1, 0.75)
	_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bar_bg)

	_bar_fill = ColorRect.new()
	_bar_fill.color = BAR_FILL
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_bar_fill)

	_layout()
	get_viewport().size_changed.connect(_layout)

func _layout() -> void:
	if _bar_bg == null:
		return
	var vw := get_viewport().get_visible_rect().size.x
	var w := minf(560.0, vw - 80.0)
	var x0 := (vw - w) * 0.5
	var y := 142.0
	_name_label.position = Vector2(x0, y - 32.0)
	_name_label.size = Vector2(w, 28.0)
	_bar_bg.position = Vector2(x0, y)
	_bar_bg.size = Vector2(w, 22.0)
	_update_bar()

func _update_bar() -> void:
	if _bar_fill == null or _bar_bg == null:
		return
	var ratio := clampf(float(hp) / float(maxi(max_hp, 1)), 0.0, 1.0)
	_bar_fill.position = _bar_bg.position + Vector2(3, 3)
	_bar_fill.size = Vector2(maxf((_bar_bg.size.x - 6.0) * ratio, 0.0), _bar_bg.size.y - 6.0)

# --- Model --------------------------------------------------------------------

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
	model.scale = Vector3.ONE * scale_mul
	add_child(model)

	# long ragged robe that hides the legs
	_tube(model, 0.78, 1.28, 1.5, BODY_HI, Vector3(0, 0.75, 0))
	_tube(model, 1.28, 1.1, 0.18, BODY, Vector3(0, 0.06, 0))
	for i in 7:   # torn hem
		var a := TAU * float(i) / 7.0
		_spike(model, 0.14, 0.4, BODY, Vector3(cos(a) * 1.05, 0.12, sin(a) * 1.05), Vector3(180, 0, 0))

	_ball(model, BODY, Vector3(0, 1.92, 0), Vector3(1.15, 1.0, 0.9))
	_ball(model, BODY_HI, Vector3(0, 1.98, 0.18), Vector3(0.92, 0.76, 0.5))
	_hole(model, Vector3(0, 2.06, 0.72), 0.26)

	for s in [-1.0, 1.0]:
		_ball(model, BODY_HI, Vector3(0.95 * s, 2.2, 0), Vector3(0.58, 0.52, 0.52))
		var arm := Node3D.new()
		arm.position = Vector3(0.98 * s, 2.16, 0)
		model.add_child(arm)
		_tube(arm, 0.2, 0.26, 1.2, BODY, Vector3(0, -0.56, 0), Vector3(0, 0, 6 * s))
		_ball(arm, BODY_HI, Vector3(0.05 * s, -1.2, 0.06), Vector3(0.54, 0.5, 0.54))
		for k in 3:
			_spike(arm, 0.045, 0.3, CLAW, Vector3(0.05 * s + (k - 1) * 0.15, -1.44, 0.1), Vector3(180, 0, 0))
		if s < 0.0:
			arm_l = arm
		else:
			arm_r = arm

	_tube(model, 0.24, 0.28, 0.24, BODY_HI, Vector3(0, 2.62, 0))

	# the mask: a long white face with two horns
	_ball(model, MASK, Vector3(0, 2.98, 0.06), Vector3(0.86, 0.96, 0.78))
	_spike(model, 0.2, 0.62, MASK, Vector3(0, 2.94, 0.52), Vector3(96, 0, 0))
	for s in [-1.0, 1.0]:
		_spike(model, 0.16, 0.8, MASK, Vector3(0.48 * s, 3.52, -0.06), Vector3(0, 0, -20 * s))
		_ball(model, MASK_DIM, Vector3(0.42 * s, 3.32, -0.18), Vector3(0.16, 0.18, 0.18))
		_ball(model, INK, Vector3(0.27 * s, 3.06, 0.56), Vector3(0.19, 0.22, 0.12))
		var g := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radial_segments = 6
		sm.rings = 3
		g.mesh = sm
		var mat := _glow(EYE)
		g.material_override = mat
		g.position = Vector3(0.27 * s, 3.06, 0.6)
		g.scale = Vector3(0.08, 0.09, 0.06)
		model.add_child(g)
		if s < 0.0:
			eye_mat_l = mat
		else:
			eye_mat_r = mat

	# tier extras: spikes on the back, then a crown of horns for the last guardian
	for i in 3 + tier:
		var z := 0.4 - i * 0.34
		_spike(model, 0.1, 0.44 - i * 0.04, MASK_DIM, Vector3(0, 2.3, z - 0.2), Vector3(-26, 0, 0))
	if tier >= 2:
		for i in 5:
			var a := -0.9 + i * 0.45
			_spike(model, 0.09, 0.5, MASK, Vector3(sin(a) * 0.72, 3.6, cos(a) * 0.6 - 0.05), Vector3(-16, 0, 0))

func _hole(parent: Node3D, pos: Vector3, r: float) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = 0.06
	cm.radial_segments = 9
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = _mat(INK)
	mi.position = pos
	mi.rotation_degrees = Vector3(90, 0, 0)
	parent.add_child(mi)

# --- Rig ----------------------------------------------------------------------

const Rig := preload("res://rig.gd")
const AnimLib := preload("res://anim_lib.gd")

func _build_rig() -> void:
	var defs: Array = [
		{"name": "root", "head": Vector3(0, 0, 0), "tail": Vector3(0, 0.5, 0), "parent": ""},
		{"name": "hips", "head": Vector3(0, 0.8, 0), "tail": Vector3(0, 1.6, 0), "parent": "root"},
		{"name": "chest", "head": Vector3(0, 1.6, 0), "tail": Vector3(0, 2.5, 0), "parent": "hips"},
		{"name": "head", "head": Vector3(0, 2.5, 0.04), "tail": Vector3(0, 3.6, 0.04), "parent": "chest"},
		{"name": "arm.L", "head": Vector3(-0.98, 2.16, 0), "tail": Vector3(-1.0, 0.9, 0.1), "parent": "chest"},
		{"name": "arm.R", "head": Vector3(0.98, 2.16, 0), "tail": Vector3(1.0, 0.9, 0.1), "parent": "chest"},
	]
	skel = Rig.make_skeleton(model, defs)
	Rig.attach_parts(model, skel, defs)
	anim = AnimLib.make_player(model, skel, _clips())
	_play("idle", 0.0)

func _clips() -> Dictionary:
	var Z := Vector3.ZERO
	return {
		"idle": {"len": 3.0, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Z], [1.5, Vector3(0, 0.03, 0)], [3.0, Z]]},
			{"bone": "chest", "rot": [[0.0, Z], [1.5, Vector3(1, 0, 2.5)], [3.0, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [1.0, Vector3(-2, 5, 0)], [2.2, Vector3(1, -5, 2)], [3.0, Z]]},
			{"bone": "arm.L", "rot": [[0.0, Z], [1.5, Vector3(3, 0, 4)], [3.0, Z]]},
			{"bone": "arm.R", "rot": [[0.0, Z], [1.5, Vector3(3, 0, -4)], [3.0, Z]]},
		]},
		"windup": {"len": 0.7, "loop": false, "tracks": [
			{"bone": "arm.L", "rot": [[0.0, Z], [0.7, Vector3(-150, 0, 18)]]},
			{"bone": "arm.R", "rot": [[0.0, Z], [0.7, Vector3(-150, 0, -18)]]},
			{"bone": "chest", "rot": [[0.0, Z], [0.7, Vector3(-8, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Z], [0.7, Vector3(-10, 0, 0)]]},
			{"bone": "hips", "pos": [[0.0, Z], [0.7, Vector3(0, -0.08, 0)]]},
		]},
		"slam": {"len": 0.4, "loop": false, "tracks": [
			{"bone": "arm.L", "rot": [[0.0, Vector3(-150, 0, 18)], [0.18, Vector3(30, 0, 8)]]},
			{"bone": "arm.R", "rot": [[0.0, Vector3(-150, 0, -18)], [0.18, Vector3(30, 0, -8)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(-8, 0, 0)], [0.18, Vector3(16, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(-10, 0, 0)], [0.18, Vector3(8, 0, 0)]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.08, 0)], [0.18, Vector3(0, -0.2, 0)], [0.4, Vector3(0, 0, 0)]]},
		]},
	}
