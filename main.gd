extends Node3D
# Stylised world: toon-shaded props on a Terrain3D height ridge island over a blue sea,
# soft pastel sky with drifting clouds (Sky3D), swaying grass, flower spikes.
# Everything is built in code. Player spawns at (0, 1, 4) facing -Z.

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

const LAND := preload("res://world_terrain.gd")
var land: Node3D = null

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
		"chest": Vector3(0, 0, -63),
		"boss": "Mask-Breaker",
		"lines": [
			"The guardian shatters into dust.",
			"She tucks the key into her pocket. It hums, just a little.",
			"Coco meows once, then trots ahead.\n\nThe air turns purple.",
		],
	},
	{
		"name": "Floor 2 — Dusk Hollow",
		"hollows": 6,
		"sky": Color("5c4a85"),
		"sun": Color("cf9560"),
		"fog": 0.010,
		"sat": 0.8,
		"chest": Vector3(-11, 0, 18),
		"boss": "Hollow Hound",
		"lines": [
			"The big one falls, and floor two goes quiet.",
			"Coco is sitting on the last chest, tail flicking.\n\nHe is not scared. He is waiting.",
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
		"chest": Vector3(14, 0, 12),
		"boss": "The Gate Warden",
		"lines": [
			"The Gate Warden comes apart, its mask cracking in two.",
			"Beyond the far gate, a cage. Inside it, a familiar shape.",
			"Something much bigger is waking up between her and that cage...",
		],
	},
]

# Where she starts, on the beach, and where the Hollows wait along the trail.
const SPAWN := Vector3(0.0, 0.0, 48.0)
const HOLLOW_SPOTS: Array[Vector2] = [
	Vector2(8, 22), Vector2(-4, 10), Vector2(16, -27), Vector2(3, -55), Vector2(-6, 30),
	Vector2(1, -22), Vector2(12, -43), Vector2(-7, 13), Vector2(-5, -58),
]

# What the HUD says when she picks up the thing he dropped (what it is: still to be decided).
const ITEM_TEXT := "Something of his.\nHe came this way."
const ITEM_SPOT := Vector2(1.0, 30.0)

var waiting_for_item := false
var floor_index := 0
var hollows_left := 0
var player_node: Node3D = null
var cat_node: Node3D = null
var env: Environment = null
var sun: DirectionalLight3D = null
var sky3d: Node = null    # the Sky3D addon: sky, sun, moon, stars, clouds
var cutscene: CanvasLayer = null
var hud: Label = null
var skill_bar: CanvasLayer = null
var chest_node: Node3D = null
var boss_node: Node3D = null
var boss_alive := false

# The opening, before Floor 1: eating with the cat, the kidnapping, and the sword.
# Line 4 hands over the sword, line 5 changes her outfit to the reaper.
const INTRO_LINES := [
	"A quiet afternoon on the island.\n\nJust her, a picnic blanket, and Coco, her orange cat.",
	"Then the sky cracked open.",
	"Hollows. The white masks. They took him — pulled him through a door that shouldn't exist.",
	"One stayed behind.\n\nIt turned, and came for her.",
	"Coco padded up and dropped something at her feet.\n\nA sword, white as snow.",
	"The uniform went cold, then black.\n\nHer hand closed around the hilt. She was a reaper now.",
]

func _ready() -> void:
	seed(7)
	_add_environment()
	_add_sea()
	_skip_cloud_rolls()
	land = LAND.new()
	add_child(land)
	await land.build()
	_add_occluders()
	_pond_and_forest()
	var pond_dressing: Node3D = preload("res://pond.gd").new()
	pond_dressing.set("land", land)
	add_child(pond_dressing)
	for script in [preload("res://climb.gd"), preload("res://arena.gd")]:
		var part: Node3D = script.new()
		part.set("land", land)
		add_child(part)
	_build_gate()
	var beach: Node3D = preload("res://beach.gd").new()
	beach.set("land", land)
	add_child(beach)
	var forest: Node3D = preload("res://forest.gd").new()
	forest.set("land", land)
	add_child(forest)
	_add_grass_and_flowers()

	var touch := preload("res://touch_controls.gd").new()
	add_child(touch)
	var player := preload("res://player.gd").new()
	player.position = Vector3(SPAWN.x, _ground(SPAWN.x, SPAWN.z) + 1.0, SPAWN.z)
	player.touch = touch
	add_child(player)
	# Terrain LODs and collision follow the player around the island.
	land.focus_on(player)

	var cat := preload("res://cat_companion.gd").new()
	cat.position = Vector3(1.6, _ground(1.6, SPAWN.z + 1.2) + 0.5, SPAWN.z + 1.2)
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

