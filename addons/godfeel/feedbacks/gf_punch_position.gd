# What: Gives a snappy knockback kick or gun recoil jolt to any 2D, 3D, or UI node, then eases
# right back!

# Why: Supports directional hits—if a bullet hits an enemy from the left (play(1.0, Vector3.RIGHT)),
# the enemy jolts to the right!

# How: Uses our Delta Locker (begin_delta_channel) so if the enemy is running across the screen,
# they don't awkwardly teleport backward to where they were 0.15s ago!

@tool
class_name GFPunchPosition
extends GodFeelFeedback
## Directional knockback kick and recoil jolt with zero position drift.

## Default kick offset (XY used for 2D/UI in pixels, XYZ for 3D in meters).
@export var offset: Vector3 = Vector3(14.0, 0.0, 0.0)
## When true, uses `context.direction` (from `play()`) scaled by `direction_magnitude`.
@export var use_context_direction: bool = true
## Magnitude applied when `use_context_direction` is true and direction is non-zero.
@export_range(0.0, 500.0, 1.0, "or_greater") var direction_magnitude: float = 16.0
## Applies the offset in the target node's local rotated space instead of parent space.
@export var local_space: bool = false
## Total punch duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.15
## Fraction of duration spent kicking outward (remainder eases back).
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

	var apply_fn: Callable = _make_step_callable(target)
	if not apply_fn.is_valid():
		return 0.0

	var eff: float = get_effective_intensity(context)
	var kick: Vector3 = _compute_kick_vector(target, context.direction, eff)
	if kick == Vector3.ZERO:
		return 0.0

	var safe_dur: float = maxf(duration, 0.01)
	context.vault.begin_delta_channel(target, &"position", apply_fn)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	context.vault.attach_delta_tween(target, &"position", tween)

	var attack: float = safe_dur * attack_ratio
	var release: float = safe_dur * (1.0 - attack_ratio)
	tween.tween_method(
		func(v: Vector3) -> void: context.vault.update_delta_channel(target, &"position", v),
		Vector3.ZERO,
		kick,
		attack
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_method(
		func(v: Vector3) -> void: context.vault.update_delta_channel(target, &"position", v),
		kick,
		Vector3.ZERO,
		release
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_callback(
		func() -> void: context.vault.complete_delta_channel(target, &"position")
	)
	return safe_dur


func _compute_kick_vector(target: Node, dir: Vector3, eff: float) -> Vector3:
	var base_vec: Vector3 = offset
	if use_context_direction and dir.length_squared() > 0.0001:
		base_vec = dir.normalized() * direction_magnitude
	var scaled: Vector3 = base_vec * eff
	if not local_space:
		return scaled
	if target is Node2D:
		var n2d: Node2D = target as Node2D
		var rot2: Vector2 = Vector2(scaled.x, scaled.y).rotated(n2d.rotation)
		return Vector3(rot2.x, rot2.y, 0.0)
	if target is Node3D:
		var n3d: Node3D = target as Node3D
		return n3d.basis * scaled
	return scaled


func _make_step_callable(target: Node) -> Callable:
	if target is Node2D:
		var n2d: Node2D = target as Node2D
		return func(step: Vector3) -> void:
			if is_instance_valid(n2d):
				n2d.position += Vector2(step.x, step.y)
	if target is Control:
		var ctrl: Control = target as Control
		return func(step: Vector3) -> void:
			if is_instance_valid(ctrl):
				ctrl.position += Vector2(step.x, step.y)
	if target is Node3D:
		var n3d: Node3D = target as Node3D
		return func(step: Vector3) -> void:
			if is_instance_valid(n3d):
				n3d.position += step
	return Callable()
