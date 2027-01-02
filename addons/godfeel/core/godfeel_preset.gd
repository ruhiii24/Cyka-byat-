## What: A reusable recipe card (.tres file) that bundles multiple GodFeelFeedback bricks
## together—like "heavy_hit" = hit-stop + camera shake + scale squash + white flash!
## Why: Instead of rebuilding the same 5 effects on 40 different enemies, you save ONE
## heavy_hit.tres recipe and reuse it everywhere (or trigger it in 1 line:
## GodFeel.play_preset("heavy_hit", enemy)).
## When: Whenever you want reusable feel stacks or want to plug in future GodFeel Pro preset packs.
## Benefits: Instant drag-and-drop reusability, super clean for teams/designers, and makes Pro
## Packs plug-and-play.
## Drawback: None! It’s pure lightweight Godot Resource data.

@tool
@icon("res://addons/godfeel/icons/godfeel_preset.svg")
class_name GodFeelPreset
extends Resource
## Reusable `.tres` bundle of `GodFeelFeedback` effects.
##
## Assign a `GodFeelPreset` to any `GodFeelPlayer` or trigger it in one line via
## `GodFeel.play_preset("heavy_hit", target)`. Custom and Pro Preset Packs plug
## straight in with zero core modifications.

enum PlayMode {
	PARALLEL,
	SEQUENTIAL,
}

## Identifier used when registering or looking up this preset by name.
@export var preset_name: StringName = &""
## Short human-readable description shown in docs and Inspector previews.
@export_multiline var description: String = ""
## Whether feedbacks in this preset play together (PARALLEL) or one-by-one (SEQUENTIAL).
@export var play_mode: PlayMode = PlayMode.PARALLEL
## Default intensity multiplier applied when this preset plays.
@export_range(0.0, 5.0, 0.05, "or_greater") var default_intensity: float = 1.0
## Ordered stack of modular `GodFeelFeedback` resources executed by this preset.
@export var feedbacks: Array[GodFeelFeedback] = []


## Returns total estimated duration in seconds (useful for timelines and tests).
func get_estimated_duration() -> float:
	var total: float = 0.0
	for fb: GodFeelFeedback in feedbacks:
		if fb == null or not fb.enabled:
			continue
		var item_span: float = fb.delay + fb.get_estimated_duration()
		if play_mode == PlayMode.SEQUENTIAL:
			total += item_span
		else:
			total = maxf(total, item_span)
	return total
