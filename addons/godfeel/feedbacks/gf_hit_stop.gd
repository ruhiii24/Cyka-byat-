# What: Freezes the entire game for a tiny fraction of a second (like 0.05s—3 frames!) right
# when a sword lands or a boss explodes.

# Why: That tiny pause tricks your brain into feeling massive weight
# and power—it's the secret sauce behind Street Fighter, Hades, and Hollow Knight!

# How: Hands the freeze off to our GodFeel Autoload (GodFeelManager),
# which counts real-world wall-clock time. Even if the enemy dies on that exact frame, the game
# always unfreezes cleanly.
# And when previewing in the Godot Editor, it safely skips itself so the Editor UI never freezes!

# Drawback: Using a hit-stop longer than 0.15s on rapid machine-gun bullets can feel laggy
# instead of punchy—best used for melee hits, parries, crits, and explosions.

@tool
class_name GFHitStop
extends GodFeelFeedback
## Stackable real-time Engine.time_scale freeze frame for crunchy impact weight.

## Freeze duration in real-world seconds (unaffected by Engine.time_scale).
@export_range(0.0, 2.0, 0.01, "or_greater") var duration: float = 0.05
## Target Engine.time_scale during the freeze (0.0 = full freeze, 0.05 = micro-slow).
@export_range(0.0, 1.0, 0.01) var target_time_scale: float = 0.05
## Optional real-time ease-back duration in seconds after the freeze expires.
@export_range(0.0, 1.0, 0.01, "or_greater") var restore_duration: float = 0.0


func get_estimated_duration() -> float:
	return maxf(duration, 0.0) + maxf(restore_duration, 0.0)


func _execute(context: GodFeelContext) -> float:
	if context.is_editor_preview or context.service == null:
		return 0.0
	var eff: float = get_effective_intensity(context)
	var scaled_dur: float = maxf(duration * eff, 0.0)
	if scaled_dur <= 0.0:
		return 0.0
	context.service.add_hit_stop(scaled_dur, target_time_scale, restore_duration)
	return scaled_dur + maxf(restore_duration, 0.0)
