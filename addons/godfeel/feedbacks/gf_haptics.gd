# What: Makes the player’s game controller buzz (Steam Deck, Xbox, PlayStation, Switch)!

# Why: Gamepads have two motors: a light buzzing motor (weak_magnitude, great for footsteps or
# UI clicks)
# and a heavy rumbling motor (strong_magnitude, great for explosions or shotgun blasts).

# How: Scales vibration strength by intensity, safely skips during in-editor preview,
# and optionally rumbles all connected controllers for local co-op games!

# Drawback: Keyboard/mouse players won’t feel it
# (Godot safely ignores it with zero errors when no controller is plugged in).

@tool
class_name GFHaptics
extends GodFeelFeedback
## Dual-motor controller rumble ready for Steam Deck, PC gamepads, and consoles.

## High-frequency light motor strength (0.0 to 1.0).
@export_range(0.0, 1.0, 0.05) var weak_magnitude: float = 0.4
## Low-frequency heavy motor strength (0.0 to 1.0).
@export_range(0.0, 1.0, 0.05) var strong_magnitude: float = 0.7
## Rumble duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.15
## Target joypad device index (0 = Player 1).
@export_range(0, 7, 1) var device_id: int = 0
## When true, rumbles every connected joypad (useful for couch co-op explosions).
@export var all_connected_joypads: bool = false


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	if context.is_editor_preview:
		return 0.0
	var eff: float = get_effective_intensity(context)
	if eff <= 0.0:
		return 0.0

	var weak: float = clampf(weak_magnitude * eff, 0.0, 1.0)
	var strong: float = clampf(strong_magnitude * eff, 0.0, 1.0)
	var safe_dur: float = maxf(duration, 0.01)

	if all_connected_joypads:
		var pads: Array[int] = Input.get_connected_joypads()
		for pad_id: int in pads:
			Input.start_joy_vibration(pad_id, weak, strong, safe_dur)
	else:
		Input.start_joy_vibration(device_id, weak, strong, safe_dur)
	return safe_dur
