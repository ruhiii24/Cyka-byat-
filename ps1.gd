extends Node
# --- PS1 look (1998) -----------------------------------------------------------
# The one place the game's surface look lives. Every model asks this for its
# material, so the whole cast changes style together instead of file by file.
#
# Five things make a PS1 frame recognisable, all faked here:
#   * vertex snapping   - vertices are rounded onto a coarse screen grid, so edges
#     wobble and breathe the way they did when the console had no sub-pixel
#     precision. That is the POSITION override in vertex().
#   * flat shading      - the normal is rebuilt per triangle from screen-space
#     derivatives, so each polygon is one flat facet, never a smooth gradient.
#   * banded lighting   - N.L is quantised to a few steps in light(), giving the
#     hard stepped shading of the era.
#   * pixel textures    - a 16x16 grain, sampled nearest and tiled in world space,
#     so detail is chunky and never filtered smooth.
#   * affine warping    - UVs are multiplied by w in the vertex shader and divided
#     back out per pixel. Godot interpolates perspective-correct, so the round trip
#     cancels the correction and the texture slides across each triangle: the
#     classic 1998 "the floor swims while you walk" artefact.
#
# On top of that, colours are cut to 5 bits per channel on the CPU, like the
# console's 15-bit framebuffer. This is a library, never instanced: only its
# static funcs are used.

const SNAP_GRID := 150.0      # lines in the snap grid; lower = wobblier vertices
const LIGHT_BANDS := 4.0      # shading steps between full light and shadow
const TEX_SCALE := 0.45       # grain tiles per metre - chunky, readable blocks
const TEX_AMOUNT := 0.42      # how far the grain pushes the base colour around
const TEX_SIZE := 16          # 16x16 is plenty: PS1 textures were this small

# Character tuning, kept here so the whole cast can be lifted together if one is still too dark.
# These four numbers are picked against the island's real light, not by eye. main.gd gives the sun
# energy 0.78 and ambient_light_energy 0.22, so out of the shader the sun delivers about 0.20 of
# albedo (LIGHT_COLOR is colour * energy, then / PI) and ambient about 0.08. A clipped-to-black
# kimono atlas has albedo around 0.01, which is why it read as a hole rather than cloth.
#   lift 0.07     raises that near-black albedo to ~0.08 so folds can be lit at all
#   sun_gain 1.8  makes her catch the sun harder than the terrain (0.36 vs 0.20 of albedo)
#   wrap 0.20     only 1/6 of the sun survives on faces turned away, so she keeps a shadow side
#   fill 0.10     her own colour unlit - an eighth of the lit value, not the third it was
# Result: ~0.53 of albedo facing the sun, ~0.24 on the silhouette, a little under 2.2 : 1. Enough
# step to read as a 3D body, too little to glow or to flatten her into a decal.
const CHAR_BANDS := 3.0       # soft toon steps on the body
const CHAR_FILL := 0.10       # unlit share of her own colour
const CHAR_RIM := 0.05        # edge light (only a hint: a strong rim read as a blue aura)
const CHAR_BAND_MIX := 0.50   # how much of the toon step survives against the smooth gradient
const CHAR_WRAP := 0.20       # share of the sun that reaches the shadow side
const CHAR_SUN_GAIN := 1.8    # how much harder she catches the sun than the terrain
const CHAR_BRIGHTNESS := 1.05
const CHAR_LIFT := 0.07

const _SOLID := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_disabled;

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float snap_grid = 150.0;
uniform float light_bands = 4.0;
uniform sampler2D pixel_tex : filter_nearest, repeat_enable;
uniform float tex_scale = 0.45;
uniform float tex_amount = 0.42;

varying vec2 uv_affine;
varying float w_affine;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.0001) {
		vec2 ndc = clip.xy / clip.w;
		clip.xy = (floor(ndc * snap_grid + 0.5) / snap_grid) * clip.w;
	}
	POSITION = clip;

	// World-space UVs keep the grain the same size on a grass blade and a cliff
	// face, and the * w here is what turns interpolating it into affine warping.
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = vec2(wp.x + wp.z, wp.y + wp.z) * tex_scale;
	uv_affine = uv * clip.w;
	w_affine = clip.w;
}

