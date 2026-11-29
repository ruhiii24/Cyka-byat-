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
static var _glow_shader: Shader = null
static var _grain_tex: ImageTexture = null
static var _solid_cache: Dictionary = {}
static var _textured_cache: Dictionary = {}
static var _glow_cache: Dictionary = {}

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
