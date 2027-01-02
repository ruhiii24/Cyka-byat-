extends Node3D
# Island built with the Terrain3D addon, laid out as one trail from south to north:
# a beach where she starts, a forest stretch, a pond crossed on stepping stones, a climb
# and a flat arena on top of the cliff for the gate and the guardian.
# The land is one 256 m region made at runtime.

const REGION := 256
const HALF := 128.0
const TEX := 128

const GRASS := Color("56663c")
const DIRT := Color("7a5a40")
const STONE := Color("6f7488")

const SEA_FLOOR := -9.0

# The trail, as (x, height, z). floor.gdshader paints the same points on the ground: keep them in step.
const TRAIL: Array[Vector3] = [
	Vector3(0.0, 0.5, 48.0),    # beach
	Vector3(-6.0, 0.5, 36.0),
	Vector3(8.0, 0.5, 24.0),    # forest
	Vector3(-4.0, 0.5, 12.0),
	Vector3(0.0, 0.5, 2.0),     # pond, south shore
	Vector3(0.0, 0.5, -18.0),   # pond, north shore
	Vector3(14.0, 2.5, -25.0),  # climb
	Vector3(22.0, 4.5, -35.0),
	Vector3(12.0, 7.0, -44.0),
	Vector3(0.0, 9.0, -50.0),   # arena
	Vector3(0.0, 9.0, -60.0),
]
const TRAIL_HALF := 2.2
const TRAIL_BLEND := 3.5

const BEACH_C := Vector2(0.0, 50.0)
const BEACH_R := 9.0
const BEACH_SOFT := 5.0
const ARENA_C := Vector2(0.0, -59.0)
const ARENA_R := 12.0
const ARENA_SOFT := 2.0
const ARENA_H := 9.0

const POND_C := Vector2(0.0, -8.0)
const POND_R := 5.0
const POND_SOFT := 4.5
const POND_FLOOR := -1.4

var terrain: Terrain3D = null
var focus: Node3D = null
var _roll := FastNoiseLite.new()
var _rock := FastNoiseLite.new()


func build() -> void:
	_roll.seed = 11
	_roll.frequency = 1.0
	_rock.seed = 23
	_rock.frequency = 1.0
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.free_editor_textures = false
	terrain.region_size = Terrain3D.SIZE_256
	# Four clipmap rings reach about 380 m, more than the 256 m region needs.
	# The default of seven adds outer rings that only waste draw calls.
	terrain.mesh_lods = 4
	# A stand-in target until main.gd hands over the player, so Terrain3D has
	# something to centre on from its first frame.
	focus = Node3D.new()
	focus.name = "TerrainFocus"
	focus.position = Vector3(0.0, 1.0, 4.0)
	add_child(focus)
	add_child(terrain)
	terrain.clipmap_target = focus
	terrain.collision_target = focus
	# Terrain3D creates its data object one frame after it enters the tree.
	await get_tree().process_frame
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.material.auto_shader_enabled = false
	# Flat #2C3424 floor colour, as asked; see floor.gdshader.
	terrain.material.shader_override = preload("res://floor.gdshader")
	terrain.material.shader_override_enabled = true
	terrain.assets.set_texture_asset(0, _make_texture(GRASS, 1.8, 0.07, 41))
	terrain.assets.set_texture_asset(1, _make_texture(DIRT, 2.2, 0.09, 52))
	terrain.assets.set_texture_asset(2, _make_texture(STONE, 2.6, 0.08, 63))
	var hmap := _make_height_map()
	var cmap := _make_control_map(hmap)
	terrain.data.import_images([hmap, cmap, null], Vector3(-HALF, 0.0, -HALF), 0.0, 1.0)
	terrain.collision.mode = Terrain3DCollision.DYNAMIC_GAME


func focus_on(node: Node3D) -> void:
	terrain.clipmap_target = node
	terrain.collision_target = node
	if focus != null:
		focus.queue_free()
		focus = null


func height(x: float, z: float) -> float:
	if terrain != null and terrain.data != null:
		return terrain.data.get_height(Vector3(x, 0.0, z))
	return _land_height(x, z)


func slope(x: float, z: float) -> float:
	var d := 0.75
	var dx := (height(x + d, z) - height(x - d, z)) / (2.0 * d)
	var dz := (height(x, z + d) - height(x, z - d)) / (2.0 * d)
	return sqrt(dx * dx + dz * dz)


# --- Land shape ---------------------------------------------------------------

func _land_height(x: float, z: float) -> float:
	var h := 0.5 + 0.22 * _roll.get_noise_2d(x * 0.045 + 37.0, z * 0.045 - 19.0)
	h += _cliff_height(x, z)
	h = _flatten(h, x, z, ARENA_C, ARENA_R, ARENA_SOFT, ARENA_H)
	h = _trail_carve(h, x, z)
	h = _flatten(h, x, z, BEACH_C, BEACH_R, BEACH_SOFT, 0.5)
	h = _pond_carve(h, x, z)
	return _island_falloff(h, x, z)


# The raised north end of the island: flat on top with steep faces, so the trail is the way up.
func _cliff_height(x: float, z: float) -> float:
	var out := Vector2(maxf(absf(x) - 30.0, 0.0), maxf(z + 42.0, 0.0)).length()
	if out >= 5.0:
		return 0.0
	var bump := 0.7 * _rock.get_noise_2d(x * 0.11 + 5.0, z * 0.11 + 9.0)
	return (8.5 + bump) * (1.0 - smoothstep(0.0, 5.0, out))


