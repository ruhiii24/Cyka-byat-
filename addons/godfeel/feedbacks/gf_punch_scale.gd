# # What: Squashes and stretches any Node2D, Node3D, or UI Control button—like a rubber ball
# bouncing—then springs back to its exact original size!

# # Why: Static buttons and sprites feel like stiff cardboard.
# Adding a 0.15s Vector2(1.25, 0.8) squash makes jumps, hits, and button clicks instantly feel
# alive!

# # How:
# # Saves the original scale in GodFeelStateVault so spamming 20 clicks/sec never makes the
# sprite grow bigger forever.

# # For UI Control buttons, auto_center_pivot = true automatically sets pivot_offset = size * 0.5
# so buttons pop from their center instead of weirdly stretching from the top-left corner!

# # Also supports an optional Godot Curve resource (scale_curve) if a designer wants custom
# cartoon bounce physics.

@tool
class_name GFPunchScale
extends GodFeelFeedback
## Squash-and-stretch scale punch for Node2D, Node3D, and Control UI nodes.

## Peak scale multiplier for Node2D and Control targets (1.0 = no change).
@export var punch_2d: Vector2 = Vector2(1.25, 0.8)
## Peak scale multiplier for Node3D targets (1.0 = no change).
@export var punch_3d: Vector3 = Vector3(1.25, 0.8, 1.25)
## Total punch duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.18
## Fraction of duration spent reaching peak squash/stretch (rest springs back).
@export_range(0.05, 0.9, 0.05) var attack_ratio: float = 0.25
## Auto-centers Control.pivot_offset so UI buttons pop symmetrically from center.
@export var auto_center_pivot: bool = true
## Optional custom curve (0..1 -> blend weight); if empty, uses snappy spring tween.
@export var scale_curve: Curve = null
## Transition curve used while springing back to baseline scale.
@export var release_transition: Tween.TransitionType = Tween.TRANS_ELASTIC


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	var target: Node = context.resolve_target(target_path)
	if not is_instance_valid(target) or context.vault == null:
		return 0.0
	var host: Node = context.get_tween_host(target)
	if host == null:
		return 0.0

	var eff: float = get_effective_intensity(context)
	var safe_dur: float = maxf(duration, 0.01)
	if target is Node2D:
		var n2d: Node2D = target as Node2D
		var factor2: Vector2 = Vector2.ONE + (punch_2d - Vector2.ONE) * eff
		_punch_2d(n2d, factor2, safe_dur, host, context.vault)
		return safe_dur
	if target is Control:
		var ctrl: Control = target as Control
		if auto_center_pivot:
			ctrl.pivot_offset = ctrl.size * 0.5
		var factor2: Vector2 = Vector2.ONE + (punch_2d - Vector2.ONE) * eff
		_punch_control(ctrl, factor2, safe_dur, host, context.vault)
		return safe_dur
	if target is Node3D:
		var n3d: Node3D = target as Node3D
		var factor3: Vector3 = Vector3.ONE + (punch_3d - Vector3.ONE) * eff
		_punch_3d(n3d, factor3, safe_dur, host, context.vault)
		return safe_dur
	return 0.0


func _punch_2d(
	n2d: Node2D,
	factor: Vector2,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var raw: Variant = vault.begin_channel(
		n2d,
		&"scale",
		n2d.scale,
		func(v: Variant) -> void:
			if is_instance_valid(n2d) and v is Vector2:
				@warning_ignore("unsafe_cast")
				n2d.scale = v as Vector2
	)
	var base: Vector2 = n2d.scale
	if raw is Vector2:
		@warning_ignore("unsafe_cast")
		base = raw as Vector2
	var peak: Vector2 = Vector2(base.x * factor.x, base.y * factor.y)
	_animate_vec2_scale(n2d, base, peak, safe_dur, host, vault)


func _punch_control(
	ctrl: Control,
	factor: Vector2,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var raw: Variant = vault.begin_channel(
		ctrl,
		&"scale",
		ctrl.scale,
		func(v: Variant) -> void:
			if is_instance_valid(ctrl) and v is Vector2:
				@warning_ignore("unsafe_cast")
				ctrl.scale = v as Vector2
	)
	var base: Vector2 = ctrl.scale
	if raw is Vector2:
		@warning_ignore("unsafe_cast")
		base = raw as Vector2
	var peak: Vector2 = Vector2(base.x * factor.x, base.y * factor.y)
	_animate_vec2_scale(ctrl, base, peak, safe_dur, host, vault)


func _animate_vec2_scale(
	target: Node,
	base: Vector2,
	peak: Vector2,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	vault.attach_tween(target, &"scale", tween)
	if scale_curve != null:
		tween.tween_method(
			func(t: float) -> void:
				if is_instance_valid(target):
					var w: float = scale_curve.sample_baked(t)
					target.set("scale", base.lerp(peak, w)),
			0.0,
			1.0,
			safe_dur
		)
	else:
		var attack: float = safe_dur * attack_ratio
		var release: float = safe_dur * (1.0 - attack_ratio)
		tween.tween_property(target, "scale", peak, attack).set_trans(
			Tween.TRANS_QUAD
		).set_ease(Tween.EASE_OUT)
		tween.tween_property(target, "scale", base, release).set_trans(
			release_transition
		).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: vault.complete_channel(target, &"scale", true))


func _punch_3d(
	n3d: Node3D,
	factor: Vector3,
	safe_dur: float,
	host: Node,
	vault: GodFeelStateVault
) -> void:
	var raw: Variant = vault.begin_channel(
		n3d,
		&"scale",
		n3d.scale,
		func(v: Variant) -> void:
			if is_instance_valid(n3d) and v is Vector3:
				@warning_ignore("unsafe_cast")
				n3d.scale = v as Vector3
	)
	var base: Vector3 = n3d.scale
	if raw is Vector3:
		@warning_ignore("unsafe_cast")
		base = raw as Vector3
	var peak: Vector3 = Vector3(base.x * factor.x, base.y * factor.y, base.z * factor.z)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	vault.attach_tween(n3d, &"scale", tween)
	if scale_curve != null:
		tween.tween_method(
			func(t: float) -> void:
				if is_instance_valid(n3d):
					n3d.scale = base.lerp(peak, scale_curve.sample_baked(t)),
			0.0,
			1.0,
			safe_dur
		)
	else:
		var attack: float = safe_dur * attack_ratio
		var release: float = safe_dur * (1.0 - attack_ratio)
		tween.tween_property(n3d, "scale", peak, attack).set_trans(
			Tween.TRANS_QUAD
		).set_ease(Tween.EASE_OUT)
		tween.tween_property(n3d, "scale", base, release).set_trans(
			release_transition
		).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: vault.complete_channel(n3d, &"scale", true))
