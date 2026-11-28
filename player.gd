extends CharacterBody3D
# Chibi third-person character with walking, jump + far double-jump, landing roll, particles,
# and raycast-based ledge climbing.
# PC: WASD/arrows move, Space jump (again in the air = double jump), mouse look, Esc frees mouse.
# Mobile: the on-screen joystick and jump button from touch_controls.gd.

const SPEED := 5.0
const JUMP_VELOCITY := 6.5
const DOUBLE_JUMP_VELOCITY := 7.0
const DOUBLE_JUMP_PUSH := 10.0     # horizontal speed of the second jump: this is what makes it go far
const GRAVITY := 18.0
const GROUND_ACCEL := 60.0
const AIR_ACCEL := 14.0
const FAR_AIR_ACCEL := 2.5         # after a double jump you keep your momentum
const COYOTE_TIME := 0.12
const JUMP_BUFFER := 0.12
const ROLL_MIN_FALL_SPEED := 6.0   # land harder than this and you roll (every normal jump qualifies)
const ROLL_TIME := 0.38
const TURN_SPEED := 12.0
const REACH := 0.8
const CHEST_Y := 1.0
const HEAD_Y := 1.8
const MAX_LEDGE_Y := 2.3
const FALL_Y := -8.0

const SKIN := Color("f7f2ea")
const HAIR := Color("2a2a2f")
const SHIRT := Color("e9cba3")
const SHORTS := Color("1d1d21")
const DUST := Color("f4ecda")

var touch: Node = null             # set by main.gd
var cam_yaw := 0.0
var cam_pitch := -0.3
var climbing := false
var rolling := false
var far_jump := false
var jumps_used := 0
var coyote_t := 0.0
var buffer_t := 0.0
var touch_jump := false
var knockback := Vector3.ZERO   # set by hollows when they shove her
var knock_t := 0.0

# The two Rukia GLB outfits (school uniform at the start, reaper after the cat hands over the sword).
const OUT_SCALE := 1.6
const OUT_FEET := 0.04
var outfit_holder: Node3D
var outfits := {}
var outfit := "school"
var sword: Node3D = null
var outfit_t := 0.0

var model: Node3D       # faces the move direction (yaw)
var roll_pivot: Node3D  # rotates for the landing roll, centred on the body
var rig: Node3D         # the scaled visual parts
var head: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var shadow: MeshInstance3D
var pivot: Node3D
var roll_tween: Tween
var walk_t := 0.0
var idle_t := 0.0

var fx_run: CPUParticles3D
var fx_jump: CPUParticles3D
var fx_djump: CPUParticles3D
var fx_land: CPUParticles3D
var fx_grab: CPUParticles3D
var fx_climb: CPUParticles3D

func _ready() -> void:
	add_to_group("player")
	_setup_input()

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.6
	cs.shape = cap
	cs.position.y = 0.8
	add_child(cs)

	_build_model()
	_build_outfits()
	_build_shadow()
	_build_fx()

	pivot = Node3D.new()
	pivot.position.y = 1.4
	add_child(pivot)
	var cam := Camera3D.new()
	cam.position.z = 5.0
	cam.fov = 60.0
	var attr := CameraAttributesPractical.new()
	attr.dof_blur_far_enabled = true
	attr.dof_blur_far_distance = 35.0
	attr.dof_blur_far_transition = 60.0
	attr.dof_blur_amount = 0.06
	cam.attributes = attr
	pivot.add_child(cam)

	if touch != null:
		touch.jump_pressed.connect(func(): touch_jump = true)
		touch.look_moved.connect(_on_touch_look)
	if touch == null or not touch.enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func bump(dir: Vector3, force := 8.0) -> void:
	knockback = dir * force
	knock_t = 0.32
	velocity.y = maxf(velocity.y, 4.2)
	jumps_used = mini(jumps_used, 1)

func _on_touch_look(d: Vector2) -> void:
	cam_yaw -= d.x * 0.005
	cam_pitch = clampf(cam_pitch - d.y * 0.005, -1.2, 0.4)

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

