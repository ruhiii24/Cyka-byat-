# What: The Global Boss (Autoload GodFeel). It runs silently in the background
# (PROCESS_MODE_ALWAYS) and handles:
# Stackable Hit-Stops (using real-world microseconds from Time.get_ticks_usec() so even
# Engine.time_scale = 0.0 NEVER freezes the game!).
# Trauma Camera Shake (2D & 3D) using FastNoiseLite with quadratic falloff (trauma * trauma) and
# delta offsets so follow cameras NEVER drift off-center!
# Lazy Screen FX Overlay (a CanvasLayer that only turns on when a flash, damage vignette, or
# chromatic pulse is playing—0.0 ms cost when idle!).
# One-Line Code API (GodFeel.shake_2d(0.6),
# GodFeel.hit_stop(0.05, 0.05), GodFeel.punch_scale(...), GodFeel.play_preset("heavy_hit", target)).
# Why: Code-first devs want 1-line instant juice without manually adding nodes to every bullet
# or coin,
# AND global effects like hit-stop and screen shake MUST live outside individual enemies so
# killing an enemy mid-effect never leaves the game frozen!
# When: Automatically registered as the GodFeel Autoload when the user enables the plugin in
# Project → Project Settings → Plugins.
# How: Notice the public step_unscaled(real_delta: float) method—normal games call it
# automatically every frame in _process(),
# and our Phase 3 headless tests call it directly to fast-forward time deterministically in
# milliseconds!
# Benefits: Bulletproof hit-stop stacking, zero-drift camera shake, zero idle cost, and instant
# 1-line ergonomics.
#
# Drawback: Only one global Engine.time_scale exists in Godot, so if another unrelated plugin
# also overwrites Engine.time_scale at the exact same millisecond,
# they can fight—so we snapshot _pre_hitstop_time_scale carefully whenever a new hit-stop batch
# begins.

class_name GodFeelManager
extends GodFeelService
## Global `GodFeel` Autoload singleton managing stackable hit-stops, presets,
## one-line code shortcuts, and delegating shake and screen FX to helpers.


class HitStopEntry extends RefCounted:
	var remaining: float = 0.0
	var time_scale: float = 0.05
	var restore_duration: float = 0.0


class PresetEntry extends RefCounted:
	var key: StringName = &""
	var preset: GodFeelPreset = null


const BUILTIN_PRESETS_DIR: String = "res://addons/godfeel/presets/"

var _vault: GodFeelStateVault = GodFeelStateVault.new()
var _shaker: GodFeelCameraShaker = GodFeelCameraShaker.new()
var _screen_fx: GodFeelScreenFXOverlay = null
var _last_ticks_usec: int = 0

var _hit_stops: Array[HitStopEntry] = []
var _pre_hitstop_time_scale: float = 1.0
var _restoring_time_scale: bool = false
var _restore_from_scale: float = 1.0
var _restore_elapsed: float = 0.0
var _restore_duration: float = 0.0
var _presets: Array[PresetEntry] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_screen_fx = GodFeelScreenFXOverlay.new(self)
	_last_ticks_usec = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	var now_usec: int = Time.get_ticks_usec()
	var real_delta: float = clampf(float(now_usec - _last_ticks_usec) / 1000000.0, 0.0, 0.25)
	_last_ticks_usec = now_usec
	step_unscaled(real_delta)


func _exit_tree() -> void:
	reset_all()
	if _screen_fx != null:
		_screen_fx.dispose()
		_screen_fx = null
	_presets.clear()


## Deterministic unscaled simulation tick (also callable directly by tests).
func step_unscaled(real_delta: float) -> void:
	if real_delta <= 0.0:
		return
	_step_hit_stops(real_delta)
	_shaker.step(real_delta)


## Returns the shared safe state vault.
func get_state_vault() -> GodFeelStateVault:
	return _vault


## Adds trauma-based 2D camera shake (0.0 to 1.0).
func shake_2d(
	trauma: float = 0.5,
	camera: Camera2D = null,
	max_offset: Vector2 = Vector2(18.0, 18.0),
	max_roll: float = 0.08,
	decay: float = 1.8
) -> void:
	add_shake_2d(trauma, camera, max_offset, max_roll, decay)


## Adds trauma-based 3D camera shake (0.0 to 1.0).
func shake_3d(
	trauma: float = 0.5,
	camera: Camera3D = null,
	max_offset: Vector3 = Vector3(0.25, 0.25, 0.1),
	max_rotation: Vector3 = Vector3(0.05, 0.05, 0.08),
	decay: float = 1.8
) -> void:
	add_shake_3d(trauma, camera, max_offset, max_rotation, decay)


