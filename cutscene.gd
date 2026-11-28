extends CanvasLayer
# Full-screen story card: one line at a time, tap (or Space/Enter) to go on.
# main.gd calls play() then waits for `finished`.

signal finished
signal line_shown(index: int)

var label: Label
var hint: Label
var dim: ColorRect
var catcher: Button
var lines := PackedStringArray()
var index := 0
var playing := false

func _ready() -> void:
	layer = 20
	dim = ColorRect.new()
	dim.color = Color(0.05, 0.03, 0.09, 0.9)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	catcher = Button.new()
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.flat = true
	catcher.focus_mode = Control.FOCUS_NONE
	catcher.pressed.connect(_advance)
	add_child(catcher)

	label = Label.new()
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 60
	label.offset_right = -60
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 34)
	label.add_theme_color_override("font_color", Color("f8f1df"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)

	hint = Label.new()
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -90
	hint.offset_bottom = -40
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.text = "tap to continue"
	hint.add_theme_font_size_override("font_size", 22)
	hint.add_theme_color_override("font_color", Color(0.85, 0.8, 0.7, 0.6))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	visible = false

func play(new_lines: PackedStringArray) -> void:
	lines = new_lines
	index = 0
	playing = true
	visible = true
	dim.modulate.a = 0.0
	label.modulate.a = 0.0
	create_tween().tween_property(dim, "modulate:a", 1.0, 0.35)
	_show_line()

func _show_line() -> void:
	if index >= lines.size():
		_finish()
		return
	label.text = lines[index]
	label.modulate.a = 0.0
	create_tween().tween_property(label, "modulate:a", 1.0, 0.3)
	line_shown.emit(index)
	hint.text = "tap to continue" if index < lines.size() - 1 else "tap to begin"

func _advance() -> void:
	if not playing:
		return
	index += 1
	_show_line()

func _unhandled_input(event: InputEvent) -> void:
	if not playing:
		return
	if event.is_action_pressed("ui_accept") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		_advance()
		get_viewport().set_input_as_handled()

func _finish() -> void:
	playing = false
	var tw := create_tween()
	tw.tween_property(dim, "modulate:a", 0.0, 0.35)
	tw.parallel().tween_property(label, "modulate:a", 0.0, 0.35)
	tw.tween_callback(func(): visible = false)
	finished.emit()
