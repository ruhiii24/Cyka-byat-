// What: Turns any 2D sprite into a crisp pure-white silhouette when hit, then fades smoothly back to normal colors.

// Why: Regular modulate can only multiply colors (so a black outline stays black and dark colors barely brighten).
//A tiny shader can blend dark pixels all the way to pure bright white—just like Hollow Knight or Celeste!

// Drawback: Temporarily replaces the sprite's material while flashing (our GodFeelStateVault saves the sprite's original material
// and puts it right back afterward).

shader_type canvas_item;

uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	vec3 mixed_rgb = mix(tex.rgb, flash_color.rgb, clamp(flash_amount, 0.0, 1.0));
	COLOR = vec4(mixed_rgb, tex.a);
}