## Triggers a safe, stackable hit-stop freeze frame in real-world seconds.
func hit_stop(
	duration: float = 0.05,
	target_time_scale: float = 0.05,
	restore_duration: float = 0.0
) -> void:
	add_hit_stop(duration, target_time_scale, restore_duration)


## Punches scale on any Node2D, Node3D, or Control and restores exact baseline.
func punch_scale(
	target_node: Node,
	punch: Variant = Vector2(1.25, 0.8),
	duration: float = 0.15,
	auto_center_pivot: bool = true
) -> void:
	if not is_instance_valid(target_node) or not target_node.is_inside_tree():
		return
	var fb: GFPunchScale = GFPunchScale.new()
	fb.punch_2d = _variant_to_vec2(punch, Vector2(1.25, 0.8))
	fb.punch_3d = _variant_to_vec3(punch, Vector3(1.25, 0.8, 1.25))
	fb.duration = maxf(duration, 0.01)
	fb.auto_center_pivot = auto_center_pivot
	fb.run(_make_inline_context(target_node))


## Kicks a node's position by an offset and eases back with exact 0.0 drift.
func punch_position(
	target_node: Node,
	offset: Variant = Vector2(0.0, -12.0),
	duration: float = 0.15
) -> void:
	if not is_instance_valid(target_node) or not target_node.is_inside_tree():
		return
	var fb: GFPunchPosition = GFPunchPosition.new()
	fb.offset = _variant_to_vec3(offset, Vector3(0.0, -12.0, 0.0))
	fb.use_context_direction = false
	fb.duration = maxf(duration, 0.01)
	fb.run(_make_inline_context(target_node))


## Jolts a node's rotation by angle_degrees and eases back with exact 0.0 drift.
func punch_rotation(
	target_node: Node,
	angle_degrees: float = 12.0,
	duration: float = 0.15,
	axis: Vector3 = Vector3.BACK
) -> void:
	if not is_instance_valid(target_node) or not target_node.is_inside_tree():
		return
	var fb: GFPunchRotation = GFPunchRotation.new()
	fb.angle_degrees = angle_degrees
	fb.axis_3d = axis
	fb.randomize_sign = false
	fb.duration = maxf(duration, 0.01)
	fb.run(_make_inline_context(target_node))


## Flashes a 2D, 3D, or UI node and safely restores its original color/material.
func hit_flash(
	target_node: Node,
	flash_color: Color = Color.WHITE,
	duration: float = 0.1,
	use_shader: bool = false
) -> void:
	if not is_instance_valid(target_node) or not target_node.is_inside_tree():
		return
	var fb: GFHitFlash = GFHitFlash.new()
	fb.flash_color = flash_color
	fb.duration = maxf(duration, 0.01)
	fb.use_shader = use_shader
	fb.run(_make_inline_context(target_node))


## Triggers a full-screen color flash overlay.
func screen_flash(flash_color: Color = Color(1.0, 1.0, 1.0, 0.35), duration: float = 0.15) -> void:
	trigger_screen_flash(flash_color, duration)


## Triggers a screen-edge damage vignette pulse.
func screen_vignette(
	vignette_color: Color = Color(0.85, 0.05, 0.05, 0.6),
	intensity: float = 0.6,
	duration: float = 0.35
) -> void:
	trigger_screen_vignette(vignette_color, intensity, duration)


## Triggers a screen chromatic aberration pulse.
func screen_chromatic(intensity: float = 0.8, duration: float = 0.2) -> void:
	trigger_screen_chromatic(intensity, duration)


## Kicks Camera2D zoom and eases smoothly back to baseline.
func camera_zoom(
	delta_zoom: Vector2 = Vector2(0.15, 0.15),
	duration: float = 0.2,
	camera: Camera2D = null
) -> void:
	var fb: GFCameraZoom = GFCameraZoom.new()
	fb.delta_zoom = delta_zoom
	fb.duration = maxf(duration, 0.01)
	var ctx: GodFeelContext = _make_inline_context(camera)
	ctx.camera_2d = camera
	fb.run(ctx)


## Kicks Camera3D FOV and eases smoothly back to baseline.
func camera_fov(
	delta_fov: float = 8.0,
	duration: float = 0.2,
	camera: Camera3D = null
) -> void:
	var fb: GFCameraFOV = GFCameraFOV.new()
	fb.delta_fov = delta_fov
	fb.duration = maxf(duration, 0.01)
	var ctx: GodFeelContext = _make_inline_context(camera)
	ctx.camera_3d = camera
	fb.run(ctx)


