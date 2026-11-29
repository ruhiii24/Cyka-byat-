extends CanvasLayer
# --- Emote bar ------------------------------------------------------------------
# A heart button above the joystick that opens four emotes. Drawn with plain Buttons so a tap works
# on the tablet exactly like a mouse click; keys 4-7 do the same on a desktop. The player owns what
# each emote does - this only says which one was asked for.

signal emote_pressed(id: String)

const IDS := ["wave", "dance", "cheer", "heart"]
const LABELS := {"wave": "WAVE", "dance": "DANCE", "cheer": "CHEER", "heart": "KISS"}
const KEYS := {"wave": "4", "dance": "5", "cheer": "6", "heart": "7"}
const BTN := 58.0
const GAP := 70.0

var enabled := true
var open := false

var _toggle: Button
var _buttons := {}
var _root: Control

func _ready() -> void:
	layer = 11
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_toggle = _make_button("♥", Color(0.55, 0.25, 0.4, 0.5))
	_toggle.pressed.connect(_toggle_open)
	_root.add_child(_toggle)

	for id in IDS:
		var b := _make_button("%s\n%s" % [LABELS[id], KEYS[id]], Color(0.15, 0.2, 0.35, 0.5))
		b.visible = false
		b.pressed.connect(func() -> void: _fire(id))
		_root.add_child(b)
		_buttons[id] = b

	_layout()
	get_viewport().size_changed.connect(_layout)

func _make_button(text: String, tint: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	var flat := StyleBoxFlat.new()
	flat.bg_color = tint
	flat.set_corner_radius_all(int(BTN * 0.5))
	flat.border_color = Color(1, 1, 1, 0.35)
	flat.set_border_width_all(2)
	b.add_theme_stylebox_override("normal", flat)
	var hover := flat.duplicate() as StyleBoxFlat
	hover.bg_color = tint.lightened(0.15)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	return b

func _layout() -> void:
	var s := get_viewport().get_visible_rect().size
	_toggle.size = Vector2(BTN, BTN)
	_toggle.position = Vector2(96.0, s.y - 250.0)
	for i in IDS.size():
		var b := _buttons[IDS[i]] as Button
		b.size = Vector2(BTN + 26.0, BTN)
		b.position = Vector2(96.0 + BTN + 10.0 + i * (BTN + 30.0), s.y - 250.0)

func _toggle_open() -> void:
	if not enabled:
		return
	open = not open
	for id in _buttons:
		(_buttons[id] as Button).visible = open

func _fire(id: String) -> void:
	if not enabled:
		return
	emote_pressed.emit(id)
	open = false
	for k in _buttons:
		(_buttons[k] as Button).visible = false

func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		for id in IDS:
			if event.keycode == OS.find_keycode_from_string(str(KEYS[id])):
				_fire(id)
				return