# The old mesh clouds drew random numbers here. Sky3D replaces them, but the same number of
# draws is still made so that nothing placed afterwards moves.
func _skip_cloud_rolls() -> void:
	for i in 16:
		for n in 3:
			randf()
		for j in randi_range(3, 5):
			for n in 4:
				randf()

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

	# a boss fight may have left the sky dimmed
	if _dusk != null:
		_dusk.kill()
	_set_sky_floor(i)
	# The haze takes half its colour from the sun, so the air around the light rays matches them.
	# Fog and the shade fill follow it on every floor. Set after the sky, which also writes ambient.
	var horizon := (f["sky"] as Color).lightened(0.32).lerp(f["sun"], 0.5)
	env.fog_light_color = horizon
	env.ambient_light_color = horizon.darkened(0.12)
	env.fog_density = f["fog"]
	env.adjustment_saturation = f["sat"]

	player_node.global_position = Vector3(SPAWN.x, _ground(SPAWN.x, SPAWN.z) + 1.2, SPAWN.z)
	player_node.velocity = Vector3.ZERO
	player_node.set_physics_process(true)
	cat_node.global_position = Vector3(1.6, _ground(1.6, SPAWN.z + 1.2) + 0.2, SPAWN.z + 1.2)

	_clear_floor_nodes()
	hollows_left = 0
	# on the first floor the Hollows only come once she has found what he dropped
	waiting_for_item = i == 0
	if waiting_for_item:
		_drop_item()
	else:
		_spawn_wave(int(f["hollows"]))
	_spawn_chest(f["chest"] as Vector3)
	_update_hud()

func _drop_item() -> void:
	var item: Node3D = preload("res://dropped_item.gd").new()
	item.position = Vector3(ITEM_SPOT.x, _ground(ITEM_SPOT.x, ITEM_SPOT.y), ITEM_SPOT.y)
	item.set("player", player_node)
	item.connect("found", _on_item_found)
	add_child(item)

func _on_item_found() -> void:
	waiting_for_item = false
	player_node.call("flash_mood", "sad", 3.0)
	_spawn_wave(int(FLOORS[floor_index]["hollows"]))
	hud.text = ITEM_TEXT
	get_tree().create_timer(4.0).timeout.connect(_update_hud)

func _spawn_wave(count: int) -> void:
	var kinds := ["grunt", "beast", "brute", "wisp"]
	for i in count:
		var spot := HOLLOW_SPOTS[i % HOLLOW_SPOTS.size()]
		var px := spot.x
		var pz := spot.y
		var h: CharacterBody3D = preload("res://hollows.gd").new()
		h.set("kind", kinds[i % kinds.size()])
		h.position = Vector3(px, _ground(px, pz) + 1.4, pz)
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
	c.position = Vector3(pos.x, _ground(pos.x, pos.z), pos.z)
	c.set("player", player_node)
	c.connect("opened", _on_chest_opened)
	add_child(c)
	chest_node = c

func _on_chest_opened() -> void:
	if player_node != null:
		player_node.call("flash_mood", "happy", 2.0)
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
	if floor_index == 0:
		_darken_sky()
	_update_hud()

func _on_boss_died() -> void:
	boss_alive = false
	_update_hud()
	_floor_clear.call_deferred()

# The first guardian brings the weather with it: the sky sinks toward a bruised dusk while it
# wakes. _start_floor puts the light back.
const SUN_ENERGY := 0.90
const STORM := Color("1c2742")   # the night sky of the last floor
var _dusk: Tween = null

