## What: The star drag-and-drop node! Developers add a GodFeelPlayer child onto any Player,
## Enemy, Weapon, Coin, or UI Button, stack feedbacks in the Inspector, and call
## $GodFeelPlayer.play().
## Why: Visual designers get Unity Feel’s exact workflow (MMF_Player) natively inside
## Godot—complete with parallel/sequential timing, cooldowns, intensity scaling, signals
## (started, feedback_triggered, finished), and in-editor preview (editor_preview /
## editor_reset).
## When: Attached to any 2D, 3D, or Control/UI scene.
# How:
# Uses a monotonic _play_token counter so if you call play() again before a delayed feedback
# finishes, stale timers from the old run automatically ignore themselves!
# Uses get_tree().create_timer(wait_time, true, false, true) (the last true = ignore
# Engine.time_scale!) so delays never stall during a hit-stop!
# Automatically cleans up timers and state on _exit_tree() so freed nodes never cause errors.
# Benefits: Works identically on Node2D, Node3D, and Control, safe against spam-clicking and
# mid-play queue_free(), and previews right inside the Godot Editor.
# Drawback: If a single node plays 50 different unrelated effects, you’ll want separate
# GodFeelPlayer nodes (e.g., HitFeel, JumpFeel, DeathFeel)—which actually keeps the Scene Tree
# cleaner anyway!

@tool
@icon("res://addons/godfeel/icons/godfeel_player.svg")
class_name GodFeelPlayer
extends Node
## Drag-and-drop stackable game feel player for 2D, 3D, and UI/Control scenes.
##
## Drop this node onto any target, add modular `GodFeelFeedback` resources (or
## assign a reusable `GodFeelPreset`), and call `play()`—or preview live in the
## Godot Inspector using the "Test Feel" button.

signal started
signal feedback_triggered(feedback: GodFeelFeedback)
signal finished

enum PlayMode {
	PARALLEL,
	SEQUENTIAL,
}

## Modular stack of feedbacks played by this node.
@export var feedbacks: Array[GodFeelFeedback] = []
## Optional reusable preset; if set, its feedbacks play alongside inline `feedbacks`.
@export var preset: GodFeelPreset = null
## Optional target node override (defaults to this node's parent when empty).
@export var target_override: NodePath = NodePath("")
## Play all feedbacks together (PARALLEL) or one after another (SEQUENTIAL).
@export var play_mode: PlayMode = PlayMode.PARALLEL
## Base intensity multiplier applied to every `play()` call.
@export_range(0.0, 5.0, 0.05, "or_greater") var global_intensity: float = 1.0
## Minimum real-time seconds between consecutive `play()` calls (0 = no cooldown).
@export_range(0.0, 10.0, 0.01, "or_greater") var cooldown: float = 0.0
## Automatically triggers `play()` once when entering the scene tree at runtime.
@export var play_on_ready: bool = false
## Optional explicit Camera2D override for 2D camera feedbacks.
@export var camera_2d_override: NodePath = NodePath("")
## Optional explicit Camera3D override for 3D camera feedbacks.
@export var camera_3d_override: NodePath = NodePath("")

var _play_token: int = 0
var _is_playing: bool = false
var _last_play_msec: int = -1000000
var _fallback_vault: GodFeelStateVault = GodFeelStateVault.new()
var _tracked_targets: Array[Node] = []


func _ready() -> void:
	if not Engine.is_editor_hint() and play_on_ready:
		play()


func _exit_tree() -> void:
	_play_token += 1
	_is_playing = false
	_tracked_targets.clear()


## Triggers the configured feedback stack (and optional preset).
func play(
	play_intensity: float = 1.0, play_direction: Vector3 = Vector3.ZERO, target_node: Node = null
) -> void:
	_execute_play(play_intensity, play_direction, target_node, false)


## Stops any pending delayed/sequential steps without resetting finished visuals.
func stop() -> void:
	_play_token += 1
	if _is_playing:
		_is_playing = false
		finished.emit()


## Stops playback and restores every modified target property back to baseline.
func reset_state() -> void:
	_play_token += 1
	_is_playing = false
	var vault: GodFeelStateVault = _resolve_vault(Engine.is_editor_hint())
	for tracked: Node in _tracked_targets:
		if is_instance_valid(tracked):
			vault.reset_target(tracked)
	var default_target: Node = get_resolved_target()
	if is_instance_valid(default_target):
		vault.reset_target(default_target)
	_tracked_targets.clear()


## Returns true while a parallel or sequential stack is still in progress.
func is_playing() -> bool:
	return _is_playing


## Resolves the default target node (`target_override` -> parent node).
func get_resolved_target() -> Node:
	if not target_override.is_empty():
		var overridden: Node = get_node_or_null(target_override)
		if is_instance_valid(overridden):
			return overridden
	return get_parent()


## Editor-safe preview invoked by the Inspector "Test Feel" button.
func editor_preview() -> void:
	_execute_play(1.0, Vector3.RIGHT, null, true)


## Editor-safe reset invoked by the Inspector "Reset" button.
func editor_reset() -> void:
	reset_state()


func _execute_play(
	play_intensity: float, play_direction: Vector3, explicit_target: Node, editor_preview_mode: bool
) -> void:
	if not is_inside_tree():
		return

	if not editor_preview_mode and cooldown > 0.0:
		var now_msec: int = Time.get_ticks_msec()
		var elapsed_sec: float = float(now_msec - _last_play_msec) / 1000.0
		if elapsed_sec < cooldown:
			return
	_last_play_msec = Time.get_ticks_msec()

	var active_list: Array[GodFeelFeedback] = _collect_feedbacks()
	if active_list.is_empty():
		return

	_play_token += 1
	var token: int = _play_token
	_is_playing = true

	var context: GodFeelContext = _build_context(
		play_intensity, play_direction, explicit_target, editor_preview_mode, token
	)
	_track_target(context.target)
	started.emit()

	var effective_mode: PlayMode = _resolve_play_mode()
	if effective_mode == PlayMode.SEQUENTIAL:
		_run_sequential(active_list, context, token)
	else:
		_run_parallel(active_list, context, token)


