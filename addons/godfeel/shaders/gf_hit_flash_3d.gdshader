// # Pure white overlay flash sender for MeshInstance3dWhat:
// Paints a clean white hit-flash over any 3D mesh (MeshInstance3D, CSGShape3D) without breaking its textures or lighting!

// Why: Instead of ripping off the 3D model's existing material,
//Godot 4 gives every 3D mesh a built-in material_overlay slot—like slipping a glowing transparent raincoat over the character for 0.1 seconds
//and taking it right off!

// Drawback: Adds one brief extra draw pass for that single enemy only during the 0.1s flash.

shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;

uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = flash_color.rgb;
	ALPHA = clamp(flash_color.a * flash_amount, 0.0, 1.0);
}