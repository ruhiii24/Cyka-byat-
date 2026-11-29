extends Node3D
# Stylised world matching the reference video: toon shading, lime grass island with brown
# cliffs over a blue sea, soft pastel sky with drifting clouds, swaying grass, flower spikes.
# Everything is built in code. Player spawns at (0,1,4) facing -Z.

# Late-90s palette. Every colour is already pushed towards dust and moss before
# the shader touches it: a 15-bit framebuffer plus banded light only makes bright
# hues brighter, so neon inputs (the old a8e34b lime) clip into white and stop
# reading as a place. These are the colours a 1998 disc shipped with.
const GRASS := Color("56663c")   # moss and dry earth, not a green highlighter
const DIRT := Color("7a5a40")
const STONE := Color("6f7488")
const WOOD := Color("6b4c33")
const LEAF := Color("3d5a2b")
const BUSH := Color("445f2f")
const SEA := Color("2f576d")
const HORIZON := Color("93a3ad")

const ISLAND := 180.0
var clouds: Array[Node3D] = []

# Each floor is the same island, pushed darker and stranger, with a bigger Hollow wave.
# Clearing a wave plays a cutscene, then the next floor starts (no stairs between floors).
const FLOORS := [
	{
		"name": "Floor 1 — Sunny Shore",
		"hollows": 4,
		"sky": Color("42607f"),
		"sun": Color("e6d2ae"),
		"fog": 0.007,
		"sat": 0.85,
		"chest": Vector3(0, 0, -18),
		"boss": "Mask-Breaker",
		"lines": [
			"The guardian shatters into dust.",
			"She tucks the key into her pocket. It hums, just a little.",
			"The cat meows once, then trots ahead.\n\nThe air turns purple.",
		],
	},
	{
		"name": "Floor 2 — Dusk Hollow",
		"hollows": 6,
		"sky": Color("5c4a85"),
		"sun": Color("cf9560"),
		"fog": 0.010,
		"sat": 0.8,
		"chest": Vector3(-12, 0, 16),
		"boss": "Hollow Hound",
		"lines": [
			"The big one falls, and floor two goes quiet.",
			"The cat is sitting on the last chest, tail flicking.\n\nShe is not scared. She is waiting.",
			"Somewhere below, something heavy shifts in its sleep.",
		],
	},
	{
		"name": "Floor 3 — Moonlit Ruins",
		"hollows": 9,
		"sky": Color("1c2742"),
		"sun": Color("8599b5"),
		"fog": 0.013,
		"sat": 0.68,
		"chest": Vector3(16, 0, 20),
		"boss": "The Gate Warden",
		"lines": [
			"The Gate Warden comes apart, its mask cracking in two.",
			"Beyond the far gate, a cage. Inside it, a familiar shape.",
			"Something much bigger is waking up between her and that cage...",
		],
	},
]

var floor_index := 0
var hollows_left := 0
var player_node: Node3D = null
var cat_node: Node3D = null
var env: Environment = null
var sun: DirectionalLight3D = null
var sky_mat: ProceduralSkyMaterial = null
var cutscene: CanvasLayer = null
var hud: Label = null
var skill_bar: CanvasLayer = null
var chest_node: Node3D = null
var boss_node: Node3D = null
var boss_alive := false

# The opening, before Floor 1: eating with the cat, the kidnapping, and the sword.
# Line 4 hands over the sword, line 5 changes her outfit to the reaper.
const INTRO_LINES := [
	"A quiet afternoon on the island.\n\nJust her, a picnic blanket, and an orange cat.",
	"Then the sky cracked open.",
	"Hollows. The white masks. They took him — pulled him through a door that shouldn't exist.",
	"One stayed behind.\n\nIt turned, and came for her.",
	"The cat padded up and dropped something at her feet.\n\nA sword, white as snow.",
	"The uniform went cold, then black.\n\nHer hand closed around the hilt. She was a reaper now.",
]

