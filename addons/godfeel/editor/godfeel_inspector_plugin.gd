# What: A tiny Godot Editor helper that watches what you click in the Scene Tree.
# Whenever you click a GodFeelPlayer node,
# it paints a sleek "▶ Test Feel" + "↺ Reset" button bar right at the top of the Inspector!

# Why: Normally, tweaking a bounce or flash means pressing F5 (Play Game),
# walking over to an enemy, hitting it, stopping the game, tweaking one number,
# and repeating 20 times. With "▶ Test Feel", you tweak a number and see it immediately in 0.1
# seconds!

# How: Inherits from Godot’s EditorInspectorPlugin.
# Notice we intentionally leave out class_name here so this editor-only helper never clutters a
# user's "Add Node" menu!

# Benefits: Massive time-saver and one of the top features devs love about Feel.

# Drawback: Effects that require the global Autoload (GFHitStop and GFScreenFX)
# safely skip during in-editor preview so the Godot Editor itself never freezes or flashes over
# your workspace.

@tool
extends EditorInspectorPlugin
## Adds a live "Test Feel" and "Reset" preview toolbar to GodFeelPlayer in the Inspector.


func _can_handle(object: Object) -> bool:
	return object is GodFeelPlayer


func _parse_begin(object: Object) -> void:
	if not (object is GodFeelPlayer):
		return
	var player: GodFeelPlayer = object as GodFeelPlayer

	var panel: PanelContainer = PanelContainer.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var count: int = _count_active_feedbacks(player)
	var header: Label = Label.new()
	header.text = "GodFeel Inspector Preview (%d active)" % count
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(header)

	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)

	var play_btn: Button = Button.new()
	play_btn.text = "▶ Test Feel"
	play_btn.tooltip_text = "Preview this GodFeelPlayer stack safely inside the Editor."
	play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_btn.pressed.connect(
		func() -> void:
			if is_instance_valid(player):
				player.editor_preview()
	)
	btn_row.add_child(play_btn)

	var reset_btn: Button = Button.new()
	reset_btn.text = "↺ Reset"
	reset_btn.tooltip_text = "Stop preview and restore target transform and color baselines."
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(
		func() -> void:
			if is_instance_valid(player):
				player.editor_reset()
	)
	btn_row.add_child(reset_btn)

	add_custom_control(panel)


func _count_active_feedbacks(player: GodFeelPlayer) -> int:
	var total: int = 0
	if player.preset != null:
		for fb: GodFeelFeedback in player.preset.feedbacks:
			if fb != null and fb.enabled:
				total += 1
	for fb: GodFeelFeedback in player.feedbacks:
		if fb != null and fb.enabled:
			total += 1
	return total