func _darken_sky() -> void:
	var dome: Node = sky3d.get("sky")
	var tint: Color = dome.get("atm_day_tint")
	var horizon: Color = env.fog_light_color.lerp(STORM, 0.65)
	_dusk = create_tween().set_parallel(true)
	_dusk.tween_property(dome, "atm_day_tint", tint.lerp(STORM, 0.75), 3.0)
	_dusk.tween_property(dome, "exposure", 0.45, 3.0)
	_dusk.tween_property(env, "fog_light_color", horizon, 3.0)
	_dusk.tween_property(env, "ambient_light_color", horizon.darkened(0.12), 3.0)
	_dusk.tween_property(sun, "light_energy", 0.5, 3.0)

func _update_hud() -> void:
	var f: Dictionary = FLOORS[floor_index]
	if boss_alive:
		hud.text = "%s\nThe guardian is awake!\nswitch skills (right side) and cut it down" % f["name"]
	elif waiting_for_item:
		hud.text = "%s\nSomething is glinting on the forest trail." % f["name"]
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

# --- Structures --------------------------------------------------------------

func _ground(x: float, z: float) -> float:
	return land.height(x, z)

# Occlusion culling: whatever is hidden behind the cliff is not drawn at all. The boxes sit
# well inside solid rock, clear of the trail's cutting and under the arena floor.
func _add_occluders() -> void:
	get_viewport().use_occlusion_culling = true
	for block in [[Vector3(0, 2.5, -61), Vector3(54, 9, 18)], [Vector3(-18, 2.5, -49), Vector3(18, 9, 6)]]:
		var box := BoxOccluder3D.new()
		box.size = block[1]
		var occluder := OccluderInstance3D.new()
		occluder.occluder = box
		occluder.position = block[0]
		add_child(occluder)

# A plain red gate at the far end of the trail, tall enough to see from the beach.
func _build_gate() -> void:
	var y := _ground(0.0, -68.0)
	var red := Color("7d2f2a")
	for side in [-1.0, 1.0]:
		_add_cyl(Vector3(side * 3.2, y + 3.5, -68.0), 0.4, 7.0, red)
	_add_box(Vector3(0, y + 7.2, -68.0), Vector3(9.4, 0.6, 0.9), Vector3.ZERO, red)
	_add_box(Vector3(0, y + 5.8, -68.0), Vector3(7.2, 0.4, 0.5), Vector3.ZERO, red)

func _pond_and_forest() -> void:
	var pond := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 7.9
	pm.bottom_radius = 7.9
	pm.height = 0.05
	pm.radial_segments = 20
	pm.rings = 1
	pond.mesh = pm
	pond.material_override = PS1.water(Color("436e8a"))
	pond.position = Vector3(0, -0.15, -8)
	pond.layers = 4   # left out of its own reflection
	add_child(pond)
	var mirror: Node = preload("res://pond_mirror.gd").new()
	mirror.set("center", Vector3(0, -0.125, -8))
	mirror.set("water", pond.material_override)
	mirror.set("sea", _sea_mat)
	add_child(mirror)
	# stepping stones straight across, tops just above the shore
	for i in 9:
		var x := 0.5 if i % 2 == 0 else -0.5
		var stone := _add_cyl(Vector3(x, -0.7, 0.4 - i * 2.05), 0.85, 2.4, STONE.darkened(0.1))
		(stone.get_child(1) as MeshInstance3D).material_override = PS1.stone(STONE.darkened(0.1))
	# trees framing the forest stretch, clear of the trail and the chests
	for i in 55:
		var p := Vector3(randf_range(-28, 28), 0, randf_range(5, 40))
		# the strip down the middle stays open so the gate shows from the beach
		if absf(p.x) < 5.0 or land.trail_distance(p.x, p.z) < 5.0 or _near_chest(p):
			continue
		if _ground(p.x, p.z) < 0.15 or land.slope(p.x, p.z) > 0.5:
			continue
		_add_tree(p)

