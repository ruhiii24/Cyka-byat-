extends CanvasLayer
# On-screen controls for phones/tablets: floating joystick (left side), jump button (bottom right),
# drag anywhere else on the right to look around. On PC (no touchscreen) it only shows a key hint.
# Set FORCE_TOUCH_UI to true to test the touch layout on a desktop with
# Project Settings > Input Devices > Pointing > Emulate Touch From Mouse.

signal jump_pressed
signal look_moved(delta: Vector2)

const FORCE_TOUCH_UI := false
# Sizes are fractions of the screen height, so the overlay keeps its proportions at any
# resolution (the game now renders at 640x360 and scales up).
const JOY_FRAC := 0.132
const BTN_FRAC := 0.089

var enabled := false
var move_vec := Vector2.ZERO

var _joy_finger := -1
var _look_finger := -1
var _jump_finger := -1
var _joy_center := Vector2.ZERO
var _knob := Vector2.ZERO
var _canvas: Control

func _ready() -> void:
	layer = 10
	enabled = FORCE_TOUCH_UI or DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_ui)
	add_child(_canvas)
	get_viewport().size_changed.connect(_canvas.queue_redraw)
	if not enabled:
		_show_pc_hint()

func _size() -> Vector2:
	return get_viewport().get_visible_rect().size

func _joy_radius() -> float:
	return minf(_size().y * JOY_FRAC, 150.0)

func _btn_radius() -> float:
	return minf(_size().y * BTN_FRAC, 100.0)

func _idle_joy_pos() -> Vector2:
	var s := _size()
	return Vector2(s.y * 0.236, s.y * 0.792)

func _btn_pos() -> Vector2:
	var s := _size()
	return Vector2(s.x - s.y * 0.194, s.y * 0.806)

func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var s := _size()
			if _jump_finger == -1 and event.position.distance_to(_btn_pos()) <= _btn_radius() * 1.5:
				_jump_finger = event.index
				jump_pressed.emit()
			elif _joy_finger == -1 and event.position.x < s.x * 0.45:
				_joy_finger = event.index
				_joy_center = event.position
				_knob = Vector2.ZERO
				move_vec = Vector2.ZERO
			elif _look_finger == -1:
				_look_finger = event.index
		else:
			if event.index == _joy_finger:
				_joy_finger = -1
				_knob = Vector2.ZERO
				move_vec = Vector2.ZERO
			elif event.index == _look_finger:
				_look_finger = -1
			elif event.index == _jump_finger:
				_jump_finger = -1
		_canvas.queue_redraw()
	elif event is InputEventScreenDrag:
		if event.index == _joy_finger:
			var off: Vector2 = event.position - _joy_center
			var jr := _joy_radius()
			if off.length() > jr:
				off = off.normalized() * jr
				_joy_center = event.position - off   # base follows your thumb
			_knob = off
			move_vec = off / jr
		elif event.index == _look_finger:
			look_moved.emit(event.relative)
		_canvas.queue_redraw()

func _draw_ui() -> void:
	if not enabled:
		return
	var base_pos := _joy_center if _joy_finger != -1 else _idle_joy_pos()
	var knob_pos := base_pos + _knob
	var jr := _joy_radius()
	var line := maxf(1.0, _size().y * 0.0042)
	_canvas.draw_circle(base_pos, jr, Color(1, 1, 1, 0.16))
	_canvas.draw_arc(base_pos, jr, 0.0, TAU, 48, Color(1, 1, 1, 0.55), line)
	_canvas.draw_circle(knob_pos, jr * 0.4, Color(1, 1, 1, 0.5))

	var bp := _btn_pos()
	var br := _btn_radius()
	var down := _jump_finger != -1
	_canvas.draw_circle(bp, br, Color(1, 1, 1, 0.4 if down else 0.2))
	_canvas.draw_arc(bp, br, 0.0, TAU, 48, Color(1, 1, 1, 0.7), line)
	var font := ThemeDB.fallback_font
	_canvas.draw_string(font, bp + Vector2(-br, br * 0.12), "JUMP", HORIZONTAL_ALIGNMENT_CENTER, br * 2.0, int(_size().y * 0.034), Color(1, 1, 1, 0.9))

func _show_pc_hint() -> void:
	var label := Label.new()
	label.text = "WASD / arrows: move    Space: jump (press again in the air to double-jump far)\nMouse: look    Click: capture mouse    Esc: release mouse"
	label.position = Vector2(18, 14)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_font_size_override("font_size", 18)
	add_child(label)
	var t := create_tween()
	t.tween_interval(10.0)
	t.tween_property(label, "modulate:a", 0.0, 1.5)
