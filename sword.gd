extends Node3D
# Sode no Shirayuki, Rukia's sword: a white katana, one weapon and three skills on cooldowns.
#   slash       - a quick swipe, very short cooldown
#   tsukishiro  - First Dance: a ring of frost bursts out of the ground around her
#   hakuren     - Second Dance: a wave of ice spikes tears forward in a line
# The sword only starts working once the cat hands it over (enabled = true).

const BLADE_SCENE := preload("res://sode_no_shirayuki_-_bleachrukiakuchiki.glb")
const SWORD_SCALE := 0.083       # the export is 7.17 units long and hangs off a 1.6x outfit, so
								 # this lands the katana at about 0.95 m - a real sword for her size
const GRIP_Y := 6.76             # where the fist closes on the handle, in the model's own units
const EDGE := Color("ffffff")
const FROST := Color("cfe4ff")

const SKILLS := {
	"slash": {"cd": 0.55, "dmg": 1, "range": 2.6},
	"tsukishiro": {"cd": 5.0, "dmg": 3, "range": 4.8},
	"hakuren": {"cd": 8.0, "dmg": 4, "reach": 15.0},
}

var enabled := false
var player: Node3D = null
var blade: Node3D = null
var remaining := {"slash": 0.0, "tsukishiro": 0.0, "hakuren": 0.0}
var totals := {"slash": 0.55, "tsukishiro": 5.0, "hakuren": 8.0}

const PS1 := preload("res://ps1.gd")

func _ready() -> void:
	_build_blade()

func _process(delta: float) -> void:
	for id in remaining:
		remaining[id] = maxf(remaining[id] - delta, 0.0)

# --- The katana itself --------------------------------------------------------

func _frost_mat(c: Color) -> ShaderMaterial:
	return PS1.glow(c, 0.6)

func _fx_mat(c: Color, a := 0.8) -> StandardMaterial3D:
	# The PS1 shaders are opaque on purpose, so the fading shapes (slash arc, frost ring) use a
	# plain unshaded material instead; a shader material cannot be given an alpha value at runtime.
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c.r, c.g, c.b, a)
	return m

func _build_blade() -> void:
	# The user's Sode no Shirayuki export: a white katana with a long ribbon spiralling around it.
	# In the file the blade points down and the grip is the top third, so this turns it blade-up,
	# scales it to a real katana and parks the grip on the origin - that origin is then parented to
	# her right hand bone, which is why the sword follows every swing of her arm.
	blade = Node3D.new()
	blade.name = "Blade"
	add_child(blade)
	var model: Node3D = BLADE_SCENE.instantiate()
	blade.add_child(model)
	blade.scale = Vector3.ONE * SWORD_SCALE
	blade.rotation.x = PI
	blade.position.y = GRIP_Y * SWORD_SCALE
	var material := _paint(model)
	# The ribbon that spirals round the blade is part of the very same surface in the export, so it
	# is split off here and hung on its own spring chain (see ribbon.gd). The blade itself, the guard
	# and the handle stay one rigid piece.
	var ribbon: Node = preload("res://ribbon.gd").new()
	ribbon.name = "Ribbon"
	add_child(ribbon)
	ribbon.call("build", model, material)

func _paint(n: Node) -> Material:
	# Same 1998 material pass the outfits get, so the blade reads as painted PS1 geometry rather
	# than a glossy modern render dropped into the island. Returns it so the split ribbon can be
	# painted to match.
	var made: Material = null
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
				if src != null and src.albedo_texture != null:
					var m := PS1.char_mat(src.albedo_texture)
					mi.set_surface_override_material(i, m)
					made = m
	for c in n.get_children():
		var child := _paint(c)
		if child != null:
			made = child
	return made

# A quick white arc in front of her, so every skill reads as a sword move even when nothing is in
# range of the damage check.
func _swish(radius: float, tilt: float) -> void:
	if player == null:
		return
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.84
	torus.outer_radius = radius
	torus.rings = 20
	torus.ring_segments = 5
	mi.mesh = torus
	var mat := _fx_mat(EDGE, 0.8)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fwd := _facing()
	var host := player.get_parent()
	host.add_child(mi)
	mi.global_transform = Transform3D(Basis.from_euler(Vector3(0.0, atan2(fwd.x, fwd.z), tilt)),
		player.global_position + Vector3(0, 1.05, 0) + fwd * 0.8)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3(1.35, 1.35, 1.35), 0.2)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.2)
	tw.tween_callback(mi.queue_free)