func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

func _ball() -> SphereMesh:
	return SphereMesh.new()

func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c

func _cone(r: float, h: float, sides := 5) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.0
	c.bottom_radius = r
	c.height = h
	c.radial_segments = sides
	c.rings = 1
	return c

func _build_model() -> void:
	model = Node3D.new()
	add_child(model)
	roll_pivot = Node3D.new()
	roll_pivot.position.y = 0.8
	model.add_child(roll_pivot)
	rig = Node3D.new()
	rig.scale = Vector3.ONE * 0.8
	rig.position.y = -0.8
	roll_pivot.add_child(rig)

	_part(rig, _box(0.55, 0.5, 0.38), SHIRT, Vector3(0, 0.92, 0))
	_part(rig, _box(0.58, 0.28, 0.4), SHORTS, Vector3(0, 0.62, 0))

	head = Node3D.new()
	head.position = Vector3(0, 1.55, 0)
	rig.add_child(head)
	_part(head, _ball(), SKIN, Vector3.ZERO, Vector3(1.15, 0.95, 0.95))
	for s in [-1.0, 1.0]:
		_part(head, _ball(), HAIR, Vector3(0.21 * s, -0.02, -0.43), Vector3(0.15, 0.24, 0.06))
		_part(head, _ball(), Color.WHITE, Vector3(0.21 * s + 0.02, 0.04, -0.465), Vector3(0.05, 0.07, 0.03))

	_part(head, _ball(), HAIR, Vector3(0, 0.2, 0.06), Vector3(1.18, 0.72, 1.1))
	var spikes := 11
	for i in spikes:
		var a := TAU * i / spikes
		var front := sin(a) < -0.55
		var dir: Vector3
		var base: Vector3
		if front:
			dir = Vector3(cos(a) * 0.15, -1.0, 0.0).normalized()
			base = Vector3(cos(a) * 0.5, 0.3, -0.4)
		else:
			dir = Vector3(cos(a) * 0.85, -0.45, sin(a) * 0.85).normalized()
			base = Vector3(cos(a) * 0.5, 0.22, sin(a) * 0.5)
		var spike := MeshInstance3D.new()
		spike.mesh = _cone(0.17, 0.62 if not front else 0.4, 4)
		spike.material_override = _mat(HAIR)
		spike.basis = Basis(Quaternion(Vector3.UP, dir))
		spike.position = base + dir * 0.2
		head.add_child(spike)
	var ahoge := _part(head, _cone(0.05, 0.35, 4), HAIR, Vector3(0.05, 0.68, 0))
	ahoge.rotation.z = -0.4

	arm_l = _limb(Vector3(-0.36, 1.1, 0), SKIN, 0.09, 0.42, false)
	arm_r = _limb(Vector3(0.36, 1.1, 0), SKIN, 0.09, 0.42, false)
	leg_l = _limb(Vector3(-0.14, 0.47, 0), SKIN, 0.1, 0.38, true)
	leg_r = _limb(Vector3(0.14, 0.47, 0), SKIN, 0.1, 0.38, true)

# --- Outfits and sword --------------------------------------------------------

func _build_outfits() -> void:
	outfit_holder = Node3D.new()
	outfit_holder.rotation.y = PI   # the GLBs face +Z, this controller's forward is -Z
	outfit_holder.position.y = OUT_FEET + 0.5 * OUT_SCALE - 0.8
	roll_pivot.add_child(outfit_holder)
	rig.visible = false   # the primitive chibi is only a fallback now
	for entry in [["school", "res://rukia_school_uniform_fixed_v21.glb"], ["reaper", "res://rukia_reaper_kimono_fixed_v5.glb"]]:
		var body: Node3D = (load(entry[1]) as PackedScene).instantiate()
		body.scale = Vector3.ONE * OUT_SCALE
		body.visible = entry[0] == outfit
		outfit_holder.add_child(body)
		outfits[entry[0]] = body

