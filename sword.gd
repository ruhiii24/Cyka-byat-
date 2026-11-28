extends Node3D
# Sode no Shirayuki, Rukia's sword: a white katana, one weapon and three skills on cooldowns.
#   slash       - a quick swipe, very short cooldown
#   tsukishiro  - First Dance: a ring of frost bursts out of the ground around her
#   hakuren     - Second Dance: a wave of ice spikes tears forward in a line
# The sword only starts working once the cat hands it over (enabled = true).

const BLADE := Color("eef4ff")
const EDGE := Color("ffffff")
const FROST := Color("cfe4ff")
const HILT := Color("f6f2e8")
const GRIP := Color("e2ded1")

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
var swing_t := 0.0

func _ready() -> void:
	_build_blade()

func _process(delta: float) -> void:
	for id in remaining:
		remaining[id] = maxf(remaining[id] - delta, 0.0)
	swing_t = maxf(swing_t - delta, 0.0)
	if blade != null:
		var want := -2.58 + sin(swing_t * 22.0) * swing_t * 2.2
		blade.rotation.x = lerpf(blade.rotation.x, want, clampf(14.0 * delta, 0.0, 1.0))

# --- The katana itself --------------------------------------------------------

func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	m.roughness = 1.0
	return m

func _frost_mat(c: Color) -> StandardMaterial3D:
	var m := _mat(c)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.6
	return m

func _part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation_degrees = rot
	parent.add_child(mi)
	return mi

func _build_blade() -> void:
	blade = Node3D.new()
	blade.name = "Blade"
	add_child(blade)

	var steel := BoxMesh.new()
	steel.size = Vector3(0.055, 0.92, 0.016)
	_part(blade, steel, BLADE, Vector3(0, 0.52, 0))

	var edge := BoxMesh.new()
	edge.size = Vector3(0.014, 0.92, 0.02)
	_part(blade, edge, EDGE, Vector3(0.034, 0.52, 0))

	var tip := CylinderMesh.new()
	tip.top_radius = 0.0
	tip.bottom_radius = 0.042
	tip.height = 0.16
	tip.radial_segments = 4
	tip.rings = 1
	var t := _part(blade, tip, EDGE, Vector3(0, 1.05, 0))
	t.rotation.z = PI   # point the tip up the blade

	var guard := CylinderMesh.new()
	guard.top_radius = 0.085
	guard.bottom_radius = 0.085
	guard.height = 0.022
	guard.radial_segments = 12
	_part(blade, guard, HILT, Vector3(0, 0.05, 0))

	var grip := CylinderMesh.new()
	grip.top_radius = 0.032
	grip.bottom_radius = 0.03
	grip.height = 0.3
	grip.radial_segments = 8
	_part(blade, grip, GRIP, Vector3(0, -0.12, 0))

	for i in 4:   # the little white wrap knots on the hilt
		var ring := CylinderMesh.new()
		ring.top_radius = 0.036
		ring.bottom_radius = 0.036
		ring.height = 0.018
		ring.radial_segments = 8
		_part(blade, ring, HILT, Vector3(0, -0.02 - i * 0.065, 0))

	var pommel := SphereMesh.new()
	pommel.radial_segments = 8
	pommel.rings = 4
	_part(blade, pommel, HILT, Vector3(0, -0.29, 0))

# --- Skills -------------------------------------------------------------------

func try_skill(id: String) -> bool:
	if not enabled or player == null or not SKILLS.has(id):
		return false
	if remaining[id] > 0.0:
		return false
	remaining[id] = SKILLS[id]["cd"]
	swing_t = 0.36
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
	var origin := player.global_position + Vector3(0, 0.9, 0)
	var fwd := _facing()
	for h in _hollows():
		var rel: Vector3 = h.global_position - origin
		rel.y = 0.0
		if rel.length() <= float(SKILLS["slash"]["range"]) and fwd.dot(rel.normalized()) > 0.15:
			h.call("hurt", int(SKILLS["slash"]["dmg"]))

func _do_tsukishiro() -> void:
	var origin := player.global_position
	var ring := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = float(SKILLS["tsukishiro"]["range"])
	cm.bottom_radius = float(SKILLS["tsukishiro"]["range"])
	cm.height = 0.08
	cm.radial_segments = 24
	ring.mesh = cm
	var mat := _frost_mat(FROST)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.55
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = origin + Vector3(0, 0.12, 0)
	ring.scale = Vector3(0.15, 1, 0.15)
	get_parent().add_child(ring)
	var tw := ring.create_tween()
	tw.tween_property(ring, "scale", Vector3(1, 1, 1), 0.28)
	tw.parallel().tween_property(ring, "position:y", 0.6, 0.5)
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
		spike.position = p + Vector3(0, -0.6, 0)
		spike.rotation.z = randf_range(-0.2, 0.2)
		get_parent().add_child(spike)
		var tw := spike.create_tween()
		tw.tween_interval(i * 0.03)
		tw.tween_property(spike, "position:y", 0.7, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(spike, "position:y", -1.0, 0.35).set_delay(0.35)
		tw.tween_callback(spike.queue_free)
