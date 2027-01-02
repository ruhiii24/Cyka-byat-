# What: The Swiss Army Knife effect—animates any number, Vector2, Vector3, or Color on any Godot
# node (like a PointLight2D’s energy,
# a ProgressBar’s value, or a custom shader uniform)!

# Why: Designers shouldn't have to write a brand-new script just to flash a lantern's brightness
# or pulse a custom shader glow.

# Smart Godot 4.7 Strict-Typing Trick: Godot does NOT allow @export var target_value: Variant
# directly in the Inspector.
# So we give you a clean ValueType dropdown (FLOAT, VECTOR2, VECTOR3, COLOR) with real Inspector
# sliders and color pickers—100% strictly typed, zero warnings!

@tool
class_name GFPropertyTween
extends GodFeelFeedback
## Animates any exported node property or ShaderMaterial uniform safely.

enum ValueType {
	FLOAT,
	VECTOR2,
	VECTOR3,
	COLOR,
}

## Name of the node property (e.g., "energy", "modulate") or shader uniform.
@export var property_name: StringName = &""
## When true, animates a shader uniform on the target's ShaderMaterial instead.
@export var is_shader_parameter: bool = false
## Data type of the animated property (provides typed Inspector controls).
@export var value_type: ValueType = ValueType.FLOAT
## Target value used when `value_type == FLOAT`.
@export var float_target: float = 1.0
## Target value used when `value_type == VECTOR2`.
@export var vector2_target: Vector2 = Vector2.ONE
## Target value used when `value_type == VECTOR3`.
@export var vector3_target: Vector3 = Vector3.ONE
## Target value used when `value_type == COLOR`.
@export var color_target: Color = Color.WHITE
## Total animation duration in seconds (split into out + return if returning).
@export_range(0.01, 10.0, 0.01, "or_greater") var duration: float = 0.25
## When true, animates to the target value and cleanly returns to baseline.
@export var return_to_baseline: bool = true
## Transition curve used for the tween.
@export var transition_type: Tween.TransitionType = Tween.TRANS_QUAD
## Easing direction used for the tween.
@export var ease_type: Tween.EaseType = Tween.EASE_OUT
## Optional custom curve (0..1 -> blend weight from baseline to target).
@export var custom_curve: Curve = null


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	if property_name == &"" or context.vault == null:
		return 0.0
	var target: Node = context.resolve_target(target_path)
	if not is_instance_valid(target):
		return 0.0
	var host: Node = context.get_tween_host(target)
	if host == null:
		return 0.0

	var safe_dur: float = maxf(duration, 0.01)
	var dest: Variant = _get_typed_target()
	if is_shader_parameter:
		return _run_shader_tween(target, dest, safe_dur, host, context.vault)
	return _run_property_tween(target, dest, safe_dur, host, context.vault)


func _run_property_tween(
	target: Node,
	dest: Variant,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> float:
	var current: Variant = target.get(property_name)
	if current == null:
		return 0.0

	var chan: StringName = StringName("prop:%s" % String(property_name))
	var baseline: Variant = vault.begin_channel(
		target,
		chan,
		current,
		func(v: Variant) -> void:
			if is_instance_valid(target):
				target.set(property_name, v)
	)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	vault.attach_tween(target, chan, tween)

	if custom_curve != null:
		tween.tween_method(
			func(t: float) -> void:
				if is_instance_valid(target):
					var blended: Variant = _lerp_variant(baseline, dest, custom_curve.sample_baked(t))
					target.set(property_name, blended),
			0.0,
			1.0,
			safe_dur
		)
	elif return_to_baseline:
		var half: float = safe_dur * 0.5
		tween.tween_property(target, NodePath(String(property_name)), dest, half).set_trans(
			transition_type
		).set_ease(ease_type)
		tween.tween_property(target, NodePath(String(property_name)), baseline, half).set_trans(
			transition_type
		).set_ease(ease_type)
	else:
		tween.tween_property(target, NodePath(String(property_name)), dest, safe_dur).set_trans(
			transition_type
		).set_ease(ease_type)

	tween.tween_callback(func() -> void: vault.complete_channel(target, chan, return_to_baseline))
	return safe_dur


func _run_shader_tween(
	target: Node,
	dest: Variant,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> float:
	var mat: ShaderMaterial = _extract_shader_material(target)
	if mat == null:
		return 0.0

	var current: Variant = mat.get_shader_parameter(property_name)
	var chan: StringName = StringName("shader:%s" % String(property_name))
	var baseline: Variant = vault.begin_channel(
		target,
		chan,
		current,
		func(v: Variant) -> void:
			if is_instance_valid(mat):
				mat.set_shader_parameter(property_name, v)
	)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	vault.attach_tween(target, chan, tween)

	var setter: Callable = func(t: float) -> void:
		if not is_instance_valid(mat):
			return
		var w: float = custom_curve.sample_baked(t) if custom_curve != null else t
		if custom_curve == null and return_to_baseline:
			w = t * 2.0 if t <= 0.5 else (1.0 - t) * 2.0
		mat.set_shader_parameter(property_name, _lerp_variant(baseline, dest, w))

	tween.tween_method(setter, 0.0, 1.0, safe_dur).set_trans(transition_type).set_ease(ease_type)
	tween.tween_callback(func() -> void: vault.complete_channel(target, chan, return_to_baseline))
	return safe_dur


func _extract_shader_material(target: Node) -> ShaderMaterial:
	if target is CanvasItem:
		var item: CanvasItem = target as CanvasItem
		if item.material is ShaderMaterial:
			return item.material as ShaderMaterial
	if target is GeometryInstance3D:
		var geom: GeometryInstance3D = target as GeometryInstance3D
		if geom.material_override is ShaderMaterial:
			return geom.material_override as ShaderMaterial
		if geom.material_overlay is ShaderMaterial:
			return geom.material_overlay as ShaderMaterial
	return null


func _get_typed_target() -> Variant:
	match value_type:
		ValueType.FLOAT:
			return float_target
		ValueType.VECTOR2:
			return vector2_target
		ValueType.VECTOR3:
			return vector3_target
		ValueType.COLOR:
			return color_target
	return float_target


func _lerp_variant(from_val: Variant, to_val: Variant, weight: float) -> Variant:
	if from_val is float and to_val is float:
		@warning_ignore("unsafe_cast")
		return lerpf(from_val as float, to_val as float, weight)
	if from_val is Vector2 and to_val is Vector2:
		@warning_ignore("unsafe_cast")
		return (from_val as Vector2).lerp(to_val as Vector2, weight)
	if from_val is Vector3 and to_val is Vector3:
		@warning_ignore("unsafe_cast")
		return (from_val as Vector3).lerp(to_val as Vector3, weight)
	if from_val is Color and to_val is Color:
		@warning_ignore("unsafe_cast")
		return (from_val as Color).lerp(to_val as Color, weight)
	return to_val if weight >= 0.5 else from_val
