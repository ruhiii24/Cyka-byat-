// # Render-agnostic (Forward+Mobile/Compat) post-FX shaderWhat: Draws two full-screen effects on one tiny overlay: a damage vignette (red edges around the screen when you get hurt)
// and chromatic aberration (splitting red/green/blue colors slightly on a huge explosion).
// Why: Works across all 3 Godot renderers (Forward+, Mobile, and Compatibility—including Web games!), and stays completely invisible when unused (0.0 ms idle cost).
// How: If chromatic aberration is turned off (<= 0.001), it skips reading the screen texture completely so low-end phones don't waste battery!
// Drawback: Full-screen shaders cost a tiny bit of GPU fill-rate while actively playing, which is why our manager automatically turns the overlay visible = false the instant the pulse finishes.

shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform vec4 vignette_color : source_color = vec4(0.85, 0.05, 0.05, 0.65);
uniform float vignette_intensity : hint_range(0.0, 2.0) = 0.0;
uniform float chromatic_intensity : hint_range(0.0, 3.0) = 0.0;

void fragment() {
	vec4 out_color = vec4(0.0);
	if (chromatic_intensity > 0.001) {
		vec2 shift = (SCREEN_UV - vec2(0.5)) * chromatic_intensity * 0.015;
		float r = texture(screen_texture, SCREEN_UV + shift).r;
		float g = texture(screen_texture, SCREEN_UV).g;
		float b = texture(screen_texture, SCREEN_UV - shift).b;
		out_color = vec4(r, g, b, 1.0);
	}
	if (vignette_intensity > 0.001) {
		float dist = distance(UV, vec2(0.5)) * 1.4142;
		float edge = smoothstep(0.45, 1.05, dist) * clamp(vignette_intensity, 0.0, 2.0);
		float vig_alpha = clamp(edge * vignette_color.a, 0.0, 1.0);
		if (out_color.a > 0.001) {
			out_color.rgb = mix(out_color.rgb, vignette_color.rgb, vig_alpha);
		} else {
			out_color = vec4(vignette_color.rgb, vig_alpha);
		}
	}
	COLOR = out_color;
}