extends Node3D
# Height ridge island built with the Terrain3D addon.
# The land is one 256 m region made at runtime: a low open shore, a stream in a
# gully crossed by a wooden bridge, a flat shelf, and a tall ridge along the back
# with a cliff face on the south side and a carved path up to a lookout.
# Flat clearings sit at the spawn, the shelf (chest and boss) and the lookout.
# Colours are the game palette: mossy green tops, brown dirt slopes and beaches,
# grey stone on the highest cliffs.

const REGION := 256
const HALF := 128.0
const TEX := 128

const GRASS := Color("56663c")
const DIRT := Color("7a5a40")
const STONE := Color("6f7488")

const SEA_FLOOR := -9.0

# Flat clearings (centre x/z, flat radius, soft blend width, height).
const SPAWN_C := Vector2(0.0, 4.0)
const SPAWN_R := 24.0
const SPAWN_SOFT := 9.0
const SPAWN_H := 0.45
const SHELF_C := Vector2(0.0, -42.0)
const SHELF_R := 12.0
const SHELF_SOFT := 8.0
const SHELF_H := 2.2
const LOOKOUT_C := Vector2(8.0, -63.0)
const LOOKOUT_R := 4.0
const LOOKOUT_SOFT := 2.0
const LOOKOUT_H := 15.2

# Trail from the shelf up the ridge. Points are (x, height, z).
const PATH: Array[Vector3] = [
	Vector3(10.0, 2.2, -44.0),
	Vector3(22.0, 2.0, -48.0),
	Vector3(29.0, 5.6, -53.0),
	Vector3(36.0, 9.6, -56.0),
	Vector3(32.0, 9.6, -58.0),
	Vector3(22.0, 11.6, -59.0),
	Vector3(16.0, 14.2, -60.7),
	Vector3(10.0, 15.2, -62.5),
	Vector3(8.0, 15.2, -63.0),
]
const PATH_HALF := 1.8
const PATH_BLEND := 2.6

const GULLY_Z := -24.0
const GULLY_W := 3.2
const GULLY_FLOOR := -2.0

const POND_C := Vector2(-38.0, 4.0)
const POND_R := 4.5
const POND_SOFT := 4.5
const POND_FLOOR := -1.8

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
	var h := 0.45 + 0.22 * _roll.get_noise_2d(x * 0.045 + 37.0, z * 0.045 - 19.0)
	h += _ridge_height(x, z)
	h = _path_carve(h, x, z)
	h = _flatten(h, x, z, SPAWN_C, SPAWN_R, SPAWN_SOFT, SPAWN_H)
	h = _flatten(h, x, z, SHELF_C, SHELF_R, SHELF_SOFT, SHELF_H)
	h = _flatten(h, x, z, LOOKOUT_C, LOOKOUT_R, LOOKOUT_SOFT, LOOKOUT_H)
	h = _gully_carve(h, x, z)
	h = _pond_carve(h, x, z)
	return _island_falloff(h, x, z)


func _ridge_height(x: float, z: float) -> float:
	var env := 1.0 - smoothstep(55.0, 82.0, absf(x))
	if env <= 0.0:
		return 0.0
	var crest_h := 16.0 * env * (0.92 + 0.14 * sin(x * 0.17 + 0.4))
	var zc := -62.0 + 3.0 * sin(x * 0.045)
	# The south face (toward the player) is short and steep like a cliff; the
	# north face is long and drops into the sea at the back of the island.
	var d := z - zc
	var w := 9.0 if d > 0.0 else 14.0
	var prof := exp(-(d / w) * (d / w))
	var g := clampf(crest_h * prof / 7.0, 0.0, 1.0)
	var bump := 0.9 * _rock.get_noise_2d(x * 0.11 + 5.0, z * 0.11 + 9.0) * g
	return crest_h * prof + bump


func _path_carve(h: float, x: float, z: float) -> float:
	if x < 4.0 or x > 42.0 or z < -72.0 or z > -40.0:
		return h
	# Use the single nearest point on the whole trail, so a bend never blends
	# against a far part of the trail with a different height.
	var p := Vector2(x, z)
	var best := INF
	var by := h
	for i in PATH.size() - 1:
		var a: Vector3 = PATH[i]
		var b: Vector3 = PATH[i + 1]
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var t := clampf((p - Vector2(a.x, a.z)).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var q := Vector2(a.x, a.z) + ab * t
		var d := p.distance_squared_to(q)
		if d < best:
			best = d
			by = lerpf(a.y, b.y, t)
	var dist := sqrt(best)
	if dist >= PATH_HALF + PATH_BLEND:
		return h
	return lerpf(h, by, 1.0 - smoothstep(PATH_HALF, PATH_HALF + PATH_BLEND, dist))


func _flatten(h: float, x: float, z: float, c: Vector2, r: float, soft: float, target: float) -> float:
	var d := Vector2(x - c.x, z - c.y).length()
	if d >= r + soft:
		return h
	return lerpf(h, target, 1.0 - smoothstep(r, r + soft, d))


func _gully_carve(h: float, x: float, z: float) -> float:
	var env := 1.0 - smoothstep(72.0, 86.0, absf(x))
	if env <= 0.0:
		return h
	var w := exp(-pow((z - GULLY_Z) / GULLY_W, 2.0)) * env
	return lerpf(h, GULLY_FLOOR, w)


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
	# The terrain is lit by the low sun (energy 0.78) and a small ambient, which
	# cuts its albedo to about half. Lift the palette colours so the floor reads
	# as moss green and not black on the phone screen.
	var base := color.lightened(0.36)
	var dark := base.darkened(0.12)
	var light := base.lightened(0.14)
	for y in TEX:
		for x in TEX:
			var n := _torus_noise(noise, x, y, radius)
			var t := clampf(n * 0.5 + 0.5, 0.0, 1.0)
			alb.set_pixel(x, y, Color(lerpf(dark.r, light.r, t), lerpf(dark.g, light.g, t), lerpf(dark.b, light.b, t), t))
			# Wrapped finite differences give a seamless normal map.
			var nx := _torus_noise(noise, x + 1, y, radius) - n
			var ny := _torus_noise(noise, x, y + 1, radius) - n
			var v := Vector3(-nx * 8.0, -ny * 8.0, 1.0).normalized()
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
