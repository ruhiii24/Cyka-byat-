## What: A clean "menu of promises" (abstract base class) listing every global superpower the
## manager provides: camera shake, hit-stop, screen flash/vignette/chromatic pulse, and the
## shared state vault.
## Why: Remember our zero-loop layer rule? Every feedback effect (like GFHitStop or GFShake2D)
## talks to GodFeelService instead of directly referencing GodFeelManager. That breaks circular
## imports completely and gives 100% strict autocomplete with zero warnings!
## When: Referenced by GodFeelContext and feedbacks whenever an effect needs a global engine
## feature.
## Benefits: Zero circular dependencies, easy to mock/test in Phase 3, and clean separation of
## concerns.
## Drawback: One extra tiny 60-line file—well worth it for rock-solid Godot @tool stability.

class_name GodFeelService
extends Node
## Base runtime service contract implemented by the `GodFeel` Autoload ('GodFeelManager').
##
## Keeps core feedback resources decoupled from 'GodFeelManager' so there are
## zero circular dependencies and 100% strict static typing across '@tool' scripts.


## Returns the shared safe state vault for baseline and delta restoration.
func get_state_vault() -> GodFeelStateVault:
	return null


## Adds trauma-based 2D camera shake without drifting follow cameras.
func add_shake_2d(
	_trauma: float,
	_camera: Camera2D = null,
	_max_offset: Vector2 = Vector2(18.0, 18.0),
	_max_roll: float = 0.08,
	_decay: float = 1.8
) -> void:
	pass


## Adds trauma-based 3D camera shake withour drifting follow cameras.
func add_shake_3d(
	_trauma: float,
	_camera: Camera3D,
	_max_offset: Vector3 = Vector3(0.25, 0.25, 0.1),
	_max_rotation: Vector3 = Vector3(0.05, 0.05, 0.08),
	_decay: float = 1.0
) -> void:
	pass


## Schdeules a safe, stackable unsacled-time freeze frame ('Engine.time_scale').
func add_hit_stop(
	_duration: float, _target_time_scale: float = 0.05, _restore_duration: float = 0.0
) -> void:
	pass


## flashes a full-screen color overlay on the lazy Screen FX CanvasLayer.
func trigger_screen_flash(_flash_color: Color, _duration: float) -> void:
	pass


## Pulses a screen-edge damage vignette on the lazy Screen FX CanvasLayer.
func trigger_screen_vignette(_vignette_color: Color, _intensity: float, _duration: float) -> void:
	pass


## Pulses a cinematic aberration effect on the lazy Screen FX CanvasLayer.
func trigger_screen_chromatic(_intensity: float, _duration: float) -> void:
	pass


## Plays a one-shot AudioStream with optional pitch/volume variance and bus routing.
func play_audio_one_shot(
	_stream: AudioStream,
	_volume_db: float = 0.0,
	_pitch_scale: float = 1.0,
	_bus_name: StringName = &"Master"
) -> void:
	pass