func set_outfit(name: String) -> void:
	if not outfits.has(name):
		return
	outfit = name
	for k in outfits:
		(outfits[k] as Node3D).visible = (k == name)

func give_sword() -> void:
	if sword != null:
		return
	var s: Node3D = preload("res://sword.gd").new()
	s.position = Vector3(0.34, 0.06, 0.1)
	s.rotation_degrees = Vector3(-18, 0, -22)
	s.set("player", self)
	s.set("enabled", true)
	roll_pivot.add_child(s)
	sword = s

func _animate_outfit(delta: float, moving: bool, on_floor: bool) -> void:
	if outfit_holder == null:
		return
	outfit_t += delta * (9.0 if moving else 2.0)
	var lean := -0.14 if moving else 0.0
	if not on_floor:
		lean = -0.22
	outfit_holder.rotation.x = lerpf(outfit_holder.rotation.x, lean, clampf(8.0 * delta, 0.0, 1.0))
	outfit_holder.rotation.z = sin(outfit_t) * (0.045 if moving else 0.012)
	var bob := absf(sin(outfit_t)) * (0.055 if moving else 0.015)
	outfit_holder.position.y = OUT_FEET + 0.5 * OUT_SCALE - 0.8 + bob

func _limb(at: Vector3, color: Color, r: float, h: float, shoe: bool) -> Node3D:
	var p := Node3D.new()
	p.position = at
	rig.add_child(p)
	_part(p, _capsule(r, h), color, Vector3(0, -h * 0.45, 0))
	if shoe:
		_part(p, _box(0.22, 0.13, 0.32), HAIR, Vector3(0, -0.42, -0.04))
	return p

func _build_shadow() -> void:
	shadow = MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 0.45
	m.bottom_radius = 0.45
	m.height = 0.01
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0, 0, 0, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.mesh = m
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.top_level = true
	add_child(shadow)

func _update_shadow() -> void:
	var hit := _ray(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 60.0)
	shadow.visible = not hit.is_empty()
	if not hit.is_empty():
		shadow.global_position = hit.position + Vector3(0, 0.03, 0)

# --- Particles ------------------------------------------------------------------

func _make_fx(color: Color, amount: int, life: float, v_min: float, v_max: float, size: float, grav_y: float, spread: float, one_shot: bool, flat := 0.0, radius := 0.15) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false          # particles stay where they were spawned
	p.direction = Vector3.UP
	p.spread = spread
	p.flatness = flat
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0, grav_y, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material = mat
	p.mesh = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _build_fx() -> void:
	fx_run = _make_fx(Color(DUST, 0.75), 14, 0.45, 0.3, 1.0, 0.24, 0.8, 30.0, false, 0.0, 0.18)
	fx_run.position = Vector3(0, 0.06, 0)
	fx_jump = _make_fx(Color(DUST, 0.85), 10, 0.4, 1.5, 2.6, 0.26, 0.0, 90.0, true, 1.0, 0.2)
	fx_djump = _make_fx(Color("ffd35a"), 16, 0.55, 2.0, 4.0, 0.2, 0.0, 180.0, true, 0.0, 0.25)
	fx_land = _make_fx(Color(DUST, 0.9), 18, 0.5, 2.0, 3.6, 0.32, 0.0, 90.0, true, 1.0, 0.25)
	fx_grab = _make_fx(Color("c9a37a"), 12, 0.5, 1.0, 2.5, 0.2, -6.0, 80.0, true, 0.0, 0.2)
	fx_climb = _make_fx(Color("b98a5c"), 10, 0.55, 0.4, 1.4, 0.16, -8.0, 80.0, false, 0.0, 0.12)

func _burst(p: CPUParticles3D, at: Vector3) -> void:
	p.global_position = at
	p.restart()
	p.emitting = true

# --- Animation ----------------------------------------------------------------

