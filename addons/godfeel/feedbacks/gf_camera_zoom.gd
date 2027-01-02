# What: Snaps a Camera2D slightly closer (or wider) during a dash, parry,
# or explosion, then eases smoothly back to normal!

# Why: Adds instant cinematic drama—and because it stores the original zoom in GodFeelStateVault,
# spamming 10 dashes in a row never leaves your camera stuck zoomed in!

@tool
class_name GFCameraZoom
extends GodFeelFeedback
## Snappy Camera2D zoom kick with safe baseline restoration.

## Additive zoom change applied at peak (positive zooms in, negative zooms out).
@export var delta_zoom: Vector2 = Vector2(0.15, 0.15)
## Total zoom kick duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.22
## Fraction of duration spent reaching peak zoom (remainder eases back).
@export_range(0.05, 0.9, 0.05) var attack_ratio: float = 0.25
## Optional explicit path to a Camera2D; auto-detects active viewport camera if empty.
@export var camera_path: NodePath = NodePath("")
## Transition curve used while easing back to baseline zoom.
@export var release_transition: Tween.TransitionType = Tween.TRANS_QUAD


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	var cam: Camera2D = context.resolve_camera_2d(camera_path)
	if not is_instance_valid(cam) or context.vault == null:
		return 0.0
	var host: Node = context.get_tween_host(cam)
	if host == null:
		return 0.0

	var eff: float = get_effective_intensity(context)
	var safe_dur: float = maxf(duration, 0.01)
	var raw: Variant = context.vault.begin_channel(
		cam,
		&"camera_zoom",
		cam.zoom,
		func(v: Variant) -> void:
			if is_instance_valid(cam) and v is Vector2:
				@warning_ignore("unsafe_cast")
				cam.zoom = v as Vector2
	)
	var base_zoom: Vector2 = cam.zoom
	if raw is Vector2:
		@warning_ignore("unsafe_cast")
		base_zoom = raw as Vector2

	var peak: Vector2 = (base_zoom + delta_zoom * eff).clamp(
		Vector2(0.05, 0.05), Vector2(20.0, 20.0)
	)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	context.vault.attach_tween(cam, &"camera_zoom", tween)

	var attack: float = safe_dur * attack_ratio
	var release: float = safe_dur * (1.0 - attack_ratio)
	tween.tween_property(cam, "zoom", peak, attack).set_trans(Tween.TRANS_QUAD).set_ease(
		Tween.EASE_OUT
	)
	tween.tween_property(cam, "zoom", base_zoom, release).set_trans(release_transition).set_ease(
		Tween.EASE_IN_OUT
	)
	tween.tween_callback(func() -> void: context.vault.complete_channel(cam, &"camera_zoom", true))
	return safe_dur