## Triggers dual-motor controller rumble (Steam Deck, Xbox, PlayStation, Switch).
func rumble(
	weak_magnitude: float = 0.4,
	strong_magnitude: float = 0.7,
	duration: float = 0.15,
	device_id: int = 0
) -> void:
	Input.start_joy_vibration(
		device_id,
		clampf(weak_magnitude, 0.0, 1.0),
		clampf(strong_magnitude, 0.0, 1.0),
		maxf(duration, 0.0)
	)


## Registers a named GodFeelPreset in memory for fast play_preset() lookups.
func register_preset(preset_id: StringName, preset_res: GodFeelPreset) -> void:
	if preset_id == &"" or preset_res == null:
		return
	for entry: PresetEntry in _presets:
		if entry.key == preset_id:
			entry.preset = preset_res
			return
	var created: PresetEntry = PresetEntry.new()
	created.key = preset_id
	created.preset = preset_res
	_presets.append(created)


## Plays a registered or built-in .tres preset by name or res:// path.
func play_preset(
	preset_id: StringName,
	target_node: Node = null,
	play_intensity: float = 1.0,
	play_direction: Vector3 = Vector3.ZERO
) -> void:
	var loaded: GodFeelPreset = _resolve_preset(preset_id)
	if loaded == null:
		push_warning("GodFeel: Preset '%s' not found." % String(preset_id))
		return
	var temp_player: GodFeelPlayer = GodFeelPlayer.new()
	temp_player.preset = loaded
	var host: Node = (
		target_node
		if is_instance_valid(target_node) and target_node.is_inside_tree()
		else self
	)
	host.add_child(temp_player)
	temp_player.finished.connect(
		func() -> void:
			if is_instance_valid(temp_player):
				temp_player.queue_free(),
		CONNECT_ONE_SHOT
	)
	temp_player.play(play_intensity, play_direction, target_node)


## Resets all active hit-stops, camera shakes, screen FX, and vault channels.
func reset_all() -> void:
	if not _hit_stops.is_empty() or _restoring_time_scale:
		_hit_stops.clear()
		_restoring_time_scale = false
		Engine.time_scale = _pre_hitstop_time_scale
	_shaker.reset_all()
	if _screen_fx != null:
		_screen_fx.reset_all()
	_vault.reset_all()


## Returns active hit-stop stack depth (helpful for diagnostics and tests).
func get_active_hit_stop_count() -> int:
	return _hit_stops.size()


## Returns active 2D + 3D camera shake count (helpful for diagnostics and tests).
func get_active_shake_count() -> int:
	return _shaker.get_active_count()


func add_shake_2d(
	trauma: float,
	camera: Camera2D = null,
	max_offset: Vector2 = Vector2(18.0, 18.0),
	max_roll: float = 0.08,
	decay: float = 1.8
) -> void:
	var cam: Camera2D = camera if is_instance_valid(camera) else _get_active_camera_2d()
	_shaker.add_shake_2d(cam, trauma, max_offset, max_roll, decay)


func add_shake_3d(
	trauma: float,
	camera: Camera3D = null,
	max_offset: Vector3 = Vector3(0.25, 0.25, 0.1),
	max_rotation: Vector3 = Vector3(0.05, 0.05, 0.08),
	decay: float = 1.8
) -> void:
	var cam: Camera3D = camera if is_instance_valid(camera) else _get_active_camera_3d()
	_shaker.add_shake_3d(cam, trauma, max_offset, max_rotation, decay)


func add_hit_stop(
	duration: float,
	target_time_scale: float = 0.05,
	restore_duration: float = 0.0
) -> void:
	var safe_dur: float = maxf(duration, 0.0)
	if safe_dur <= 0.0:
		return
	if _hit_stops.is_empty() and not _restoring_time_scale:
		_pre_hitstop_time_scale = Engine.time_scale
	_restoring_time_scale = false

	var entry: HitStopEntry = HitStopEntry.new()
	entry.remaining = safe_dur
	entry.time_scale = clampf(target_time_scale, 0.0, 1.0)
	entry.restore_duration = maxf(restore_duration, 0.0)
	_hit_stops.append(entry)
	Engine.time_scale = _compute_min_hitstop_scale()


func trigger_screen_flash(flash_color: Color, duration: float) -> void:
	_ensure_screen_fx()
	_screen_fx.trigger_flash(flash_color, duration)


func trigger_screen_vignette(vignette_color: Color, intensity: float, duration: float) -> void:
	_ensure_screen_fx()
	_screen_fx.trigger_vignette(vignette_color, intensity, duration)