func _ready() -> void:
	seed(7)
	_add_environment()
	_add_sea()
	_add_clouds()
	_add_box(Vector3(0, -3, 0), Vector3(ISLAND, 6, ISLAND), Vector3.ZERO, DIRT, true)   # island

	_ledge_tests()
	_stairs_ramp_tower()
	_terraced_mountain(Vector3(0, 0, -45), 6, 26.0)
	_scenery_peaks()
	_bridge_and_gate()
	_stepping_stones()
	_pond_and_forest()
	_add_grass_and_flowers()

	var touch := preload("res://touch_controls.gd").new()
	add_child(touch)
	var player := preload("res://player.gd").new()
	player.position = Vector3(0, 1, 4)
	player.touch = touch
	add_child(player)

	var cat := preload("res://cat_companion.gd").new()
	cat.position = Vector3(1.6, 1, 5.2)
	cat.player = player
	add_child(cat)

	player_node = player
	cat_node = cat

	var emote_bar: CanvasLayer = preload("res://emote_bar.gd").new()
	add_child(emote_bar)
	emote_bar.emote_pressed.connect(func(id: String) -> void:
		player_node.call("play_emote", id))
	player.emoted.connect(func(id: String) -> void:
		cat.call("react", id))
	_add_hud_and_cutscene()
	_intro()

# --- Floors -------------------------------------------------------------------

func _add_hud_and_cutscene() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	hud = Label.new()
	hud.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud.offset_top = 24
	hud.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_theme_font_size_override("font_size", 16)
	hud.add_theme_color_override("font_color", Color("f9f4e6"))
	hud.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	hud.add_theme_constant_override("shadow_offset_y", 2)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)

	cutscene = preload("res://cutscene.gd").new()
	add_child(cutscene)

	skill_bar = preload("res://skill_bar.gd").new()
	add_child(skill_bar)

func _intro() -> void:
	player_node.set_physics_process(false)
	cutscene.line_shown.connect(_on_intro_line)
	cutscene.play(PackedStringArray(INTRO_LINES))
	await cutscene.finished
	cutscene.line_shown.disconnect(_on_intro_line)
	player_node.set_physics_process(true)
	_start_floor(0)

func _on_intro_line(index: int) -> void:
	if index == 4:
		player_node.call("give_sword")
		var s: Node = player_node.get("sword")
		if s != null:
			skill_bar.set("sword", s)
			skill_bar.skill_pressed.connect(func(id: String) -> void: s.call("try_skill", id))
	elif index == 5:
		player_node.call("set_outfit", "reaper")
		skill_bar.set("enabled", true)

func _start_floor(i: int) -> void:
	floor_index = i
	var f: Dictionary = FLOORS[i]

	# The sky is only lifted a little off the floor colour: hazy, dusty air, not
	# the pastel wash the island used to sit in.
	sky_mat.sky_top_color = (f["sky"] as Color).lightened(0.10)
	sky_mat.sky_horizon_color = (f["sky"] as Color).lightened(0.32)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sky_mat.ground_bottom_color = (f["sky"] as Color).lightened(0.15)
	env.fog_light_color = sky_mat.sky_horizon_color
	# Ambient is taken from the sky, so the shadow side of everything picks up the
	# floor's mood instead of the same neutral fill on every floor.
	env.ambient_light_color = (sky_mat.sky_horizon_color as Color).darkened(0.3)
	env.fog_density = f["fog"]
	env.adjustment_saturation = f["sat"]
	sun.light_color = f["sun"]

	player_node.global_position = Vector3(0, 1.2, 4)
	player_node.velocity = Vector3.ZERO
	player_node.set_physics_process(true)
	cat_node.global_position = Vector3(1.6, 1, 5.2)

	_clear_floor_nodes()
	hollows_left = 0
	_spawn_wave(int(f["hollows"]))
	_spawn_chest(f["chest"] as Vector3)
	_update_hud()

