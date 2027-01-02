## What: The base LEGO brick that all 12 built-in effects (and any future custom or Pro Pack
## effects!) inherit from.
## Why: Every single effect needs the exact same handy controls: an enabled switch, delay (wait
## before firing), chance (e.g., 50% chance to trigger), intensity_multiplier, cooldown,
## use_unscaled_time, and an optional target_path. Putting those in ONE base class means we
## write them once and every effect gets them for free!
## When: You drag any feedback into GodFeelPlayer.feedbacks or save it as a .tres file.
## How: Subclasses only need to override _execute(context) (do the effect and return how long it
## lasts) and get_estimated_duration(). Notice we track cooldowns using Time.get_ticks_msec() so
## cooldowns work accurately even during hit-stop!
## Benefits: Tiny, reusable, extendable (creating a new effect takes ~25 lines of GDScript!).
## Drawback: Since Resource objects are shared if copied by reference in Godot, per-feedback
## cooldown timestamps live on the resource—for independent enemies sharing one .tres, devs use
## GodFeelPlayer.cooldown or check "Local to Scene" (we’ll document this clearly).

@tool
@icon("res://addons/godfeel/icons/godfeel_feedback.svg")
class_name GodFeelFeedback
extends Resource
## Abstract base Resource for every modular effect in GodFeel.
##
## Extend this class to create custom or Pro Pack feedbacks that drop straight
## into any `GodFeelPlayer` or `GodFeelPreset` with zero changes to core code.

## Master toggle to enable or mute this feedback without removing it.
@export var enabled: bool = true
## Optional friendly label shown in editor tooling and debug logs.
@export var label: String = ""
## Delay in seconds before this feedback triggers after `play()` starts.
@export_range(0.0, 10.0, 0.01, "or_greater") var delay: float = 0.0
## Probability (0.0 to 1.0) that this feedback executes when triggered.
@export_range(0.0, 1.0, 0.01) var chance: float = 1.0
## Per-feedback strength multiplier stacked on top of `GodFeelPlayer` intensity.
@export_range(0.0, 5.0, 0.05, "or_greater") var intensity_multiplier: float = 1.0
## Minimum real-time seconds between consecutive triggers of this feedback.
@export_range(0.0, 10.0, 0.01, "or_greater") var cooldown: float = 0.0
## When true, delays and tweens ignore `Engine.time_scale` (great during hit-stop).
@export var use_unscaled_time: bool = true
## Optional override path (relative to `GodFeelPlayer`) targeting a specific node.
@export var target_path: NodePath = NodePath("")

var _last_trigger_msec: int = -1000000


## Checks whether this feedback is allowed to fire (enabled, cooldown, chance).
func can_trigger() -> bool:
	if not enabled:
		return false
	if cooldown > 0.0:
		var now_msec: int = Time.get_ticks_msec()
		var elapsed_sec: float = float(now_msec - _last_trigger_msec) / 1000.0
		if elapsed_sec < cooldown:
			return false
	if chance < 1.0 and randf() > chance:
		return false
	return true


## Executes this feedback safely, updating its cooldown clock.
## Returns the actual runtime duration in seconds (used by sequential playback).
func run(context: GodFeelContext) -> float:
	if context == null:
		return 0.0
	_last_trigger_msec = Time.get_ticks_msec()
	return _execute(context)


## Resets cooldown tracking (used by tests and editor resets).
func reset_cooldown() -> void:
	_last_trigger_msec = -1000000


## Returns the effective scaled intensity for this feedback.
func get_effective_intensity(context: GodFeelContext) -> float:
	if context == null:
		return intensity_multiplier
	return maxf(context.intensity * intensity_multiplier, 0.0)


## Virtual method overridden by subclasses to perform the actual effect.
## Must return the effect duration in seconds.
func _execute(_context: GodFeelContext) -> float:
	return 0.0


## Virtual method returning the estimated effect duration in seconds.
func get_estimated_duration() -> float:
	return 0.0


## Helper for subclasses to create a Tween configured for scaled or unscaled time.
func create_configured_tween(host_node: Node) -> Tween:
	if not is_instance_valid(host_node) or not host_node.is_inside_tree():
		return null
	var tween: Tween = host_node.create_tween()
	if use_unscaled_time:
		tween.set_ignore_time_scale(true)
	return tween


## Returns a readable display title for logs and Inspector tools.
func get_display_name() -> String:
	if not label.is_empty():
		return label
	if not resource_name.is_empty():
		return resource_name
	return get_class()
