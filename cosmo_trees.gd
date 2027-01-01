extends Object
# The forest's trees, made with the Cosmo Tree Gen addon (MIT, see addons/cosmo_tree_gen).
# A few ash trees are grown once when the game starts, then every spot in the forest reuses them.
# Each has three detail levels so a phone only draws the full one close to her.

const Gen := preload("res://addons/cosmo_tree_gen/core/cosmo_tree_gen.gd")
const PRESET := "res://addons/cosmo_tree_gen/presets/ash.tres"
const SEEDS := [42, 7, 1998]             # one tree shape per seed
const RANGES := [0.0, 18.0, 40.0, 0.0]   # metres where each detail level starts and ends, 0 = no end

static var _trees: Array = []

static func add(parent: Node3D, base: Vector3, size: float) -> void:
	if _trees.is_empty():
		_grow()
	var body := StaticBody3D.new()
	body.position = base
	var shape := CylinderShape3D.new()
	shape.radius = 0.3 * size
	shape.height = 3.0 * size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 1.5 * size
	body.add_child(col)
	var levels: Array = _trees[randi() % _trees.size()]
	var yaw := randf() * TAU
	for i in levels.size():
		var mi := MeshInstance3D.new()
		mi.mesh = levels[i]
		mi.scale = Vector3.ONE * size
		mi.rotation.y = yaw
		mi.visibility_range_begin = RANGES[i]
		mi.visibility_range_end = RANGES[i + 1]
		if i == 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
	parent.add_child(body)

static func _grow() -> void:
	for tree_seed in SEEDS:
		var gen := Gen.new()
		gen.apply_preset(load(PRESET))
		gen.noise_seed = tree_seed
		gen.flat_shading = true      # flat facets, like the rest of the island
		gen.generate_lod = true
		gen.generate()
		var levels: Array = []
		for lod in 3:
			levels.append(gen.get_meshes(lod)[0].mesh)
		_trees.append(levels)
		gen.free()
