extends CanvasLayer
# Three skill buttons down the right edge, above the jump button. Drawn by hand and read from raw
# touch events like touch_controls.gd, because emulated mouse from touch is switched off on mobile.
# Keys 1 / 2 / 3 do the same thing on a keyboard.

signal skill_pressed(id: String)

const IDS := ["slash", "tsukishiro", "hakuren"]
const LABELS := {"slash": "SLASH", "tsukishiro": "TSUKISHIRO", "hakuren": "HAKUREN"}
const KEYS := {"slash": "1", "tsukishiro": "2", "hakuren": "3"}
const RADIUS := 46.0
const GAP := 104.0

var sword: Node = null
var enabled := false

var _fingers := {}
var _canvas: Control

func _ready() -> void:
	layer = 11
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_ui)
	add_child(_canvas)
	get_viewport().size_changed.connect(_canvas.queue_redraw)

func _size() -> Vector2:
	return get_viewport().get_visible_rect().size

func _slot_pos(i: int) -> Vector2:
	var s := _size()
	return Vector2(s.x - 86.0, s.y - 300.0 - i * GAP)

func _process(_delta: float) -> void:
	if enabled:
		_canvas.queue_redraw()

func _input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			for i in IDS.size():
				if event.position.distance_to(_slot_pos(i)) <= RADIUS * 1.4:
					_fingers[event.index] = i
					skill_pressed.emit(IDS[i])
					break
		else:
			_fingers.erase(event.index)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_1:
			skill_pressed.emit("slash")
		elif event.keycode == KEY_2:
			skill_pressed.emit("tsukishiro")
		elif event.keycode == KEY_3:
			skill_pressed.emit("hakuren")

func _draw_ui() -> void:
	if not enabled:
		return
	var font := ThemeDB.fallback_font
	for i in IDS.size():
		var id: String = IDS[i]
		var p := _slot_pos(i)
		var left := 0.0
		var total := 1.0
		if sword != null:
			left = float(sword.get("remaining").get(id, 0.0))
			total = maxf(float(sword.get("totals").get(id, 1.0)), 0.01)
		var busy := left > 0.0
		var held := _fingers.values().has(i)
		_canvas.draw_circle(p, RADIUS, Color(0.15, 0.2, 0.35, 0.42 if not busy else 0.24))
		_canvas.draw_arc(p, RADIUS, 0.0, TAU, 40, Color(1, 1, 1, 0.7 if not busy else 0.28), 3.0)
		if busy:   # cooldown sweeps off clockwise
			_canvas.draw_arc(p, RADIUS - 6.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - left / total), 40, Color(0.72, 0.88, 1.0, 0.95), 6.0)
			_canvas.draw_string(font, p + Vector2(-RADIUS, 8), "%.1f" % left, HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2.0, 22, Color(1, 1, 1, 0.9))
		else:
			_canvas.draw_string(font, p + Vector2(-RADIUS, -2), str(LABELS[id]), HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2.0, 13, Color(1, 1, 1, 0.95 if not held else 1.0))
			_canvas.draw_string(font, p + Vector2(-RADIUS, 20), str(KEYS[id]), HORIZONTAL_ALIGNMENT_CENTER, RADIUS * 2.0, 16, Color(0.85, 0.92, 1.0, 0.7))
