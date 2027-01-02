# What: The 3D twin of GFCameraZoom—widens your Camera3D Field of View (+8°)
# when you sprint, boost, or fire a rocket, giving an instant rush of speed!

# Why: Classic FPS/racing juice, completely spam-safe via GodFeelStateVault.

@tool
class_name GFCameraFOV
extends GodFeelFeedback
## Snappy Camera3D Field-of-View kick with safe baseline restoration.

## Additive FOV change in degrees (+ widens for speed/dash, - narrows for sniper punch).
@export_range(-60.0, 60.0, 0.5) var delta_fov: float = 8.0
## Total FOV kick duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.22
## Fraction of duration spent reaching peak FOV (remainder eases back).
@export_range(0.05, 0.9, 0.05) var attack_ratio: float = 0.25
## Optional explicit path to a Camera3D; auto-detects active viewport camera if empty.
@export var camera_path: NodePath = NodePath("")
## Transition curve used while easing back to baseline FOV.
@export var release_transition: Tween.TransitionType = Tween.TRANS_QUAD


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	var cam: Camera3D = context.resolve_camera_3d(camera_path)
	if not is_instance_valid(cam) or context.vault == null:
		return 0.0
	var host: Node = context.get_tween_host(cam)
	if host == null:
		return 0.0

	var eff: float = get_effective_intensity(context)
	var safe_dur: float = maxf(duration, 0.01)
	var raw: Variant = context.vault.begin_channel(
		cam,
		&"camera_fov",
		cam.fov,
		func(v: Variant) -> void:
			if is_instance_valid(cam) and (v is float or v is int):
				@warning_ignore("unsafe_cast")
				cam.fov = float(v as float)
	)
	var base_fov: float = cam.fov
	if raw is float:
		@warning_ignore("unsafe_cast")
		base_fov = raw as float

	var peak: float = clampf(base_fov + delta_fov * eff, 1.0, 179.0)
	var tween: Tween = create_configured_tween(host)
	if tween == null:
		return 0.0
	context.vault.attach_tween(cam, &"camera_fov", tween)

	var attack: float = safe_dur * attack_ratio
	var release: float = safe_dur * (1.0 - attack_ratio)
	tween.tween_property(cam, "fov", peak, attack).set_trans(Tween.TRANS_QUAD).set_ease(
		Tween.EASE_OUT
	)
	tween.tween_property(cam, "fov", base_fov, release).set_trans(release_transition).set_ease(
		Tween.EASE_IN_OUT
	)
	tween.tween_callback(func() -> void: context.vault.complete_channel(cam, &"camera_fov", true))
	return safe_dur
