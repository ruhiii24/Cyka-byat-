# # 1a. GFShake2D (trauma FastNoiseLite shake)What:
# Shakes your 2D camera smoothly using trauma (a 0-to-1 stress meter that cools down naturally).

# Why: Cheap random shakes look jittery and can drift follow-cameras off-center.
# Our manager uses smooth FastNoiseLite waves with delta offsets, and if you click "▶ Test Feel"
# inside the Editor,
# it runs a safe mini-preview without needing the game running!

# Benefit: Multiple hits stack trauma up to 1.0 naturally instead of violently jerking the
# camera twice as far.

@tool
class_name GFShake2D
extends GodFeelFeedback
## Trauma-based FastNoiseLite 2D camera shake safe for follow cameras.

## Trauma added to the camera (0.0 to 1.0); shake power scales quadratically.
@export_range(0.0, 1.0, 0.05) var trauma: float = 0.5
## Maximum translational camera offset in pixels at full trauma.
@export var max_offset: Vector2 = Vector2(18.0, 18.0)
## Maximum camera roll in radians at full trauma.
@export_range(0.0, 1.0, 0.01) var max_roll: float = 0.08
## Rate at which trauma decays per second (higher = shorter shake).
@export_range(0.1, 10.0, 0.1, "or_greater") var decay: float = 1.8
## Optional explicit path to a Camera2D; auto-detects active viewport camera if empty.
@export var camera_path: NodePath = NodePath("")


func get_estimated_duration() -> float:
	return clampf(trauma, 0.0, 1.0) / maxf(decay, 0.05)


func _execute(context: GodFeelContext) -> float:
	var eff: float = get_effective_intensity(context)
	var scaled_trauma: float = clampf(trauma * eff, 0.0, 1.0)
	if scaled_trauma <= 0.0:
		return 0.0

	var cam: Camera2D = context.resolve_camera_2d(camera_path)
	if not is_instance_valid(cam):
		return 0.0

	var est_dur: float = scaled_trauma / maxf(decay, 0.05)
	if context.service != null and not context.is_editor_preview:
		context.service.add_shake_2d(scaled_trauma, cam, max_offset, max_roll, decay)
		return est_dur

	_run_editor_preview_shake(cam, scaled_trauma, est_dur, context)
	return est_dur


func _run_editor_preview_shake(
	cam: Camera2D,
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
		&"shake_preview_2d",
		func(step: Vector3) -> void:
			if is_instance_valid(cam):
				cam.offset += Vector2(step.x, step.y)
				cam.rotation += step.z
	)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return
	context.vault.attach_delta_tween(cam, &"shake_preview_2d", tween)
	tween.tween_method(
		func(phase: float) -> void:
			var fade: float = (1.0 - phase) * power
			var ox: float = sin(phase * 38.0) * max_offset.x * fade
			var oy: float = cos(phase * 47.0) * max_offset.y * fade
			var oz: float = sin(phase * 29.0) * max_roll * fade
			context.vault.update_delta_channel(cam, &"shake_preview_2d", Vector3(ox, oy, oz)),
		0.0,
		1.0,
		preview_dur
	)
	tween.tween_callback(
		func() -> void: context.vault.complete_delta_channel(cam, &"shake_preview_2d")
	)