func _spawn_wave(count: int) -> void:
	var kinds := ["grunt", "beast", "brute", "wisp"]
	for i in count:
		var a := TAU * float(i) / float(count) + 0.7
		var r := 9.0 + float(i % 3) * 4.0
		var h: CharacterBody3D = preload("res://hollows.gd").new()
		h.set("kind", kinds[i % kinds.size()])
		h.position = Vector3(cos(a) * r, 1.4, sin(a) * r - 2.0)
		h.died.connect(_on_hollow_died)
		add_child(h)
		hollows_left += 1

func _on_hollow_died() -> void:
	hollows_left = maxi(hollows_left - 1, 0)
	if hollows_left == 0 and chest_node != null and bool(chest_node.get("locked")):
		chest_node.call("unlock")
	_update_hud()

# --- Key chest and floor guardian ---------------------------------------------

func _clear_floor_nodes() -> void:
	for n in get_children():
		if n.is_in_group("hollows") or n.is_in_group("bosses") or n == chest_node:
			n.queue_free()
	chest_node = null
	boss_node = null
	boss_alive = false

func _spawn_chest(pos: Vector3) -> void:
	var c: Node3D = preload("res://chest.gd").new()
	c.position = pos
	c.set("player", player_node)
	c.connect("opened", _on_chest_opened)
	add_child(c)
	chest_node = c

func _on_chest_opened() -> void:
	_spawn_boss()

func _spawn_boss() -> void:
	if boss_alive:
		return
	var anchor := Vector3(0, 0, -18)
	if chest_node != null:
		anchor = chest_node.global_position
	var b: CharacterBody3D = preload("res://boss.gd").new()
	b.set("tier", floor_index)
	b.set("boss_name", FLOORS[floor_index]["boss"])
	b.position = anchor + Vector3(0, 1.4, 7.0)
	b.connect("died", _on_boss_died)
	add_child(b)
	boss_node = b
	boss_alive = true
	_update_hud()

func _on_boss_died() -> void:
	boss_alive = false
	_update_hud()
	_floor_clear.call_deferred()

func _update_hud() -> void:
	var f: Dictionary = FLOORS[floor_index]
	if boss_alive:
		hud.text = "%s\nThe guardian is awake!\nswitch skills (right side) and cut it down" % f["name"]
	elif hollows_left > 0:
		hud.text = "%s\nGuards left: %d\nfind the glowing key chest" % [f["name"], hollows_left]
	else:
		hud.text = "%s\nThe chest is unlocked — go open it!" % f["name"]

func _floor_clear() -> void:
	if hollows_left > 0:
		return
	player_node.set_physics_process(false)
	cutscene.play(PackedStringArray(FLOORS[floor_index]["lines"]))
	await cutscene.finished
	if floor_index + 1 >= FLOORS.size():
		hud.text = "The cage is just through that gate...\n(the final boss is still being built)"
		player_node.set_physics_process(true)
		return
	_start_floor(floor_index + 1)

func _process(delta: float) -> void:
	for c in clouds:
		c.position.x += delta * 1.2
		if c.position.x > 220.0:
			c.position.x = -220.0

# --- Structures --------------------------------------------------------------

func _ledge_tests() -> void:
	_add_box(Vector3(4, 0.75, -4), Vector3(3, 1.5, 3), Vector3.ZERO, DIRT, true)
	_add_box(Vector3(-4, 0.75, -4), Vector3(3, 1.5, 3), Vector3(0, 34, 0), DIRT, true)   # rotated
	_add_box(Vector3(0, 0.75, -10), Vector3(4, 1.5, 2), Vector3(0, 17, 0), DIRT, true)

func _stairs_ramp_tower() -> void:
	for i in 8:   # 0.6 m steps: jump up each one
		_add_box(Vector3(14 + i * 1.2, 0.3 + i * 0.6, -4), Vector3(1.2, 0.6 + i * 1.2, 5), Vector3.ZERO, WOOD)
	_add_box(Vector3(14, 1.0, 6), Vector3(10, 0.5, 5), Vector3(0, 0, 25), DIRT, true)   # walkable ramp
	var h := 0.0
	for i in 5:   # tower of 1.5 m tiers: grab each ledge in turn
		var s := 6.0 - i * 0.9
		_add_box(Vector3(24, h + 0.75, 2), Vector3(s, 1.5, s), Vector3(0, i * 20, 0), DIRT, true)
		h += 1.5

