extends Node3D
# A key chest: banded wood, a brass padlock, and a warm gold beam so it is easy to spot from
# across the island. main.gd spawns one per floor and guards it with Hollows.
# While locked it shakes when she gets close. unlock() makes the beam flare, and walking into
# it pops the lid and lifts the key out; `opened` fires once, and main.gd wakes the guardian.

signal opened

const WOOD := Color("8c5a35")
const WOOD_DARK := Color("6b4326")
const BRASS := Color("e8c25a")
const BRASS_DARK := Color("b28c3a")
const STEEL := Color("bfb9ab")
const KEY := Color("ffe7a0")

const REACH := 2.9
const KEY_Y := 1.45

var locked := true
var is_open := false
var player: Node3D = null

var lid: Node3D
var key_node: Node3D
var lock_node: Node3D
var glow: OmniLight3D
var beam: MeshInstance3D
var label: Label3D
var t := 0.0

func _ready() -> void:
	_build()
	if player == null:
		player = get_tree().get_first_node_in_group("player")

# --- Look ---------------------------------------------------------------------

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	return m

func _part(parent: Node3D, size: Vector3, color: Color, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi

func _build() -> void:
	_part(self, Vector3(0.95, 0.55, 0.62), WOOD, Vector3(0, 0.28, 0))
	_part(self, Vector3(1.02, 0.1, 0.68), WOOD_DARK, Vector3(0, 0.06, 0))   # base rim
	for s in [-1.0, 1.0]:   # brass bands down the front and back
		_part(self, Vector3(0.09, 0.56, 0.66), BRASS, Vector3(0.32 * s, 0.28, 0))
		_part(self, Vector3(0.05, 0.12, 0.15), BRASS_DARK, Vector3(0.32 * s, 0.28, 0.34))

	# Lid swings on a hinge at the back edge (negative Z).
	lid = Node3D.new()
	lid.position = Vector3(0, 0.55, -0.31)
	add_child(lid)
	_part(lid, Vector3(1.0, 0.2, 0.66), WOOD, Vector3(0, 0.1, 0.31))
	_part(lid, Vector3(1.06, 0.07, 0.72), WOOD_DARK, Vector3(0, 0.2, 0.31))
	for s in [-1.0, 1.0]:
		_part(lid, Vector3(0.09, 0.22, 0.7), BRASS, Vector3(0.32 * s, 0.1, 0.31))

	lock_node = Node3D.new()
	lock_node.position = Vector3(0, 0.52, 0.36)
	add_child(lock_node)
	_part(lock_node, Vector3(0.2, 0.24, 0.07), BRASS, Vector3.ZERO)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.06
	ring.bottom_radius = 0.06
	ring.height = 0.03
	ring.radial_segments = 10
	var shackle := MeshInstance3D.new()
	shackle.mesh = ring
	shackle.material_override = _mat(STEEL)
	shackle.rotation_degrees = Vector3(90, 0, 0)
	shackle.position = Vector3(0, 0.14, 0)
	lock_node.add_child(shackle)
	_part(lock_node, Vector3(0.05, 0.09, 0.09), BRASS_DARK, Vector3(0, -0.03, -0.04))   # keyhole

	# The key sits inside, hidden until the lid opens.
	key_node = Node3D.new()
	key_node.position = Vector3(0, 0.45, 0)
	key_node.visible = false
	add_child(key_node)
	var bow := TorusMesh.new()
	bow.inner_radius = 0.055
	bow.outer_radius = 0.11
	bow.rings = 12
	bow.ring_segments = 6
	var bow_mi := MeshInstance3D.new()
	bow_mi.mesh = bow
	bow_mi.material_override = _glow_mat(KEY)
	bow_mi.rotation_degrees = Vector3(90, 0, 0)
	bow_mi.position = Vector3(0, 0.16, 0)
	key_node.add_child(bow_mi)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.028
	shaft.bottom_radius = 0.028
	shaft.height = 0.3
	shaft.radial_segments = 6
	var shaft_mi := MeshInstance3D.new()
	shaft_mi.mesh = shaft
	shaft_mi.material_override = _glow_mat(KEY)
	shaft_mi.position = Vector3(0, -0.05, 0)
	key_node.add_child(shaft_mi)
	for i in 2:
		_part(key_node, Vector3(0.08, 0.035, 0.035), KEY, Vector3(0.04, -0.16 + i * 0.06, 0))

	glow = OmniLight3D.new()
	glow.light_color = KEY
	glow.light_energy = 0.0
	glow.omni_range = 7.0
	glow.position = Vector3(0, 0.9, 0)
	add_child(glow)

	var beam_mat := StandardMaterial3D.new()
	beam_mat.albedo_color = Color(1.0, 0.93, 0.72, 0.2)
	beam_mat.emission_enabled = true
	beam_mat.emission = KEY
	beam_mat.emission_energy_multiplier = 1.1
	beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.3
	beam_mesh.bottom_radius = 0.42
	beam_mesh.height = 9.0
	beam_mesh.radial_segments = 8
	beam_mesh.rings = 1
	beam = MeshInstance3D.new()
	beam.mesh = beam_mesh
	beam.material_override = beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = Vector3(0, 4.5, 0)
	add_child(beam)

	label = Label3D.new()
	label.text = "LOCKED"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 48
	label.pixel_size = 0.0055
	label.outline_size = 10
	label.modulate = Color("ffe7a0")
	label.position = Vector3(0, 1.6, 0)
	add_child(label)

func _glow_mat(c: Color) -> StandardMaterial3D:
	var m := _mat(c)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 1.4
	return m

# --- Opening ------------------------------------------------------------------

func unlock() -> void:
	if is_open or not locked:
		return
	locked = false
	label.text = "OPEN ME"
	glow.light_energy = 1.6
	create_tween().tween_property(beam, "scale", Vector3(1.35, 1.0, 1.35), 0.35)
	# a little hop so she notices from the far side of the island
	var tw := create_tween()
	tw.tween_property(self, "position:y", 0.35, 0.14).set_trans(Tween.TRANS_SINE)
	tw.tween_property(self, "position:y", 0.0, 0.2).set_trans(Tween.TRANS_BOUNCE)

func _physics_process(delta: float) -> void:
	t += delta
	if is_open:
		_animate_key(delta)
		return
	if player == null or not is_instance_valid(player):
		return
	var d: Vector3 = player.global_position - global_position
	d.y = 0.0
	if d.length() > REACH:
		return
	if locked:
		# nudge the whole chest so it reads as "stuck", not "broken"
		position.x = sin(t * 22.0) * 0.03
		label.text = "LOCKED"
	else:
		_open()

func _open() -> void:
	is_open = true
	position.x = 0.0
	label.text = ""
	key_node.visible = true
	key_node.position = Vector3(0, 0.6, 0)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lid, "rotation:x", -1.95, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lock_node, "position:y", 0.1, 0.3)
	tw.tween_property(lock_node, "scale", Vector3(0.02, 0.02, 0.02), 0.3)
	tw.tween_property(glow, "light_energy", 2.6, 0.35)
	tw.tween_property(key_node, "position:y", KEY_Y, 0.5).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(beam, "scale", Vector3(0.6, 0.2, 0.6), 0.6)
	await get_tree().create_timer(0.9).timeout
	if not is_inside_tree():
		return
	opened.emit()

func _animate_key(delta: float) -> void:
	key_node.rotate_y(delta * 2.4)
	key_node.position.y = KEY_Y + sin(t * 2.6) * 0.07
	label.position.y = 1.6 + sin(t * 2.0) * 0.06
