# What: Tilts or jolts a character, sword, card, or UI button by a few degrees when tapped or
# hit, then swings back cleanly.

# Why: Adds huge personality—especially with randomize_sign = true so consecutive hits tilt
# left, then right, then left instead of looking robotic!

@tool
class_name GFPunchRotation
extends GodFeelFeedback
## Impact tilt and rotational jolt for Node2D, Node3D, and Control nodes.

## Peak angular jolt in degrees.
@export_range(-180.0, 180.0, 0.5) var angle_degrees: float = 12.0
## Rotation axis used for Node3D targets (2D/UI always rotates around Z).
@export var axis_3d: Vector3 = Vector3.BACK
## Randomly flips the jolt direction (+/-) on each trigger for organic variety.
@export var randomize_sign: bool = true
## Auto-centers Control.pivot_offset so UI elements tilt around their center.
@export var auto_center_pivot: bool = true
## Total rotation punch duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.16
## Fraction of duration spent tilting outward (remainder springs back).
@export_range(0.05, 0.9, 0.05) var attack_ratio: float = 0.25


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	var target: Node = context.resolve_target(target_path)
	if not is_instance_valid(target) or context.vault == null:
		return 0.0
	var host: Node = context.get_tween_host(target)
	if host == null:
		return 0.0

	if target is Control and auto_center_pivot:
		var ctrl: Control = target as Control
		ctrl.pivot_offset = ctrl.size * 0.5

	var apply_fn: Callable = _make_step_callable(target)
	if not apply_fn.is_valid():
		return 0.0

	var eff: float = get_effective_intensity(context)
	var sign_mult: float = -1.0 if (randomize_sign and randf() < 0.5) else 1.0
	var rads: float = deg_to_rad(angle_degrees * eff * sign_mult)
	if is_zero_approx(rads):
		return 0.0

	var norm_axis: Vector3 = axis_3d.normalized() if axis_3d != Vector3.ZERO else Vector3.BACK
	var peak_rot: Vector3 = norm_axis * rads
	var safe_dur: float = maxf(duration, 0.01)

	context.vault.begin_delta_channel(target, &"rotation", apply_fn)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	context.vault.attach_delta_tween(target, &"rotation", tween)

	var attack: float = safe_dur * attack_ratio
	var release: float = safe_dur * (1.0 - attack_ratio)
	tween.tween_method(
		func(v: Vector3) -> void: context.vault.update_delta_channel(target, &"rotation", v),
		Vector3.ZERO,
		peak_rot,
		attack
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(
		func(v: Vector3) -> void: context.vault.update_delta_channel(target, &"rotation", v),
		peak_rot,
		Vector3.ZERO,
		release
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(
		func() -> void: context.vault.complete_delta_channel(target, &"rotation")
	)
	return safe_dur


func _make_step_callable(target: Node) -> Callable:
	if target is Node2D:
		var n2d: Node2D = target as Node2D
		return func(step: Vector3) -> void:
			if is_instance_valid(n2d):
				n2d.rotation += step.z
	if target is Control:
		var ctrl: Control = target as Control
		return func(step: Vector3) -> void:
			if is_instance_valid(ctrl):
				ctrl.rotation += step.z
	if target is Node3D:
		var n3d: Node3D = target as Node3D
		return func(step: Vector3) -> void:
			if is_instance_valid(n3d):
				n3d.rotation += step
	return Callable()