func _terraced_mountain(center: Vector3, tiers: int, base: float) -> void:
	var h := 0.0
	for i in tiers:
		var s := base - i * 4.0
		var off := Vector3(sin(i * 1.3), 0, cos(i * 1.3)) * 1.2
		_add_box(center + off + Vector3(0, h + 0.75, 0), Vector3(s, 1.5, s), Vector3(0, i * 21, 0), DIRT.lightened(i * 0.03), true)
		h += 1.5

func _scenery_peaks() -> void:
	var spots := [Vector3(-60, 0, -70), Vector3(55, 0, -75), Vector3(-30, 0, -78), Vector3(75, 0, -30), Vector3(-75, 0, -20), Vector3(30, 0, -80)]
	for p in spots:
		_add_cone(p, randf_range(14.0, 20.0), randf_range(30.0, 48.0), GRASS.darkened(0.1 + randf() * 0.1))

func _bridge_and_gate() -> void:
	_add_box(Vector3(-14, 1.5, 12), Vector3(3, 3, 3), Vector3.ZERO, DIRT, true)
	_add_box(Vector3(-14, 1.5, 28), Vector3(3, 3, 3), Vector3.ZERO, DIRT, true)
	_add_box(Vector3(-14, 2.85, 20), Vector3(1.4, 0.3, 13), Vector3.ZERO, WOOD)
	_add_box(Vector3(-17.5, 0.75, 12), Vector3(3, 1.5, 3), Vector3.ZERO, DIRT, true)
	_add_box(Vector3(-26, 2.5, 6), Vector3(1.5, 5, 1.5), Vector3.ZERO, STONE)
	_add_box(Vector3(-20, 2.5, 6), Vector3(1.5, 5, 1.5), Vector3.ZERO, STONE)
	_add_box(Vector3(-23, 5.25, 6), Vector3(9, 1.5, 2), Vector3.ZERO, STONE)

func _stepping_stones() -> void:
	for i in 7:   # floating platforms spiralling up: a jump challenge
		var a := i * 0.9
		var pos := Vector3(30 + cos(a) * 9.0, 1.0 + i * 0.9, 20 + sin(a) * 9.0)
		_add_box(pos, Vector3(2.6, 0.4, 2.6), Vector3(0, i * 25, 0), DIRT, true)

func _pond_and_forest() -> void:
	var pond := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 7.0
	pm.bottom_radius = 7.0
	pm.height = 0.05
	pond.mesh = pm
	pond.material_override = _toon(Color("436e8a"))
	pond.position = Vector3(-32, 0.03, -10)
	add_child(pond)
	for i in 45:
		var p := Vector3(randf_range(-55, -18), 0, randf_range(-30, 35))
		if Vector2(p.x + 32, p.z + 10).length() < 9.5:
			continue
		_add_tree(p)
	for i in 14:
		_add_rock(Vector3(randf_range(-50, 50), 0, randf_range(10, 45)))
	for i in 30:   # round bushes like the one at the cliff edge in the video
		var p := Vector3(randf_range(-45, 45), 0, randf_range(-28, 40))
		if _blocked(p):
			continue
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := randf_range(0.5, 1.0)
		sm.radius = r
		sm.height = r * 1.4
		b.mesh = sm
		b.material_override = _toon(BUSH.darkened(randf() * 0.15))
		b.position = p + Vector3(0, r * 0.3, 0)
		add_child(b)

# --- Grass and flowers -------------------------------------------------------

func _blocked(p: Vector3) -> bool:
	# Keep grass and bushes out of big solid structures and the pond.
	if p.z < -30.0 and absf(p.x) < 16.0:
		return true
	if Vector2(p.x + 32, p.z + 10).length() < 8.5:
		return true
	if absf(p.x - 24.0) < 3.5 and absf(p.z - 2.0) < 3.5:
		return true
	if p.x > 12.0 and p.x < 25.0 and absf(p.z + 4.0) < 3.0:
		return true
	return false