func _near_chest(p: Vector3) -> bool:
	for f: Dictionary in FLOORS:
		var c: Vector3 = f["chest"]
		if Vector2(p.x - c.x, p.z - c.z).length() < 6.0:
			return true
	return false

# --- Grass and flowers -------------------------------------------------------

# Scatter cell size in metres. Grass and flowers get one MultiMesh per cell so
# Godot's view-frustum culling can skip every cell outside the camera view;
# one MultiMesh for the whole island could only be drawn or skipped as a whole.
const SCATTER_CELL := 16.0
const GRASS_VIEW := 34.0      # grass cells farther than this from the camera are not drawn
const FLOWER_VIEW := 46.0

func _blocked(p: Vector3) -> bool:
	# Keep grass off the trail, the beach, the pond and the arena floor.
	if p.z > 40.0 or land.trail_distance(p.x, p.z) < 2.4:
		return true
	if Vector2(p.x, p.z + 8.0).length() < 8.6:
		return true
	return Vector2(p.x, p.z + 59.0).length() < 9.0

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
render_mode cull_disabled, ambient_light_disabled, specular_disabled;
// Sun colour and ambient are ignored, so these values are what reaches the screen; only shadows
// darken them, by the same amount as the floor (shadow_level in floor.gdshader). Keep them in step
// with the GRASS slab above, or the blades glow brighter than the ground they grow from.
const float SHADOW_LEVEL = 0.55;
uniform vec3 base_color : source_color = vec3(0.16, 0.21, 0.10);
uniform vec3 tip_color : source_color = vec3(0.33, 0.39, 0.20);
void vertex() {
	vec3 wp = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(TIME * 1.6 + wp.x * 0.7 + wp.z * 0.5) * 0.14 * UV.y;
}
void fragment() {
	// Ambient occlusion: little light gets down between the blades, so the roots are darker.
	float ao = mix(0.45, 1.0, smoothstep(0.0, 0.65, UV.y));
	ALBEDO = mix(base_color, tip_color, UV.y) * ao;
	// Shade both sides of a blade as if it faced up, like the ground under it.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	EMISSION = ALBEDO * SHADOW_LEVEL;
}
void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += vec3((1.0 - SHADOW_LEVEL) * ATTENUATION);
	}
}
"""
	var gmat := ShaderMaterial.new()
	gmat.shader = shader

	var gt: Array[Transform3D] = []
	for i in 9000:
		var p := Vector3(randf_range(-40, 40), 0, randf_range(-70, 42))
		if _blocked(p):
			continue
		p.y = _ground(p.x, p.z)
		if p.y < 0.05 or land.slope(p.x, p.z) > 0.6:
			continue
		var h := randf_range(0.5, 1.3)
		var w := randf_range(0.8, 1.5)
		gt.append(Transform3D(Basis(Vector3.UP, randf() * TAU).scaled(Vector3(w, h, w)), p))
	_add_scatter_chunks(blade, gmat, gt, [], GRASS_VIEW)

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
		var p := Vector3(randf_range(-40, 40), 0, randf_range(-70, 42))
		if _blocked(p):
			continue
		p.y = _ground(p.x, p.z)
		if p.y < 0.05 or land.slope(p.x, p.z) > 0.6:
			continue
		var h := randf_range(0.35, 0.75)
		ft.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1, h, 1)), p + Vector3(0, h * 0.5, 0)))
		fc.append(colors[randi() % colors.size()])
	_add_scatter_chunks(spike, fmat, ft, fc, FLOWER_VIEW)


func _add_scatter_chunks(mesh: Mesh, mat: Material, xforms: Array[Transform3D], colors: Array[Color], view_end: float) -> void:
	# One MultiMesh per grid cell keeps each cell's bounds small, so the renderer
	# drops cells that are off screen or farther than view_end from the camera.
	var buckets: Dictionary = {}
	for i in xforms.size():
		var p := xforms[i].origin
		var key := Vector2i(floori(p.x / SCATTER_CELL), floori(p.z / SCATTER_CELL))
		var b: Array = buckets.get(key, [[], []])
		(b[0] as Array).append(xforms[i])
		if colors.size() > 0:
			(b[1] as Array).append(colors[i])
		buckets[key] = b
	for key: Vector2i in buckets:
		var b: Array = buckets[key]
		var xs: Array = b[0]
		var cs: Array = b[1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = cs.size() > 0
		mm.mesh = mesh
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i] as Transform3D)
			if mm.use_colors:
				mm.set_instance_color(i, cs[i] as Color)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 2   # not drawn in the pond reflection
		# The wind sways blade tips up to ~0.2 m past the instance origin, so pad the culling box.
		mi.custom_aabb = AABB(Vector3(key.x * SCATTER_CELL, -2.0, key.y * SCATTER_CELL), Vector3(SCATTER_CELL, 26.0, SCATTER_CELL)).grow(0.5)
		mi.visibility_range_end = view_end
		mi.visibility_range_end_margin = 0.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		add_child(mi)

# --- Props -------------------------------------------------------------------

func _add_tree(pos: Vector3) -> void:
	var s := randf_range(0.8, 1.5)
	pos.y = _ground(pos.x, pos.z)
	preload("res://cosmo_trees.gd").add(self, pos, s * 0.75)
	_add_light_shafts(pos, s)

# Light rays: a few see-through strips falling from each canopy along the sun's direction. Real
# volumetric light is far too heavy for a phone.
var _shaft_mat: ShaderMaterial = null

func _add_light_shafts(pos: Vector3, s: float) -> void:
	if _shaft_mat == null:
		var shader := Shader.new()
		shader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, fog_disabled, skip_vertex_transform;
uniform vec3 color : source_color = vec3(0.90, 0.82, 0.68);
uniform vec3 fall = vec3(0.486, -0.530, -0.695);   // the way the sunlight travels
varying vec2 at;
void vertex() {
	at = vec2(VERTEX.x * 2.0, 0.5 - VERTEX.y);     // -1..1 across, 0 at the top to 1 at the foot
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 top = MODEL_MATRIX[3].xyz;
	vec3 middle = top + fall * 5.4 * size * at.y;
	// turn the strip about its own length so it always faces the camera
	vec3 side = normalize(cross(fall, CAMERA_POSITION_WORLD - middle));
	vec3 world = middle + side * at.x * mix(0.18, 0.55, at.y) * size;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
}
void fragment() {
	float soft = 1.0 - abs(at.x);
	float ends = smoothstep(0.0, 0.25, at.y) * (1.0 - smoothstep(0.6, 1.0, at.y));
	ALBEDO = color;
	ALPHA = soft * soft * ends * 0.12 * smoothstep(1.5, 4.0, length(VERTEX));
}
"""
		_shaft_mat = ShaderMaterial.new()
		_shaft_mat.shader = shader
	for i in 3:
		var ray := MeshInstance3D.new()
		ray.mesh = QuadMesh.new()
		ray.material_override = _shaft_mat
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ray.position = pos + Vector3(randf_range(-1.1, 1.1), 2.9, randf_range(-1.1, 1.1)) * s
		ray.scale = Vector3.ONE * s
		ray.custom_aabb = AABB(Vector3(-1, -4, -5), Vector3(5, 5, 6))   # where the shader draws it
		ray.visibility_range_end = 45.0
		add_child(ray)