func _run_parallel(items: Array[GodFeelFeedback], context: GodFeelContext, token: int) -> void:
	var max_span: float = 0.0
	for fb: GodFeelFeedback in items:
		if fb == null or not fb.can_trigger():
			continue
		var resolved: Node = context.resolve_target(fb.target_path)
		_track_target(resolved)
		if fb.delay > 0.0:
			var span: float = fb.delay + fb.get_estimated_duration()
			max_span = maxf(max_span, span)
			_run_delayed_feedback(fb, context, token)
		else:
			var runtime_dur: float = fb.run(context)
			feedback_triggered.emit(fb)
			max_span = maxf(max_span, runtime_dur)

	_schedule_finish(max_span, token)


func _run_delayed_feedback(fb: GodFeelFeedback, context: GodFeelContext, token: int) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(fb.delay, true, false, fb.use_unscaled_time)
	await timer.timeout
	if not is_instance_valid(self) or not is_inside_tree() or token != _play_token:
		return
	fb.run(context)
	feedback_triggered.emit(fb)


func _run_sequential(items: Array[GodFeelFeedback], context: GodFeelContext, token: int) -> void:
	for fb: GodFeelFeedback in items:
		if not is_instance_valid(self) or not is_inside_tree() or token != _play_token:
			return
		if fb == null or not fb.can_trigger():
			continue
		var resolved: Node = context.resolve_target(fb.target_path)
		_track_target(resolved)
		if fb.delay > 0.0:
			var delay_timer: SceneTreeTimer = get_tree().create_timer(
				fb.delay, true, false, fb.use_unscaled_time
			)
			await delay_timer.timeout
			if not is_instance_valid(self) or not is_inside_tree() or token != _play_token:
				return
		var runtime_dur: float = fb.run(context)
		feedback_triggered.emit(fb)
		if runtime_dur > 0.0:
			var wait_timer: SceneTreeTimer = get_tree().create_timer(
				runtime_dur, true, false, fb.use_unscaled_time
			)
			await wait_timer.timeout

	if is_instance_valid(self) and is_inside_tree() and token == _play_token:
		_is_playing = false
		finished.emit()


func _schedule_finish(span_seconds: float, token: int) -> void:
	if span_seconds <= 0.0:
		if token == _play_token:
			_is_playing = false
			finished.emit()
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(span_seconds, true, false, true)
	await timer.timeout
	if is_instance_valid(self) and is_inside_tree() and token == _play_token:
		_is_playing = false
		finished.emit()


func _build_context(
	play_intensity: float,
	play_direction: Vector3,
	explicit_target: Node,
	editor_preview_mode: bool,
	token: int
) -> GodFeelContext:
	var ctx: GodFeelContext = GodFeelContext.new()
	ctx.player = self
	ctx.target = explicit_target if is_instance_valid(explicit_target) else get_resolved_target()
	var preset_scale: float = preset.default_intensity if preset != null else 1.0
	ctx.intensity = maxf(global_intensity * preset_scale * play_intensity, 0.0)
	ctx.direction = play_direction
	ctx.is_editor_preview = editor_preview_mode or Engine.is_editor_hint()
	ctx.play_token = token
	ctx.service = _resolve_service(ctx.is_editor_preview)
	ctx.vault = _resolve_vault(ctx.is_editor_preview)

	if not camera_2d_override.is_empty():
		var c2d: Node = get_node_or_null(camera_2d_override)
		if c2d is Camera2D:
			ctx.camera_2d = c2d as Camera2D
	if not camera_3d_override.is_empty():
		var c3d: Node = get_node_or_null(camera_3d_override)
		if c3d is Camera3D:
			ctx.camera_3d = c3d as Camera3D
	return ctx


func _collect_feedbacks() -> Array[GodFeelFeedback]:
	var combined: Array[GodFeelFeedback] = []
	if preset != null:
		for fb: GodFeelFeedback in preset.feedbacks:
			if fb != null:
				combined.append(fb)
	for fb: GodFeelFeedback in feedbacks:
		if fb != null:
			combined.append(fb)
	return combined


func _resolve_play_mode() -> PlayMode:
	if preset != null and feedbacks.is_empty():
		if preset.play_mode == GodFeelPreset.PlayMode.SEQUENTIAL:
			return PlayMode.SEQUENTIAL
		return PlayMode.PARALLEL
	return play_mode


func _resolve_service(editor_preview_mode: bool) -> GodFeelService:
	if editor_preview_mode:
		return null
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return null
	var autoload: Node = tree.root.get_node_or_null("GodFeel")
	if autoload is GodFeelService:
		return autoload as GodFeelService
	return null


func _resolve_vault(editor_preview_mode: bool) -> GodFeelStateVault:
	var svc: GodFeelService = _resolve_service(editor_preview_mode)
	if svc != null:
		var shared_vault: GodFeelStateVault = svc.get_state_vault()
		if shared_vault != null:
			return shared_vault
	return _fallback_vault


func _track_target(target_node: Node) -> void:
	if is_instance_valid(target_node) and not _tracked_targets.has(target_node):
		_tracked_targets.append(target_node)