# Nearest point of the trail on the map: x = how far away, y = the trail's height there.
func _trail_near(x: float, z: float) -> Vector2:
	var p := Vector2(x, z)
	var best := INF
	var by := 0.0
	for i in TRAIL.size() - 1:
		var a: Vector3 = TRAIL[i]
		var b: Vector3 = TRAIL[i + 1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf((p - Vector2(a.x, a.z)).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := p.distance_squared_to(Vector2(a.x, a.z) + ab * t)
		if d < best:
			best = d
			by = lerpf(a.y, b.y, t)
	return Vector2(sqrt(best), by)


func trail_distance(x: float, z: float) -> float:
	return _trail_near(x, z).x


func _trail_carve(h: float, x: float, z: float) -> float:
	var near := _trail_near(x, z)
	if near.x >= TRAIL_HALF + TRAIL_BLEND:
		return h
	return lerpf(h, near.y, 1.0 - smoothstep(TRAIL_HALF, TRAIL_HALF + TRAIL_BLEND, near.x))


func _flatten(h: float, x: float, z: float, c: Vector2, r: float, soft: float, target: float) -> float:
	var d := Vector2(x - c.x, z - c.y).length()
	if d >= r + soft:
		return h
	return lerpf(h, target, 1.0 - smoothstep(r, r + soft, d))


func _pond_carve(h: float, x: float, z: float) -> float:
	var d := Vector2(x - POND_C.x, z - POND_C.y).length()
	if d >= POND_R + POND_SOFT:
		return h
	return lerpf(h, POND_FLOOR, 1.0 - smoothstep(POND_R, POND_R + POND_SOFT, d))


func _island_falloff(h: float, x: float, z: float) -> float:
	var dx := x / 92.0
	var dz := (z + 10.0) / 88.0
	var a := atan2(dz, dx)
	var edge := 1.0 + 0.06 * sin(a * 3.0) + 0.04 * sin(a * 5.0 + 1.3)
	var r := sqrt(dx * dx + dz * dz) / edge
	if r <= 0.80:
		return h
	return lerpf(h, SEA_FLOOR, smoothstep(0.80, 1.04, r))


# --- Maps and textures --------------------------------------------------------

func _make_height_map() -> Image:
	var img := Image.create_empty(REGION, REGION, false, Image.FORMAT_RF)
	for y in REGION:
		for x in REGION:
			img.set_pixel(x, y, Color(_land_height(float(x) - HALF, float(y) - HALF), 0.0, 0.0, 1.0))
	return img


func _make_control_map(himg: Image) -> Image:
	# Painted by hand (auto bit off) so the colours stay under our control:
	# base 0 = grass, overlay 1 = dirt, overlay 2 = stone on the highest cliffs.
	var img := Image.create_empty(REGION, REGION, false, Image.FORMAT_RF)
	for y in REGION:
		for x in REGION:
			var h := himg.get_pixel(x, y).r
			var xm := mini(x + 1, REGION - 1)
			var xp := maxi(x - 1, 0)
			var ym := mini(y + 1, REGION - 1)
			var yp := maxi(y - 1, 0)
			var dx := (himg.get_pixel(xm, y).r - himg.get_pixel(xp, y).r) / float(xm - xp)
			var dz := (himg.get_pixel(x, ym).r - himg.get_pixel(x, yp).r) / float(ym - yp)
			var s := sqrt(dx * dx + dz * dz)
			var over := 1
			var blend := maxf(1.0 - smoothstep(-0.8, 0.2, h), smoothstep(0.42, 0.8, s))
			if s > 1.15 and h > 6.0:
				over = 2
				blend = maxf(blend, smoothstep(1.15, 1.7, s))
			var bits := Terrain3DUtil.enc_base(0) | Terrain3DUtil.enc_overlay(over) | Terrain3DUtil.enc_blend(int(round(blend * 255.0)))
			img.set_pixel(x, y, Color(Terrain3DUtil.as_float(bits), 0.0, 0.0, 1.0))
	return img


func _make_texture(color: Color, radius: float, uv: float, seed_val: int) -> Terrain3DTextureAsset:
	var alb := Image.create_empty(TEX, TEX, false, Image.FORMAT_RGBA8)
	var nrm := Image.create_empty(TEX, TEX, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.fractal_octaves = 3
	var dark := color.darkened(0.14)
	var light := color.lightened(0.10)
	for y in TEX:
		for x in TEX:
			var n := _torus_noise(noise, x, y, radius)
			var t := clampf(n * 0.5 + 0.5, 0.0, 1.0)
			alb.set_pixel(x, y, Color(lerpf(dark.r, light.r, t), lerpf(dark.g, light.g, t), lerpf(dark.b, light.b, t), t))
			# Wrapped finite differences give a seamless normal map.
			var nx := _torus_noise(noise, x + 1, y, radius) - n
			var ny := _torus_noise(noise, x, y + 1, radius) - n
			var v := Vector3(-nx * 18.0, -ny * 18.0, 1.0).normalized()
			nrm.set_pixel(x, y, Color(v.x * 0.5 + 0.5, v.y * 0.5 + 0.5, v.z * 0.5 + 0.5, 0.9))
	alb.generate_mipmaps()
	nrm.generate_mipmaps()
	var ta := Terrain3DTextureAsset.new()
	ta.albedo_texture = ImageTexture.create_from_image(alb)
	ta.normal_texture = ImageTexture.create_from_image(nrm)
	ta.uv_scale = uv
	return ta


func _torus_noise(noise: FastNoiseLite, x: int, y: int, radius: float) -> float:
	# Sample 3D noise around a torus so the texture tiles on both axes.
	var u := float(posmod(x, TEX)) / float(TEX) * TAU
	var v := float(posmod(y, TEX)) / float(TEX) * TAU
	var rr := radius * 0.5
	return noise.get_noise_3d((radius + rr * cos(v)) * cos(u), (radius + rr * cos(v)) * sin(u), rr * sin(v))