func _add_rock(pos: Vector3) -> void:
	pos.y = _ground(pos.x, pos.z)
	if pos.y < 0.05:
		return
	var s := randf_range(0.6, 1.4)
	_add_box(pos + Vector3(0, s * 0.4, 0), Vector3(s * 1.4, s * 0.8, s), Vector3(0, randf() * 180, 0), STONE.darkened(0.1))

# --- Sky, sea ----------------------------------------------------------

func _add_environment() -> void:
	# Sky3D makes its own Environment and sky; the settings below are then laid over it.
	sky3d = SKY3D.new()
	add_child(sky3d)
	sky3d.set("game_time_enabled", false)   # each floor holds its own hour
	sky3d.set("fog_enabled", false)         # the built-in fog below is much cheaper on a phone
	sky3d.set("sky_contribution", 0.0)      # the shade fill is the floor colour, not the sky
	sky3d.set("wind_speed", 4.0)

	env = sky3d.get("environment")
	env.background_mode = Environment.BG_SKY
	env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL   # clouds move, so spread the redraw out
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("93a2b5")   # cool fill, replaced per floor from the sky
	env.ambient_light_energy = 0.30   # low ambient: PS1 shading needs a dark side to band against
	env.fog_enabled = true
	env.fog_light_color = HORIZON
	env.fog_density = 0.007
	# The cheap stand-in for volumetric fog: far things take on the sky's colour, and the haze
	# glows when she looks toward the sun.
	env.fog_aerial_perspective = 0.5
	env.fog_sun_scatter = 0.45
	# Filmic rolls bright light off gently. Not ACES: it crushes the darks, and her kimono is near black.
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	# A soft bloom on the brightest things only: sun glints, sky edges, light rays.
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 0.85
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.06   # a touch crushed, like a composite signal losing detail
	env.adjustment_brightness = 0.97

	_set_sky_floor(0)

