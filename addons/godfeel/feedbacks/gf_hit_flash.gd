# What: Makes enemies, players, or UI cards blink bright white (or red!) when damaged, then fade
# cleanly back.

# Why: It’s the universal video-game language for "You landed a hit!"

# Smart Real-World Feature (affect_children):
# Most Godot devs put GodFeelPlayer on a CharacterBody2D or CharacterBody3D whose actual art is
# a child Sprite2D, AnimatedSprite2D, or MeshInstance3D.
# If affect_children is checked, GFHitFlash automatically finds those visual children and
# flashes them cleanly—and saves every single original color/material in GodFeelStateVault so
# spam-hitting never gets anything stuck white!

@tool
class_name GFHitFlash
extends GodFeelFeedback
## Instant damage blink or pure-white shader silhouette flash for 2D, 3D, and UI.

const SHADER_2D_PATH: String = "res://addons/godfeel/shaders/gf_hit_flash_2d.gdshader"
const SHADER_3D_PATH: String = "res://addons/godfeel/shaders/gf_hit_flash_3d.gdshader"

## Color of the flash (use HDR values like >1.0 for glow in modulate mode).
@export var flash_color: Color = Color(1.0, 1.0, 1.0, 1.0)
## Flash fade-out duration in seconds.
@export_range(0.01, 3.0, 0.01, "or_greater") var duration: float = 0.12
## Uses pure-white silhouette shader for 2D sprites instead of CanvasItem.modulate.
@export var use_shader: bool = true
## Automatically flashes child Sprite2D/AnimatedSprite2D/MeshInstance3D nodes if present.
@export var affect_children: bool = true


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	var target: Node = context.resolve_target(target_path)
	if not is_instance_valid(target) or context.vault == null:
		return 0.0
	var host: Node = context.get_tween_host(target)
	if host == null:
		return 0.0

	var visuals: Array[Node] = _collect_visual_nodes(target)
	if visuals.is_empty():
		return 0.0

	var safe_dur: float = maxf(duration, 0.01)
	var peak: float = clampf(get_effective_intensity(context), 0.0, 1.0)
	if peak <= 0.0:
		return 0.0

	for vis: Node in visuals:
		if vis is GeometryInstance3D:
			_flash_3d(vis as GeometryInstance3D, peak, safe_dur, host, context.vault)
		elif vis is CanvasItem:
			var item: CanvasItem = vis as CanvasItem
			if use_shader and ResourceLoader.exists(SHADER_2D_PATH):
				_flash_2d_shader(item, peak, safe_dur, host, context.vault)
			else:
				_flash_2d_modulate(item, peak, safe_dur, host, context.vault)
	return safe_dur


func _collect_visual_nodes(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	if _is_direct_visual(root):
		found.append(root)
		return found
	if affect_children:
		_find_visual_descendants(root, found)
	if found.is_empty() and root is CanvasItem:
		found.append(root)
	return found


func _is_direct_visual(node: Node) -> bool:
	return (
		node is Sprite2D
		or node is AnimatedSprite2D
		or node is Polygon2D
		or node is GeometryInstance3D
	)


func _find_visual_descendants(parent: Node, out_list: Array[Node]) -> void:
	for child: Node in parent.get_children():
		if _is_direct_visual(child):
			out_list.append(child)
		elif child.get_child_count() > 0:
			_find_visual_descendants(child, out_list)


func _flash_2d_modulate(
	item: CanvasItem,
	peak: float,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var raw: Variant = vault.begin_channel(
		item,
		&"modulate",
		item.modulate,
		func(v: Variant) -> void:
			if is_instance_valid(item) and v is Color:
				@warning_ignore("unsafe_cast")
				item.modulate = v as Color
	)
	var base_col: Color = item.modulate
	if raw is Color:
		@warning_ignore("unsafe_cast")
		base_col = raw as Color
	var flash_hdr: Color = Color(
		maxf(flash_color.r * 2.5, 1.0),
		maxf(flash_color.g * 2.5, 1.0),
		maxf(flash_color.b * 2.5, 1.0),
		base_col.a
	)
	item.modulate = base_col.lerp(flash_hdr, peak)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	vault.attach_tween(item, &"modulate", tween)
	tween.tween_property(item, "modulate", base_col, safe_dur)
	tween.tween_callback(func() -> void: vault.complete_channel(item, &"modulate", true))


func _flash_2d_shader(
	item: CanvasItem,
	peak: float,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var loaded: Resource = load(SHADER_2D_PATH)
	if not (loaded is Shader):
		_flash_2d_modulate(item, peak, safe_dur, host, vault)
		return
	vault.begin_channel(
		item,
		&"hit_flash_mat_2d",
		item.material,
		func(v: Variant) -> void:
			if is_instance_valid(item):
				if v is Material:
					@warning_ignore("unsafe_cast")
					item.material = v as Material
				else:
					item.material = null
	)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = loaded as Shader
	mat.set_shader_parameter("flash_color", flash_color)
	mat.set_shader_parameter("flash_amount", peak)
	item.material = mat
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	vault.attach_tween(item, &"hit_flash_mat_2d", tween)
	tween.tween_method(
		func(val: float) -> void:
			if is_instance_valid(mat):
				mat.set_shader_parameter("flash_amount", val),
		peak,
		0.0,
		safe_dur
	)
	tween.tween_callback(func() -> void: vault.complete_channel(item, &"hit_flash_mat_2d", true))


func _flash_3d(
	geom: GeometryInstance3D,
	peak: float,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var loaded: Resource = load(SHADER_3D_PATH)
	if not (loaded is Shader):
		return
	vault.begin_channel(
		geom,
		&"hit_flash_overlay_3d",
		geom.material_overlay,
		func(v: Variant) -> void:
			if is_instance_valid(geom):
				if v is Material:
					@warning_ignore("unsafe_cast")
					geom.material_overlay = v as Material
				else:
					geom.material_overlay = null
	)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = loaded as Shader
	mat.set_shader_parameter("flash_color", flash_color)
	mat.set_shader_parameter("flash_amount", peak)
	geom.material_overlay = mat
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	vault.attach_tween(geom, &"hit_flash_overlay_3d", tween)
	tween.tween_method(
		func(val: float) -> void:
			if is_instance_valid(mat):
				mat.set_shader_parameter("flash_amount", val),
		peak,
		0.0,
		safe_dur
	)
	tween.tween_callback(
		func() -> void: vault.complete_channel(geom, &"hit_flash_overlay_3d", true)
	)