func _animate(delta: float, moving: bool, on_floor: bool) -> void:
	var k := clampf(delta * 14.0, 0.0, 1.0)
	var arm_target := [0.0, 0.0]
	var leg_target := [0.0, 0.0]
	var bob := 0.0
	if climbing:
		arm_target = [2.6, 2.6]
	elif rolling:
		arm_target = [1.3, 1.3]    # tucked in
		leg_target = [1.2, 1.2]
	elif not on_floor:
		arm_target = [0.9, 0.9]
		leg_target = [0.4, -0.3]
	elif moving:
		walk_t += delta * 11.0
		var sw := sin(walk_t) * 0.85
		leg_target = [sw, -sw]
		arm_target = [-sw * 0.8, sw * 0.8]
		bob = absf(sin(walk_t)) * 0.06
	else:
		idle_t += delta * 2.0
		bob = sin(idle_t) * 0.015
	arm_l.rotation.x = lerpf(arm_l.rotation.x, arm_target[0], k)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, arm_target[1], k)
	leg_l.rotation.x = lerpf(leg_l.rotation.x, leg_target[0], k)
	leg_r.rotation.x = lerpf(leg_r.rotation.x, leg_target[1], k)
	rig.position.y = lerpf(rig.position.y, -0.8 + bob, k)

func _roll() -> void:
	if rolling:
		return
	rolling = true
	roll_pivot.rotation.x = 0.0
	roll_pivot.scale = Vector3.ONE * 0.85
	roll_tween = create_tween()
	roll_tween.tween_property(roll_pivot, "rotation:x", -TAU, ROLL_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	roll_tween.tween_callback(_end_roll)

func _end_roll() -> void:
	roll_pivot.rotation.x = 0.0
	roll_pivot.scale = Vector3.ONE
	rolling = false

# --- Control ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw -= event.relative.x * 0.003
		cam_pitch = clampf(cam_pitch - event.relative.y * 0.003, -1.2, 0.4)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and (touch == null or not touch.enabled):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _get_move_input() -> Vector2:
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if kb.length() > 0.05:
		return kb
	if touch != null and touch.move_vec.length() > 0.05:
		return touch.move_vec
	return Vector2.ZERO

func _physics_process(delta: float) -> void:
	pivot.rotation = Vector3(cam_pitch, cam_yaw, 0)
	if global_position.y < FALL_Y:
		global_position = Vector3(0, 1, 4)
		velocity = Vector3.ZERO
		climbing = false
		_end_roll()
	_update_shadow()

	if climbing:
		var fwd_c := -model.global_transform.basis.z
		fx_climb.global_position = global_position + fwd_c * 0.4 + Vector3(0, 1.4, 0)
		fx_climb.emitting = true
		fx_run.emitting = false
		_animate(delta, false, false)
		return
	fx_climb.emitting = false

	var want_jump := Input.is_action_just_pressed("jump") or touch_jump
	touch_jump = false
	if want_jump:
		buffer_t = JUMP_BUFFER
	else:
		buffer_t = maxf(buffer_t - delta, 0.0)

	var input := _get_move_input()
	var dir := Basis(Vector3.UP, cam_yaw) * Vector3(input.x, 0, input.y)
	if dir.length() > 1.0:
		dir = dir.normalized()
	var moving := dir.length() > 0.1
	var fwd := -model.global_transform.basis.z

	var on_floor := is_on_floor()
	if on_floor and velocity.y <= 0.1:
		coyote_t = COYOTE_TIME
		jumps_used = 0
		far_jump = false
	else:
		coyote_t = maxf(coyote_t - delta, 0.0)

	# --- Jumping ---
	if buffer_t > 0.0:
		if coyote_t > 0.0 and jumps_used == 0:
			velocity.y = JUMP_VELOCITY
			jumps_used = 1
			coyote_t = 0.0
			buffer_t = 0.0
			_burst(fx_jump, global_position + Vector3(0, 0.1, 0))
		elif jumps_used == 0:
			# walked off an edge and the grace time ran out: still counts as the first jump
			velocity.y = JUMP_VELOCITY
			jumps_used = 1
			buffer_t = 0.0
			_burst(fx_djump, global_position + Vector3(0, 0.9, 0))
		elif jumps_used == 1:
			# Double jump: higher, and a big forward push so you travel far.
			var push := dir.normalized() if moving else fwd
			velocity.y = DOUBLE_JUMP_VELOCITY
			velocity.x = push.x * DOUBLE_JUMP_PUSH
			velocity.z = push.z * DOUBLE_JUMP_PUSH
			model.rotation.y = atan2(-push.x, -push.z)
			jumps_used = 2
			far_jump = true
			buffer_t = 0.0
			_burst(fx_djump, global_position + Vector3(0, 0.9, 0))

	# --- Movement ---
	if moving:
		var target := atan2(-dir.x, -dir.z)
		model.rotation.y = lerp_angle(model.rotation.y, target, clampf(TURN_SPEED * delta, 0, 1))
	var accel := GROUND_ACCEL if on_floor else (FAR_AIR_ACCEL if far_jump else AIR_ACCEL)
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(dir.x, dir.z) * SPEED, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y
	if knock_t > 0.0:   # a Hollow shoved her: override the walk for a moment, then let go
		knock_t -= delta
		velocity.x = knockback.x
		velocity.z = knockback.z
		knockback = knockback.move_toward(Vector3.ZERO, 26.0 * delta)
	if not on_floor:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -30.0)
		if moving and _try_ledge():
			_animate(delta, false, false)
			return

	var pre_vy := velocity.y
	var was_on_floor := on_floor
	move_and_slide()
	var now_on_floor := is_on_floor()

	if now_on_floor and not was_on_floor:
		_burst(fx_land, global_position + Vector3(0, 0.1, 0))
		if pre_vy < -ROLL_MIN_FALL_SPEED:
			_roll()

	fx_run.emitting = now_on_floor and Vector2(velocity.x, velocity.z).length() > 2.0
	_animate(delta, moving, now_on_floor)
	_animate_outfit(delta, moving, now_on_floor)

