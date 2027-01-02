# What: Triggers full-screen camera spice—a quick white/red screen flash, a red hurt vignette
# around the edges,
# or a glitchy chromatic aberration pulse (splitting red/green/blue colors slightly on a big boom).

# Why: Making the whole screen react for 0.15 seconds makes explosions and player damage feel
# massive without touching any enemy sprites.

# When: Player takes damage, a boss explodes, or a player activates an ultimate ability.

# How: Calls our GodFeel Autoload’s hidden CanvasLayer,
# which automatically switches itself visible = false the moment the fade finishes (0.0 ms idle
# cost).
# Safely skips itself during in-editor preview so your Godot Editor viewport stays clean.

# Benefit: Works on Forward+, Mobile, and Web/Compatibility renderers out of the box.

# Drawback: Overusing bright white full-screen flashes can hurt players’ eyes—keep flash alpha
# low (0.25–0.4)
# and always respect flash-sensitivity settings in full games.

@tool
class_name GFScreenFX
extends GodFeelFeedback
## Full-screen flash, damage vignette, or chromatic aberration pulse.

enum EffectType {
	FLASH,
	VIGNETTE,
	CHROMATIC,
}

## Which screen overlay effect to play.
@export var effect_type: EffectType = EffectType.FLASH
## Tint color used by FLASH and VIGNETTE modes.
@export var effect_color: Color = Color(1.0, 1.0, 1.0, 0.35)
## Effect strength for VIGNETTE and CHROMATIC modes.
@export_range(0.0, 3.0, 0.05) var strength: float = 0.7
## Fade-out duration in seconds.
@export_range(0.01, 5.0, 0.01, "or_greater") var duration: float = 0.18


func get_estimated_duration() -> float:
	return maxf(duration, 0.01)


func _execute(context: GodFeelContext) -> float:
	if context.is_editor_preview or context.service == null:
		return 0.0
	var eff: float = get_effective_intensity(context)
	if eff <= 0.0:
		return 0.0
	var safe_dur: float = maxf(duration, 0.01)

	match effect_type:
		EffectType.FLASH:
			var col: Color = Color(
				effect_color.r,
				effect_color.g,
				effect_color.b,
				clampf(effect_color.a * eff, 0.0, 1.0)
			)
			context.service.trigger_screen_flash(col, safe_dur)
		EffectType.VIGNETTE:
			context.service.trigger_screen_vignette(effect_color, strength * eff, safe_dur)
		EffectType.CHROMATIC:
			context.service.trigger_screen_chromatic(strength * eff, safe_dur)
	return safe_dur