func trigger_screen_chromatic(intensity: float, duration: float) -> void:
	_ensure_screen_fx()
	_screen_fx.trigger_chromatic(intensity, duration)


func play_audio_one_shot(
	stream: AudioStream,
	volume_db: float = 0.0,
	pitch_scale: float = 1.0,
	bus_name: StringName = &"Master"
) -> void:
	if stream == null or not is_inside_tree():
		return
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch_scale, 0.1, 4.0)
	player.bus = bus_name
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	player.finished.connect(
		func() -> void:
			if is_instance_valid(player):
				player.queue_free(),
		CONNECT_ONE_SHOT
	)
	player.play()


func _ensure_screen_fx() -> void:
	if _screen_fx == null:
		_screen_fx = GodFeelScreenFXOverlay.new(self)


func _make_inline_context(target_node: Node) -> GodFeelContext:
	var ctx: GodFeelContext = GodFeelContext.new()
	ctx.player = self
	ctx.target = target_node
	ctx.service = self
	ctx.vault = _vault
	return ctx


func _step_hit_stops(real_delta: float) -> void:
	if not _hit_stops.is_empty():
		var max_restore: float = 0.0
		var idx: int = _hit_stops.size() - 1
		while idx >= 0:
			var entry: HitStopEntry = _hit_stops[idx]
			entry.remaining -= real_delta
			if entry.remaining <= 0.0:
				max_restore = maxf(max_restore, entry.restore_duration)
				_hit_stops.remove_at(idx)
			idx -= 1

		if not _hit_stops.is_empty():
			Engine.time_scale = _compute_min_hitstop_scale()
		elif max_restore > 0.0:
			_restoring_time_scale = true
			_restore_from_scale = Engine.time_scale
			_restore_elapsed = 0.0
			_restore_duration = max_restore
		else:
			Engine.time_scale = _pre_hitstop_time_scale
		return

	if _restoring_time_scale:
		_restore_elapsed += real_delta
		var ratio: float = clampf(_restore_elapsed / maxf(_restore_duration, 0.0001), 0.0, 1.0)
		Engine.time_scale = lerpf(_restore_from_scale, _pre_hitstop_time_scale, ratio)
		if ratio >= 1.0:
			_restoring_time_scale = false
			Engine.time_scale = _pre_hitstop_time_scale


func _compute_min_hitstop_scale() -> float:
	var lowest: float = _pre_hitstop_time_scale
	for entry: HitStopEntry in _hit_stops:
		lowest = minf(lowest, entry.time_scale)
	return lowest


func _resolve_preset(preset_id: StringName) -> GodFeelPreset:
	for entry: PresetEntry in _presets:
		if entry.key == preset_id:
			return entry.preset
	var raw_key: String = String(preset_id)
	var candidate: String = raw_key
	if not raw_key.begins_with("res://"):
		candidate = "%s%s.tres" % [BUILTIN_PRESETS_DIR, raw_key]
	if ResourceLoader.exists(candidate):
		var loaded: Resource = load(candidate)
		if loaded is GodFeelPreset:
			var resolved: GodFeelPreset = loaded as GodFeelPreset
			register_preset(preset_id, resolved)
			return resolved
	return null


func _get_active_camera_2d() -> Camera2D:
	var vp: Viewport = get_viewport()
	return vp.get_camera_2d() if vp != null else null


func _get_active_camera_3d() -> Camera3D:
	var vp: Viewport = get_viewport()
	return vp.get_camera_3d() if vp != null else null


func _variant_to_vec2(val: Variant, fallback: Vector2) -> Vector2:
	if val is Vector2:
		@warning_ignore("unsafe_cast")
		return val as Vector2
	if val is Vector3:
		@warning_ignore("unsafe_cast")
		var v3: Vector3 = val as Vector3
		return Vector2(v3.x, v3.y)
	if val is float or val is int:
		@warning_ignore("unsafe_cast")
		var scalar: float = float(val as float)
		return Vector2(scalar, scalar)
	return fallback


func _variant_to_vec3(val: Variant, fallback: Vector3) -> Vector3:
	if val is Vector3:
		@warning_ignore("unsafe_cast")
		return val as Vector3
	if val is Vector2:
		@warning_ignore("unsafe_cast")
		var v2: Vector2 = val as Vector2
		return Vector3(v2.x, v2.y, 0.0)
	if val is float or val is int:
		@warning_ignore("unsafe_cast")
		var scalar: float = float(val as float)
		return Vector3(scalar, scalar, scalar)
	return fallback