void fragment() {
	vec3 flat_n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(flat_n, NORMAL) < 0.0) {
		flat_n = -flat_n;
	}
	NORMAL = flat_n;

	vec2 uv = uv_affine / max(abs(w_affine), 0.0001);
	float grain = texture(pixel_tex, uv).r;
	ALBEDO = albedo.rgb * (1.0 + (grain - 0.5) * tex_amount);
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	ndl = floor(ndl * light_bands + 0.5) / light_bands;
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
}
"""

# Subsurface scattering, the cheap way: a warm glow when she looks toward the sun through a
# canopy, strongest at its thin edges. Not cut by ATTENUATION, because the side facing her is in
# the canopy's own shadow exactly when the light should be coming through.
const _THROUGH_LEAVES := """DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
	float toward_sun = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 3.0);
	float thin_edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	DIFFUSE_LIGHT += toward_sun * (0.35 + thin_edge) * 4.0 * vec3(1.0, 0.9, 0.45) * LIGHT_COLOR / PI;"""

const _LEAF_NOISE := """varying vec3 leaf_pos;

float leaf_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float leaf_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(leaf_hash(i), leaf_hash(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(leaf_hash(i + vec3(0.0, 1.0, 0.0)), leaf_hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
			mix(mix(leaf_hash(i + vec3(0.0, 0.0, 1.0)), leaf_hash(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(leaf_hash(i + vec3(0.0, 1.0, 1.0)), leaf_hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
"""

const _CAUSTICS := """ROUGHNESS = 1.0;
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 p = world.xz * 2.2;
	p += vec2(sin(p.y * 0.7 + TIME) * 1.2, cos(p.x * 0.6 - TIME * 0.8) * 1.2);
	float net = clamp(1.0 - abs(sin(p.x) + sin(p.y)) * 1.6, 0.0, 1.0);
	net *= net * (1.0 - smoothstep(20.0, 40.0, length(VERTEX)));  // fades out far away, no shimmer
	vec3 shine = net * vec3(0.22, 0.32, 0.30);
	ALBEDO += shine;
	EMISSION = shine * 0.3;"""

const _TEXTURED := """
shader_type spatial;
// cull_disabled matters: the imported Rukia outfits are made of thin, single-sided planes
// (skirt pleats, frilled cuffs, hair cards). Culling their back faces makes whole pleats and
// fingers disappear, which reads as torn cloth.
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_disabled;

// For models that already carry a painted texture (the imported cat). Same snap, flat facets
// and light bands as _SOLID, but the albedo comes from the mesh's own UVs instead of world
// grain, so painted fur, eyes and whiskers stay where the artist put them.

uniform sampler2D tex : source_color, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float snap_grid = 150.0;
uniform float light_bands = 4.0;
uniform float warmth = 0.26;

varying vec2 uv_affine;
varying float w_affine;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.0001) {
		vec2 ndc = clip.xy / clip.w;
		clip.xy = (floor(ndc * snap_grid + 0.5) / snap_grid) * clip.w;
	}
	POSITION = clip;
	uv_affine = UV * clip.w;
	w_affine = clip.w;
}

void fragment() {
	vec3 flat_n = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(flat_n, NORMAL) < 0.0) {
		flat_n = -flat_n;
	}
	NORMAL = flat_n;

	vec2 uv = uv_affine / max(abs(w_affine), 0.0001);
	vec3 c = texture(tex, uv).rgb * tint.rgb;
	ALBEDO = c;
	// The island's shadow side is blue and very flat, which turned painted ginger grey.
	// A little of the albedo shines back out unlit, so she keeps her own colour in shade -
	// the same trick a 1998 game used to keep its hero readable.
	EMISSION = c * warmth;
	ROUGHNESS = 1.0;
}

void light() {
	float ndl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	ndl = floor(ndl * light_bands + 0.5) / light_bands;
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
}
"""

const _CHAR := """
shader_type spatial;
// Character material - the cast, not the island.
//
// The 1998 tricks earn their keep on cliffs and grass, but on a 1 m tall girl made of nearly black
// cloth they destroy her: snapped vertices make her boil, per-triangle flat shading wipes out every
// fold, nearest filtering turns a 2048 atlas into crawling blocks, and four light steps leave the
// shadow half of a black kimono as one dead shape. So the outfits keep the atlas, smooth normals
// and mip-mapped filtering, and get soft wrap lighting plus a rim - the way a 1998 game drew its
// hero: flat colours, but readable form and a bright edge against the background.
//
// cull_disabled stays: the outfits are built from thin single-sided planes (pleats, cuffs, hair
// cards) and culling them makes whole pieces vanish as she turns.
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float bands = 3.0;      // soft toon steps; 0.0 = smooth
uniform float band_mix = 0.50;  // how much of the step survives against the smooth gradient
uniform float fill = 0.10;      // unlit share: her colours in the blue shade
uniform float rim = 0.30;       // edge light, so a dark silhouette still separates from the grass
uniform vec3 rim_color = vec3(0.30, 0.30, 0.30);
uniform float wrap = 0.20;      // share of the sun that reaches a face turned away from it
uniform float sun_gain = 1.8;   // her response to the sun, brighter than the terrain's
uniform float brightness = 1.05;
uniform float lift = 0.07;      // added flat: opens the near-blacks of the painted cloth

void fragment() {
	vec3 c = texture(tex, UV).rgb * tint.rgb;
	c = clamp(c * brightness + vec3(lift), vec3(0.0), vec3(1.0));
	ALBEDO = c;

	// The island's shade is one flat blue. Giving back a share of her own albedo unlit keeps the
	// skin and the sash readable when she stands with her back to the sun.
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float edge = pow(1.0 - ndv, 3.0);
	EMISSION = c * fill + rim_color * edge * rim;
	ROUGHNESS = 1.0;
}

void light() {
	// Wrapped N.L: a face turned away still catches `wrap` of the sun, so the terminator sits
	// behind the limb instead of sawing her in half, but she keeps a shadow side.
	float ndl = clamp((dot(NORMAL, LIGHT) + wrap) / (1.0 + wrap), 0.0, 1.0);
	if (bands > 0.5) {
		float stepped = floor(ndl * bands + 0.5) / bands;
		ndl = mix(ndl, stepped, band_mix);
	}
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR * sun_gain / PI;
}
"""

const _GLOW := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

uniform vec4 albedo : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float snap_grid = 150.0;
uniform float energy = 1.6;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.0001) {
		vec2 ndc = clip.xy / clip.w;
		clip.xy = (floor(ndc * snap_grid + 0.5) / snap_grid) * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	// No bloom any more, so "glowing" means burned out towards white.
	ALBEDO = mix(albedo.rgb, vec3(1.0), clamp(energy - 1.0, 0.0, 1.0));
}
"""

static var _solid_shader: Shader = null
static var _textured_shader: Shader = null
static var _char_shader: Shader = null
static var _glow_shader: Shader = null
static var _grain_tex: ImageTexture = null
static var _solid_cache: Dictionary = {}
static var _textured_cache: Dictionary = {}
static var _char_cache: Dictionary = {}
static var _glow_cache: Dictionary = {}
static var _leaf_shader: Shader = null
static var _leaf_cache: Dictionary = {}
static var _gap_leaf_shader: Shader = null
static var _water_shader: Shader = null

static func _shader(glow: bool) -> Shader:
	if glow:
		if _glow_shader == null:
			_glow_shader = Shader.new()
			_glow_shader.code = _GLOW
		return _glow_shader
	if _solid_shader == null:
		_solid_shader = Shader.new()
		_solid_shader.code = _SOLID
	return _solid_shader

# Leaves: the island material plus sunlight coming through from behind.
static func leaf(c: Color, gaps := false) -> ShaderMaterial:
	var key := c.to_html() + ("+gaps" if gaps else "")
	if _leaf_cache.has(key):
		return _leaf_cache[key] as ShaderMaterial
	if _leaf_shader == null:
		_leaf_shader = Shader.new()
		_leaf_shader.code = _SOLID.replace("DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;", _THROUGH_LEAVES)
	if gaps and _gap_leaf_shader == null:
		# Gaps between the leaf clumps: both sides are drawn so the far side shows through them,
		# and the same holes cut the shadow, which dapples the ground.
		var code := _leaf_shader.code.replace("cull_back", "cull_disabled")
		code = code.replace("void vertex() {", _LEAF_NOISE + "\nvoid vertex() {\n\tleaf_pos = VERTEX + MODEL_MATRIX[3].xyz;")
		code = code.replace("void fragment() {", "void fragment() {\n\tif (leaf_noise(leaf_pos * 2.6) * 0.7 + leaf_noise(leaf_pos * 5.9) * 0.3 < 0.42) {\n\t\tdiscard;\n\t}")
		_gap_leaf_shader = Shader.new()
		_gap_leaf_shader.code = code
	var m := mat(c).duplicate() as ShaderMaterial
	m.shader = _gap_leaf_shader if gaps else _leaf_shader
	_leaf_cache[key] = m
	return m

# The pond: the island material with a moving net of caustic light drawn over it.
static func water(c: Color) -> ShaderMaterial:
	if _water_shader == null:
		_water_shader = Shader.new()
		_water_shader.code = _SOLID.replace("ROUGHNESS = 1.0;", _CAUSTICS)
	var m := mat(c).duplicate() as ShaderMaterial
	m.shader = _water_shader
	return m

static func _grain() -> ImageTexture:
	if _grain_tex != null:
		return _grain_tex
	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1998   # fixed grain: the world must not shimmer differently each run
	for y in TEX_SIZE:
		for x in TEX_SIZE:
			var v := clampf(0.5 + rng.randf_range(-0.3, 0.3), 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	_grain_tex = ImageTexture.create_from_image(img)
	return _grain_tex

static func _limited(c: Color) -> Color:
	# 5 bits per channel, like the 15-bit framebuffer the console rendered into.
	return Color(
		roundf(c.r * 31.0) / 31.0,
		roundf(c.g * 31.0) / 31.0,
		roundf(c.b * 31.0) / 31.0,
		c.a)

static func mat(c: Color) -> ShaderMaterial:
	var key := c.to_html()
	if _solid_cache.has(key):
		return _solid_cache[key] as ShaderMaterial
	var m := ShaderMaterial.new()
	m.shader = _shader(false)
	m.set_shader_parameter("albedo", _limited(c))
	m.set_shader_parameter("snap_grid", SNAP_GRID)
	m.set_shader_parameter("light_bands", LIGHT_BANDS)
	m.set_shader_parameter("pixel_tex", _grain())
	m.set_shader_parameter("tex_scale", TEX_SCALE)
	m.set_shader_parameter("tex_amount", TEX_AMOUNT)
	_solid_cache[key] = m
	return m

static func mat_textured(tex: Texture2D, tint := Color.WHITE) -> ShaderMaterial:
	# Keyed by texture, because a model's painted atlas is what makes its look unique.
	var key := "%d@%s" % [tex.get_instance_id(), tint.to_html()]
	if _textured_cache.has(key):
		return _textured_cache[key] as ShaderMaterial
	if _textured_shader == null:
		_textured_shader = Shader.new()
		_textured_shader.code = _TEXTURED
	var m := ShaderMaterial.new()
	m.shader = _textured_shader
	m.set_shader_parameter("tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("snap_grid", SNAP_GRID)
	m.set_shader_parameter("light_bands", LIGHT_BANDS)
	_textured_cache[key] = m
	return m

static func char_mat(tex: Texture2D, tint := Color.WHITE) -> ShaderMaterial:
	# The playable cast's material: painted atlas at full resolution, smooth shading, rim lit.
	var key := "%d@%s" % [tex.get_instance_id(), tint.to_html()]
	if _char_cache.has(key):
		return _char_cache[key] as ShaderMaterial
	if _char_shader == null:
		_char_shader = Shader.new()
		_char_shader.code = _CHAR
	var m := ShaderMaterial.new()
	m.shader = _char_shader
	m.set_shader_parameter("tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("bands", CHAR_BANDS)
	m.set_shader_parameter("band_mix", CHAR_BAND_MIX)
	m.set_shader_parameter("fill", CHAR_FILL)
	m.set_shader_parameter("rim", CHAR_RIM)
	m.set_shader_parameter("wrap", CHAR_WRAP)
	m.set_shader_parameter("sun_gain", CHAR_SUN_GAIN)
	m.set_shader_parameter("brightness", CHAR_BRIGHTNESS)
	m.set_shader_parameter("lift", CHAR_LIFT)
	_char_cache[key] = m
	return m

static func glow(c: Color, energy := 1.6) -> ShaderMaterial:
	var key := "%s@%.2f" % [c.to_html(), energy]
	if _glow_cache.has(key):
		return _glow_cache[key] as ShaderMaterial
	var m := ShaderMaterial.new()
	m.shader = _shader(true)
	m.set_shader_parameter("albedo", _limited(c))
	m.set_shader_parameter("snap_grid", SNAP_GRID)
	m.set_shader_parameter("energy", energy)
	_glow_cache[key] = m
	return m

static func set_energy(m: ShaderMaterial, energy: float) -> void:
	# Same call the old StandardMaterial3D made with emission_energy_multiplier,
	# so flashing eyes and charging attacks keep working.
	if m != null:
		m.set_shader_parameter("energy", energy)