func _add_grass_and_flowers() -> void:
	# Blade: three crossed triangles, 1 m tall, origin at the base.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := k * PI / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * 0.09
		st.set_uv(Vector2(0, 0))
		st.add_vertex(-d)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(d)
		st.set_uv(Vector2(0.5, 1))
		st.add_vertex(Vector3(0, 1, 0))
	var blade := st.commit()

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, unshaded;
// Unshaded, so these values are what reaches the screen. Keep them in step with
// the GRASS slab above, or the blades glow brighter than the ground they grow from.
uniform vec3 base_color : source_color = vec3(0.16, 0.21, 0.10);
uniform vec3 tip_color : source_color = vec3(0.33, 0.39, 0.20);
void vertex() {
	vec3 wp = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(TIME * 1.6 + wp.x * 0.7 + wp.z * 0.5) * 0.14 * UV.y;
}
void fragment() {
	ALBEDO = mix(base_color, tip_color, UV.y);
}
"""
	var gmat := ShaderMaterial.new()
	gmat.shader = shader

	var gt: Array[Transform3D] = []
	for i in 9000:
		var p := Vector3(randf_range(-48, 48), 0, randf_range(-45, 50))
		if _blocked(p):
			continue
		var h := randf_range(0.5, 1.3)
		var w := randf_range(0.8, 1.5)
		gt.append(Transform3D(Basis(Vector3.UP, randf() * TAU).scaled(Vector3(w, h, w)), p))
	var gmm := MultiMesh.new()
	gmm.transform_format = MultiMesh.TRANSFORM_3D
	gmm.mesh = blade
	gmm.instance_count = gt.size()
	for i in gt.size():
		gmm.set_instance_transform(i, gt[i])
	var gmi := MultiMeshInstance3D.new()
	gmi.multimesh = gmm
	gmi.material_override = gmat
	gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gmi)

	# Flower spikes in pink, blue and white, one-metre cone scaled per instance.
	var spike := CylinderMesh.new()
	spike.top_radius = 0.02
	spike.bottom_radius = 0.08
	spike.height = 1.0
	spike.radial_segments = 5
	spike.rings = 1
	var fmat := StandardMaterial3D.new()
	fmat.vertex_color_use_as_albedo = true
	fmat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	fmat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var colors := [Color("8a4a5c"), Color("3d4570"), Color("9c9a88")]
	var ft: Array[Transform3D] = []
	var fc: Array[Color] = []
	for i in 320:
		var p := Vector3(randf_range(-45, 45), 0, randf_range(-40, 45))
		if _blocked(p):
			continue
		var h := randf_range(0.35, 0.75)
		ft.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1, h, 1)), p + Vector3(0, h * 0.5, 0)))
		fc.append(colors[randi() % colors.size()])
	var fmm := MultiMesh.new()
	fmm.transform_format = MultiMesh.TRANSFORM_3D
	fmm.use_colors = true
	fmm.mesh = spike
	fmm.instance_count = ft.size()
	for i in ft.size():
		fmm.set_instance_transform(i, ft[i])
		fmm.set_instance_color(i, fc[i])
	var fmi := MultiMeshInstance3D.new()
	fmi.multimesh = fmm
	fmi.material_override = fmat
	add_child(fmi)

# --- Props -------------------------------------------------------------------

func _add_tree(pos: Vector3) -> void:
	var s := randf_range(0.8, 1.5)
	var trunk := _add_cyl(pos + Vector3(0, 1.2 * s, 0), 0.35 * s, 2.4 * s, WOOD)
	for j in 2:
		var leaf := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := (1.7 - j * 0.5) * s
		sm.radius = r
		sm.height = r * 1.8
		leaf.mesh = sm
		leaf.material_override = _toon(LEAF.lightened(randf() * 0.2))
		leaf.position = Vector3(0, (1.8 + j * 1.2) * s, 0)
		trunk.add_child(leaf)

func _add_rock(pos: Vector3) -> void:
	var s := randf_range(0.6, 1.4)
	_add_box(pos + Vector3(0, s * 0.4, 0), Vector3(s * 1.4, s * 0.8, s), Vector3(0, randf() * 180, 0), STONE.darkened(0.1))

# --- Sky, sea, clouds ----------------------------------------------------------

func _add_environment() -> void:
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("42607f")
	sky_mat.sky_horizon_color = HORIZON
	sky_mat.ground_horizon_color = HORIZON
	sky_mat.ground_bottom_color = Color("6d7f8b")
	var sky := Sky.new()
	sky.sky_material = sky_mat

	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("93a2b5")   # cool fill, replaced per floor from the sky
	env.ambient_light_energy = 0.22   # low ambient: PS1 shading needs a dark side to band against
	env.fog_enabled = true
	env.fog_light_color = HORIZON
	env.fog_density = 0.007
	env.glow_enabled = false   # no bloom in 1998: the palette stays flat and readable
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.06   # a touch crushed, like a composite signal losing detail
	env.adjustment_brightness = 0.97
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	# A low sun: long raking shadows are most of what made those old rooms moody.
	sun.rotation_degrees = Vector3(-32, -35, 0)
	sun.light_color = Color("e6d2ae")
	sun.light_energy = 0.78   # under 1.0 keeps the lit side off the clipping point
	sun.shadow_enabled = true
	sun.shadow_blur = 0.0   # hard, aliased PS1 shadows
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)

func _add_sea() -> void:
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SEA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sea.mesh = pm
	sea.material_override = mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position.y = -4.0
	add_child(sea)

func _add_clouds() -> void:
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.68, 0.70, 0.73)   # overcast cloud, not paper white
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 16:
		var c := Node3D.new()
		c.position = Vector3(randf_range(-220, 220), randf_range(28, 55), randf_range(-170, 40))
		for j in randi_range(3, 5):
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			mi.mesh = sm
			mi.material_override = cmat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var r := randf_range(6.0, 11.0)
			mi.scale = Vector3(r * 2.0, r * 1.1, r * 1.5)
			mi.position = Vector3(j * 9.0 - 18.0 + randf_range(-3, 3), randf_range(-1.5, 2.0), randf_range(-3, 3))
			c.add_child(mi)
		add_child(c)
		clouds.append(c)

# --- Builders ----------------------------------------------------------------

const PS1 := preload("res://ps1.gd")

# Whole world shares the PS1 material library, so sky, cliffs and characters
# never drift apart in style.
func _toon(color: Color) -> ShaderMaterial:
	return PS1.mat(color)

# cap = true: `color` is the dirt/cliff colour and a thin lime grass slab covers the top face.
func _add_box(pos: Vector3, size: Vector3, rot_deg: Vector3, color: Color, cap := false) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees = rot_deg
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = _toon(color)
	body.add_child(mi)
	if cap:
		var gm := MeshInstance3D.new()
		var gmesh := BoxMesh.new()
		gmesh.size = Vector3(size.x + 0.02, 0.2, size.z + 0.02)
		gm.mesh = gmesh
		gm.material_override = _toon(GRASS)
		gm.position = Vector3(0, size.y * 0.5 - 0.09, 0)
		body.add_child(gm)
	add_child(body)
	return body

func _add_cyl(pos: Vector3, radius: float, height: float, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mi.mesh = mesh
	mi.material_override = _toon(color)
	body.add_child(mi)
	add_child(body)
	return body

func _add_cone(base_pos: Vector3, radius: float, height: float, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = base_pos + Vector3(0, height * 0.5, 0)
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 7   # chunky low-poly look
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _toon(color)
	body.add_child(mi)
	var col := CollisionShape3D.new()
	col.shape = mesh.create_convex_shape()
	body.add_child(col)
	add_child(body)