# --- Ledge climbing -------------------------------------------------------
# Probes the real geometry with rays instead of snapping to an object's bounding box,
# so rotated walls work.

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

func _try_ledge() -> bool:
	var fwd := -model.global_transform.basis.z
	var o := global_position
	var chest := _ray(o + Vector3(0, CHEST_Y, 0), o + Vector3(0, CHEST_Y, 0) + fwd * REACH)
	if chest.is_empty():
		return false
	var n: Vector3 = chest.normal
	if absf(n.y) > 0.3:
		return false
	if not _ray(o + Vector3(0, HEAD_Y, 0), o + Vector3(0, HEAD_Y, 0) + fwd * REACH).is_empty():
		return false
	var p: Vector3 = chest.position - n * 0.3
	var top := _ray(Vector3(p.x, o.y + MAX_LEDGE_Y, p.z), Vector3(p.x, o.y + 0.6, p.z))
	if top.is_empty() or top.normal.y < 0.7:
		return false
	_climb(top.position, n)
	return true

func _climb(top_pos: Vector3, wall_normal: Vector3) -> void:
	climbing = true
	velocity = Vector3.ZERO
	far_jump = false
	if roll_tween:
		roll_tween.kill()
	_end_roll()
	_burst(fx_grab, global_position + Vector3(0, 1.4, 0) - wall_normal * 0.3)
	var up := Vector3(global_position.x, top_pos.y, global_position.z)
	var onto := top_pos - wall_normal * 0.5
	var t := create_tween()
	t.tween_property(self, "global_position", up, 0.25).set_trans(Tween.TRANS_SINE)
	t.tween_property(self, "global_position", onto, 0.2).set_trans(Tween.TRANS_SINE)
	t.tween_callback(_finish_climb)

func _finish_climb() -> void:
	climbing = false
	jumps_used = 0
	_burst(fx_land, global_position + Vector3(0, 0.1, 0))

# --- Input map (defined in code so project.godot stays tiny) ---------------

func _setup_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
