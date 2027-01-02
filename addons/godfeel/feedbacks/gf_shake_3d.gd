# What: The 3D twin of GFShake2D—shakes any Camera3D in 3D space (X/Y/Z movement +
# pitch/yaw/roll tilt) with zero drift.

# Why: Gives FPS, third-person, and isometric 3D games the exact same one-click trauma camera
# shake as 2D games!

@tool
class_name GFShake3D
extends GodFeelFeedback
## Trauma-based FastNoiseLite 3D camera shake safe for follow cameras.

## Trauma added to the 3D camera (0.0 to 1.0); shake power scales quadratically.
@export_range(0.0, 1.0, 0.05) var trauma: float = 0.5
## Maximum local position offset in meters at full trauma.
@export var max_offset: Vector3 = Vector3(0.25, 0.25, 0.1)
## Maximum rotational shake in radians (pitch, yaw, roll) at full trauma.
@export var max_rotation: Vector3 = Vector3(0.05, 0.05, 0.08)
## Rate at which trauma decays per second (higher = shorter shake).
@export_range(0.1, 10.0, 0.1, "or_greater") var decay: float = 1.8
## Optional explicit path to a Camera3D; auto-detects active viewport camera if empty.
@export var camera_path: NodePath = NodePath("")


func get_estimated_duration() -> float:
	return clampf(trauma, 0.0, 1.0) / maxf(decay, 0.05)


func _execute(context: GodFeelContext) -> float:
	var eff: float = get_effective_intensity(context)
	var scaled_trauma: float = clampf(trauma * eff, 0.0, 1.0)
	if scaled_trauma <= 0.0:
		return 0.0

	var cam: Camera3D = context.resolve_camera_3d(camera_path)
	if not is_instance_valid(cam):
		return 0.0

	var est_dur: float = scaled_trauma / maxf(decay, 0.05)
	if context.service != null and not context.is_editor_preview:
		context.service.add_shake_3d(scaled_trauma, cam, max_offset, max_rotation, decay)
		return est_dur

	_run_editor_preview_shake(cam, scaled_trauma, est_dur, context)
	return est_dur


func _run_editor_preview_shake(
	cam: Camera3D,
	scaled_trauma: float,
	est_dur: float,
	context: GodFeelContext
) -> void:
	if context.vault == null:
		return
	var host: Node = context.get_tween_host(cam)
	if host == null:
		return
	var power: float = scaled_trauma * scaled_trauma
	var preview_dur: float = clampf(est_dur, 0.08, 0.5)
	context.vault.begin_delta_channel(
		cam,
		&"shake_preview_3d",
		func(step: Vector3) -> void:
			if is_instance_valid(cam):
				cam.position += step
	)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	context.vault.attach_delta_tween(cam, &"shake_preview_3d", tween)
	tween.tween_method(
		func(phase: float) -> void:
			var fade: float = (1.0 - phase) * power
			var ox: float = sin(phase * 38.0) * max_offset.x * fade
			var oy: float = cos(phase * 47.0) * max_offset.y * fade
			var oz: float = sin(phase * 29.0) * max_offset.z * fade
			context.vault.update_delta_channel(cam, &"shake_preview_3d", Vector3(ox, oy, oz)),
		0.0,
		1.0,
		preview_dur
	)
	tween.tween_callback(
		func() -> void: context.vault.complete_delta_channel(cam, &"shake_preview_3d")
	)
