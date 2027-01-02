# What: The plugin’s "ON/OFF switchboard."

# Why & Important Godot Best Practice:

# _enable_plugin() registers our GodFeel Autoload when a user ticks the plugin checkbox ON,
# and _disable_plugin() removes it cleanly when they tick it OFF.

# Never remove the Autoload in _exit_tree()—because closing Godot triggers _exit_tree(),
# which would accidentally delete the user's Autoload every time they closed their project!

# Meanwhile, _inspector_plugin does get added in _enter_tree() and cleaned up in _exit_tree()
# so the Editor reloads cleanly with zero memory leaks.

@tool
extends EditorPlugin
## Main EditorPlugin entry point for GodFeel.
##
## Registers the `GodFeel` Autoload singleton and attaches the in-editor
## Inspector preview plugin for `GodFeelPlayer` nodes.

const AUTOLOAD_NAME: String = "GodFeel"
const AUTOLOAD_PATH: String = "res://addons/godfeel/core/godfeel_manager.gd"
const INSPECTOR_PATH: String = "res://addons/godfeel/editor/godfeel_inspector_plugin.gd"

var _inspector_plugin: EditorInspectorPlugin = null


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)


func _enter_tree() -> void:
	if not ProjectSettings.has_setting("autoload/" + AUTOLOAD_NAME):
		add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)

	var res: Resource = load(INSPECTOR_PATH)
	if res is GDScript:
		var inspector_script: GDScript = res as GDScript
		var instance: Variant = inspector_script.new()
		if instance is EditorInspectorPlugin:
			@warning_ignore("unsafe_cast")
			_inspector_plugin = instance as EditorInspectorPlugin
			add_inspector_plugin(_inspector_plugin)


func _exit_tree() -> void:
	if _inspector_plugin != null:
		remove_inspector_plugin(_inspector_plugin)
		_inspector_plugin = null