# Where the sun stands on each floor, in degrees from straight up (past 90 = below the horizon).
const SUN_ZENITH := [58.0, 74.0, 115.0]
const MOON_ZENITH := 50.0
const LIGHT_AZIMUTH := -35.0

# Points the sky at this floor's hour and leaves `sun` as the one light that is on
# (the sun by day, the moon at night). The grass shader would count two lights twice.
func _set_sky_floor(i: int) -> void:
	var f: Dictionary = FLOORS[i]
	var night: bool = SUN_ZENITH[i] > 90.0
	var dome: Node = sky3d.get("sky")
	dome.set("exposure", 1.0)
	dome.set("sun_light_color", f["sun"])
	dome.set("sun_horizon_light_color", f["sun"])
	var day_tint := Color(0.81, 0.91, 1.0)
	if i == 1:
		day_tint = (f["sky"] as Color).lightened(0.4)
	dome.set("atm_day_tint", day_tint)
	dome.set("atm_horizon_light_tint", f["sun"])
	dome.set("atm_night_tint", (f["sky"] as Color).lightened(0.15))
	dome.set("ground_color", (f["sky"] as Color).lightened(0.15))
	dome.set("sun_azimuth", deg_to_rad(LIGHT_AZIMUTH))
	dome.set("sun_altitude", deg_to_rad(SUN_ZENITH[i]))
	dome.set("moon_azimuth", deg_to_rad(LIGHT_AZIMUTH))
	dome.set("moon_altitude", deg_to_rad(MOON_ZENITH))

	var day_light: DirectionalLight3D = sky3d.get("sun")
	var night_light: DirectionalLight3D = sky3d.get("moon")
	sun = night_light if night else day_light
	var off: DirectionalLight3D = day_light if night else night_light
	off.visible = false
	sun.visible = true
	sun.light_color = f["sun"]
	sun.light_energy = SUN_ENERGY   # under 1.0 keeps the lit side off the clipping point
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5   # soft edges on the low sun's long shadows
	# One shadow pass (not four cascades) out to 48 m. The old 120 m four-cascade
	# setup drew every shadow caster four times each frame, the biggest phone cost.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 48.0
	if _shaft_mat != null:
		_shaft_mat.set_shader_parameter("color", f["sun"])
		_shaft_mat.set_shader_parameter("fall", -sun.global_transform.basis.z)

var _sea_mat: ShaderMaterial = null

# Same water as the pond (PS1.sea), reflection included (pond_mirror.gd).
func _add_sea() -> void:
	var sea := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	sea.mesh = pm
	_sea_mat = PS1.sea(Color("436e8a"))
	sea.material_override = _sea_mat
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position.y = -4.0
	sea.layers = 4   # left out of the reflection
	add_child(sea)

# --- Builders ----------------------------------------------------------------

const PS1 := preload("res://ps1.gd")
const SKY3D := preload("res://addons/sky_3d/src/Sky3D.gd")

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
	mesh.radial_segments = 8
	mesh.rings = 1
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