# --- Skills -------------------------------------------------------------------

func try_skill(id: String) -> bool:
	if not enabled or player == null or not SKILLS.has(id):
		return false
	if remaining[id] > 0.0:
		return false
	remaining[id] = SKILLS[id]["cd"]
	player.call("swing", id)
	player.call("flash_mood", "angry", 0.8)
	if id == "slash":
		_do_slash()
	elif id == "tsukishiro":
		_do_tsukishiro()
	else:
		_do_hakuren()
	return true

func _hollows() -> Array[Node]:
	# floor guardians live in "bosses" but take sword damage the same way
	var out: Array[Node] = []
	for group in ["hollows", "bosses"]:
		for h in get_tree().get_nodes_in_group(group):
			if h.get("alive") == true:
				out.append(h)
	return out

func _facing() -> Vector3:
	var fwd := -player.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized()

func _do_slash() -> void:
	_swish(1.7, 0.6)
	var origin := player.global_position + Vector3(0, 0.9, 0)
	var fwd := _facing()
	for h in _hollows():
		var rel: Vector3 = h.global_position - origin
		rel.y = 0.0
		if rel.length() <= float(SKILLS["slash"]["range"]) and fwd.dot(rel.normalized()) > 0.15:
			h.call("hurt", int(SKILLS["slash"]["dmg"]))

func _do_tsukishiro() -> void:
	_swish(2.4, 0.0)
	var origin := player.global_position
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = float(SKILLS["tsukishiro"]["range"])
	cm.bottom_radius = float(SKILLS["tsukishiro"]["range"])
	cm.height = 0.08
	cm.radial_segments = 24
	ring.mesh = cm
	var mat := _fx_mat(FROST, 0.55)
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(0.15, 1, 0.15)
	player.get_parent().add_child(ring)
	ring.global_position = origin + Vector3(0, 0.12, 0)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector3(1, 1, 1), 0.28)
	tw.parallel().tween_property(ring, "global_position:y", origin.y + 0.6, 0.5)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.5)
	tw.tween_callback(ring.queue_free)

	for h in _hollows():
		var rel: Vector3 = h.global_position - origin
		rel.y = 0.0
		if rel.length() <= float(SKILLS["tsukishiro"]["range"]):
			h.call("hurt", int(SKILLS["tsukishiro"]["dmg"]))
			if h.has_method("freeze"):
				h.call("freeze", 1.8)

func _do_hakuren() -> void:
	_swish(2.9, -0.9)
	var origin := player.global_position
	var fwd := _facing()
	var reach := float(SKILLS["hakuren"]["reach"])
	var last := origin + fwd * reach
	# damage along the whole line first, then show the ice spikes
	for h in _hollows():
		var close: Vector3 = Geometry3D.get_closest_point_to_segment(h.global_position, origin, last)
		if h.global_position.distance_to(close) < 1.7:
			h.call("hurt", int(SKILLS["hakuren"]["dmg"]))
			if h.has_method("freeze"):
				h.call("freeze", 1.2)
	for i in 9:
		var p := origin + fwd * (2.0 + i * (reach - 2.0) / 8.0)
		var spike := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.34
		cm.height = 1.5
		cm.radial_segments = 5
		cm.rings = 1
		spike.mesh = cm
		spike.material_override = _frost_mat(EDGE)
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spike.rotation.z = randf_range(-0.2, 0.2)
		player.get_parent().add_child(spike)
		spike.global_position = p + Vector3(0, -0.6, 0)
		var base_y := spike.global_position.y
		var tw := spike.create_tween()
		tw.tween_interval(i * 0.03)
		tw.tween_property(spike, "global_position:y", base_y + 1.3, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(spike, "global_position:y", base_y - 0.4, 0.35).set_delay(0.35)
		tw.tween_callback(spike.queue_free)
