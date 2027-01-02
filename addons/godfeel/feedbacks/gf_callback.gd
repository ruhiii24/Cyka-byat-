# What: A "magic alarm bell" you can drop anywhere inside a sequential or delayed feedback stack
# to fire a Godot signal (triggered)
# or call a function on your own script (like spawn_loot() or open_door())!

# Why: Imagine a treasure chest sequence: shake (0.0s) → flash (0.2s) → big pop (0.35s) →
# GFCallback calls drop_gold() at exact 0.35s!
# No messy manual timer code needed!

# Benefit: Connects GodFeel cleanly to any custom gameplay code in any genre.

# Drawback: If you rename a method on your script later, make sure you update method_name in the
# Inspector
# (we safely check has_method() first so a typo never crashes the game).

@tool
class_name GFCallback
extends GodFeelFeedback
## Emits a signal or invokes a target method at an exact delay in a feel stack.

signal triggered(context: GodFeelContext)

## Optional method name to invoke on the target node (or GodFeelPlayer).
@export var method_name: StringName = &""
## When true, invokes `method_name` on the GodFeelPlayer instead of its target.
@export var call_on_player: bool = false
## When true, passes the effective intensity float as the single argument.
@export var pass_intensity: bool = false
## Skips invoking `method_name` during in-editor Inspector previews (safer for game logic).
@export var skip_method_in_editor: bool = true


func get_estimated_duration() -> float:
	return 0.0


func _execute(context: GodFeelContext) -> float:
	triggered.emit(context)
	if method_name == &"":
		return 0.0
	if context.is_editor_preview and skip_method_in_editor:
		return 0.0

	var receiver: Node = (
		context.player if call_on_player else context.resolve_target(target_path)
	)
	if not is_instance_valid(receiver) or not receiver.has_method(method_name):
		return 0.0

	if pass_intensity:
		receiver.call(method_name, get_effective_intensity(context))
	else:
		receiver.call(method_name)
	return 0.0
