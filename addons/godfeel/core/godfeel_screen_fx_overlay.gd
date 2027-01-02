# What: Dedicated lazy CanvasLayer manager for full-screen flash, damage vignette, and chromatic
# aberration.

# Why: Stays completely hidden (visible = false) when idle so it uses 0.0 ms GPU time,
# and only creates its CanvasLayer the first time a screen effect actually fires.
class_name GodFeelScreenFXOverlay
extends RefCounted
## Lazy full-screen CanvasLayer overlay for flash, vignette, and chromatic pulses.
##
## Stays invisible (0.0 ms overhead) while idle and works cleanly across
## Forward+, Mobile, and Compatibility renderers.

const SCREEN_FX_SHADER_PATH: String = "res://addons/godfeel/shaders/gf_screen_fx.gdshader"

var _host: Node = null
var _fx_layer: CanvasLayer = null
var _flash_rect: ColorRect = null
var _shader_rect: ColorRect = null
var _shader_mat: ShaderMaterial = null
var _flash_tween: Tween = null
var _vignette_tween: Tween = null
var _chromatic_tween: Tween = null
var _vignette_strength: float = 0.0
var _chromatic_strength: float = 0.0


func _init(host_node: Node) -> void:
	_host = host_node


## Triggers a solid full-screen color flash that fades cleanly to transparent.
func trigger_flash(flash_color: Color, duration: float) -> void:
	if not _ensure_layer() or not is_instance_valid(_flash_rect):
		return
	var safe_dur: float = maxf(duration, 0.01)
	_kill_tween(_flash_tween)
	_fx_layer.visible = true
	_flash_rect.visible = true
	_flash_rect.color = flash_color
	var clear_col: Color = Color(flash_color.r, flash_color.g, flash_color.b, 0.0)
	_flash_tween = _host.create_tween()
	_flash_tween.set_ignore_time_scale(true)
	_flash_tween.tween_property(_flash_rect, "color", clear_col, safe_dur)
	_flash_tween.tween_callback(
		func() -> void:
			if is_instance_valid(_flash_rect):
				_flash_rect.visible = false
			_update_visibility()
	)


## Triggers a screen-edge damage vignette pulse.
func trigger_vignette(vignette_color: Color, intensity: float, duration: float) -> void:
	if not _ensure_layer() or _shader_mat == null or not is_instance_valid(_shader_rect):
		return
	var safe_dur: float = maxf(duration, 0.01)
	_kill_tween(_vignette_tween)
	_fx_layer.visible = true
	_shader_rect.visible = true
	_shader_mat.set_shader_parameter("vignette_color", vignette_color)
	var peak: float = clampf(intensity, 0.0, 2.0)
	_vignette_tween = _host.create_tween()
	_vignette_tween.set_ignore_time_scale(true)
	_vignette_tween.tween_method(_set_vignette, peak, 0.0, safe_dur)
	_vignette_tween.tween_callback(_update_visibility)


## Triggers a screen chromatic aberration pulse.
func trigger_chromatic(intensity: float, duration: float) -> void:
	if not _ensure_layer() or _shader_mat == null or not is_instance_valid(_shader_rect):
		return
	var safe_dur: float = maxf(duration, 0.01)
	_kill_tween(_chromatic_tween)
	_fx_layer.visible = true
	_shader_rect.visible = true
	var peak: float = clampf(intensity, 0.0, 3.0)
	_chromatic_tween = _host.create_tween()
	_chromatic_tween.set_ignore_time_scale(true)
	_chromatic_tween.tween_method(_set_chromatic, peak, 0.0, safe_dur)
	_chromatic_tween.tween_callback(_update_visibility)


## Stops all screen overlays and hides the CanvasLayer immediately.
func reset_all() -> void:
	_kill_tween(_flash_tween)
	_kill_tween(_vignette_tween)
	_kill_tween(_chromatic_tween)
	_set_vignette(0.0)
	_set_chromatic(0.0)
	if is_instance_valid(_flash_rect):
		_flash_rect.visible = false
	if is_instance_valid(_shader_rect):
		_shader_rect.visible = false
	if is_instance_valid(_fx_layer):
		_fx_layer.visible = false

## Releases all GPU material references and frees the CanvasLayer on shutdown.
func dispose() -> void:
	reset_all()
	if is_instance_valid(_shader_rect):
		_shader_rect.material = null
	_shader_mat = null
	if is_instance_valid(_fx_layer):
		_fx_layer.queue_free()
	_fx_layer = null
	_flash_rect = null
	_shader_rect = null
	_host = null


func _ensure_layer() -> bool:
	if not is_instance_valid(_host) or not _host.is_inside_tree():
		return false
	if is_instance_valid(_fx_layer):
		return true

	_fx_layer = CanvasLayer.new()
	_fx_layer.layer = 100
	_fx_layer.visible = false
	_host.add_child(_fx_layer)

	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.visible = false
	_fx_layer.add_child(_flash_rect)

	if ResourceLoader.exists(SCREEN_FX_SHADER_PATH):
		var loaded: Resource = load(SCREEN_FX_SHADER_PATH)
		if loaded is Shader:
			_shader_mat = ShaderMaterial.new()
			_shader_mat.shader = loaded as Shader
			_shader_rect = ColorRect.new()
			_shader_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			_shader_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_shader_rect.material = _shader_mat
			_shader_rect.visible = false
			_fx_layer.add_child(_shader_rect)
	return true


func _set_vignette(val: float) -> void:
	_vignette_strength = val
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("vignette_intensity", val)


func _set_chromatic(val: float) -> void:
	_chromatic_strength = val
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("chromatic_intensity", val)


func _update_visibility() -> void:
	var shader_on: bool = _vignette_strength > 0.001 or _chromatic_strength > 0.001
	if is_instance_valid(_shader_rect):
		_shader_rect.visible = shader_on
	var flash_on: bool = is_instance_valid(_flash_rect) and _flash_rect.visible
	if is_instance_valid(_fx_layer):
		_fx_layer.visible = flash_on or shader_on


func _kill_tween(tw: Tween) -> void:
	if tw != null and tw.is_valid():
		tw.kill()
