# Baseline state cache & active handle/tween lifecycle guard
# What: A "magic locker" that remembers what a character, button, or camera looked like before
# an effect touched it.
# Why: Suppose a player spams a punch button 20 times in 1 second. Normally, scaling a sprite up
# while it’s already scaled up makes it grow permanently giant (called transform drift), or
# leaves it stuck pure white forever!
# When: Every time a visual effect starts, gets interrupted, finishes, or gets reset.
# How: It uses two smart lockers: 1. Baseline Locker (for scale, modulate, zoom, fov) 2. Delta
# Locker (for position and rotation)
# Benefits: 100% spam-proof, drift-free, and automatically cleans up if an enemy dies
# (queue_free()) mid-animation.
# Drawback: Slightly more code than a naive create_tween(), which is why developers install
# GodFeel instead of hand-coding it!

class_name GodFeelStateVault
extends RefCounted
## Safe per-target baseline cache and delta-transform tracker.
##
## Prevents permanent transform drift, stuck hit-flash colors, and null-node
## crashes when feedbacks are spammed rapidly or targets are freed mid-tween.


class BaselineEntry extends RefCounted:
	## Tracks one baseline-restored property channel on a single target node.
	var target_id: int = 0
	var target: Node = null
	var channel: StringName = &""
	var baseline: Variant = null
	var tween: Tween = null
	var restore_fn: Callable = Callable()
	var exit_fn: Callable = Callable()


class DeltaEntry extends RefCounted:
	## Tracks one additive delta-applied channel (e.g. position/rotation kick).
	var target_id: int = 0
	var target: Node = null
	var channel: StringName = &""
	var last_delta: Vector3 = Vector3.ZERO
	var tween: Tween = null
	var apply_step_fn: Callable = Callable()
	var exit_fn: Callable = Callable()


var _baselines: Array[BaselineEntry] = []
var _deltas: Array[DeltaEntry] = []


## Starts or restarts a baseline-restored channel on `target_node`.
## Returns the original untouched baseline value captured on first activation.
func begin_channel(
	target_node: Node,
	channel_name: StringName,
	current_value: Variant,
	restore_callable: Callable
) -> Variant:
	if not is_instance_valid(target_node):
		return current_value

	_prune_invalid()
	var entry: BaselineEntry = _find_baseline(target_node.get_instance_id(), channel_name)
	if entry != null:
		_kill_tween(entry.tween)
		entry.tween = null
		entry.restore_fn = restore_callable
		return entry.baseline

	var created: BaselineEntry = BaselineEntry.new()
	created.target_id = target_node.get_instance_id()
	created.target = target_node
	created.channel = channel_name
	created.baseline = current_value
	created.restore_fn = restore_callable
	created.exit_fn = func() -> void: _evict_baseline_on_exit(created)
	if not target_node.tree_exiting.is_connected(created.exit_fn):
		target_node.tree_exiting.connect(created.exit_fn, CONNECT_ONE_SHOT)
	_baselines.append(created)
	return created.baseline


## Attaches the active Tween for a baseline channel so spam-clicks can cancel it.
func attach_tween(target_node: Node, channel_name: StringName, active_tween: Tween) -> void:
	if not is_instance_valid(target_node):
		return
	var entry: BaselineEntry = _find_baseline(target_node.get_instance_id(), channel_name)
	if entry != null:
		entry.tween = active_tween


## Completes a baseline channel, optionally writing the exact baseline back.
func complete_channel(
	target_node: Node,
	channel_name: StringName,
	restore_baseline: bool = true
) -> void:
	if not is_instance_valid(target_node):
		_prune_invalid()
		return
	var entry: BaselineEntry = _find_baseline(target_node.get_instance_id(), channel_name)
	if entry == null:
		return
	_finish_baseline_entry(entry, restore_baseline)


## Starts or restarts an additive delta channel (safe for moving characters).
## Undoes any leftover offset from an interrupted run before starting fresh.
func begin_delta_channel(
	target_node: Node,
	channel_name: StringName,
	apply_step_callable: Callable
) -> void:
	if not is_instance_valid(target_node):
		return

	_prune_invalid()
	var entry: DeltaEntry = _find_delta(target_node.get_instance_id(), channel_name)
	if entry != null:
		_kill_tween(entry.tween)
		entry.tween = null
		if entry.last_delta != Vector3.ZERO and entry.apply_step_fn.is_valid():
			entry.apply_step_fn.call(-entry.last_delta)
		entry.last_delta = Vector3.ZERO
		entry.apply_step_fn = apply_step_callable
		return

	var created: DeltaEntry = DeltaEntry.new()
	created.target_id = target_node.get_instance_id()
	created.target = target_node
	created.channel = channel_name
	created.apply_step_fn = apply_step_callable
	created.exit_fn = func() -> void: _evict_delta_on_exit(created)
	if not target_node.tree_exiting.is_connected(created.exit_fn):
		target_node.tree_exiting.connect(created.exit_fn, CONNECT_ONE_SHOT)
	_deltas.append(created)


## Attaches the active Tween for a delta channel.
func attach_delta_tween(target_node: Node, channel_name: StringName, active_tween: Tween) -> void:
	if not is_instance_valid(target_node):
		return
	var entry: DeltaEntry = _find_delta(target_node.get_instance_id(), channel_name)
	if entry != null:
		entry.tween = active_tween


## Moves a delta channel to `next_offset` by applying only `(next_offset - last_delta)`.
func update_delta_channel(
	target_node: Node,
	channel_name: StringName,
	next_offset: Vector3
) -> void:
	if not is_instance_valid(target_node):
		return
	var entry: DeltaEntry = _find_delta(target_node.get_instance_id(), channel_name)
	if entry == null:
		return
	var step: Vector3 = next_offset - entry.last_delta
	entry.last_delta = next_offset
	if step != Vector3.ZERO and entry.apply_step_fn.is_valid():
		entry.apply_step_fn.call(step)


## Completes a delta channel, subtracting any leftover offset for exact 0.0 drift.
func complete_delta_channel(target_node: Node, channel_name: StringName) -> void:
	if not is_instance_valid(target_node):
		_prune_invalid()
		return
	var entry: DeltaEntry = _find_delta(target_node.get_instance_id(), channel_name)
	if entry == null:
		return
	_finish_delta_entry(entry)


## Restores all active baseline and delta channels for one target node.
func reset_target(target_node: Node) -> void:
	if not is_instance_valid(target_node):
		_prune_invalid()
		return
	var tid: int = target_node.get_instance_id()
	var matching_baselines: Array[BaselineEntry] = []
	for entry: BaselineEntry in _baselines:
		if entry.target_id == tid:
			matching_baselines.append(entry)
	for entry: BaselineEntry in matching_baselines:
		_finish_baseline_entry(entry, true)

	var matching_deltas: Array[DeltaEntry] = []
	for entry: DeltaEntry in _deltas:
		if entry.target_id == tid:
			matching_deltas.append(entry)
	for entry: DeltaEntry in matching_deltas:
		_finish_delta_entry(entry)


## Restores every active channel across all tracked nodes.
func reset_all() -> void:
	var all_baselines: Array[BaselineEntry] = _baselines.duplicate()
	for entry: BaselineEntry in all_baselines:
		_finish_baseline_entry(entry, true)
	var all_deltas: Array[DeltaEntry] = _deltas.duplicate()
	for entry: DeltaEntry in all_deltas:
		_finish_delta_entry(entry)


## Returns total number of currently active tracked channels (useful for tests).
func get_active_channel_count() -> int:
	_prune_invalid()
	return _baselines.size() + _deltas.size()


func _find_baseline(tid: int, channel_name: StringName) -> BaselineEntry:
	for entry: BaselineEntry in _baselines:
		if entry.target_id == tid and entry.channel == channel_name:
			return entry
	return null


func _find_delta(tid: int, channel_name: StringName) -> DeltaEntry:
	for entry: DeltaEntry in _deltas:
		if entry.target_id == tid and entry.channel == channel_name:
			return entry
	return null


func _finish_baseline_entry(entry: BaselineEntry, restore_baseline: bool) -> void:
	_kill_tween(entry.tween)
	entry.tween = null
	if is_instance_valid(entry.target):
		var has_exit: bool = (
			entry.exit_fn.is_valid()
			and entry.target.tree_exiting.is_connected(entry.exit_fn)
		)
		if has_exit:
			entry.target.tree_exiting.disconnect(entry.exit_fn)
		if restore_baseline and entry.restore_fn.is_valid():
			entry.restore_fn.call(entry.baseline)
	_clear_baseline_refs(entry)
	_baselines.erase(entry)


func _finish_delta_entry(entry: DeltaEntry) -> void:
	_kill_tween(entry.tween)
	entry.tween = null
	if is_instance_valid(entry.target):
		var has_exit: bool = (
			entry.exit_fn.is_valid()
			and entry.target.tree_exiting.is_connected(entry.exit_fn)
		)
		if has_exit:
			entry.target.tree_exiting.disconnect(entry.exit_fn)
		if entry.last_delta != Vector3.ZERO and entry.apply_step_fn.is_valid():
			entry.apply_step_fn.call(-entry.last_delta)
	_clear_delta_refs(entry)
	_deltas.erase(entry)


func _evict_baseline_on_exit(entry: BaselineEntry) -> void:
	_kill_tween(entry.tween)
	entry.tween = null
	_clear_baseline_refs(entry)
	_baselines.erase(entry)


func _evict_delta_on_exit(entry: DeltaEntry) -> void:
	_kill_tween(entry.tween)
	entry.tween = null
	_clear_delta_refs(entry)
	_deltas.erase(entry)


func _clear_baseline_refs(entry: BaselineEntry) -> void:
	entry.exit_fn = Callable()
	entry.restore_fn = Callable()
	entry.target = null
	entry.baseline = null


func _clear_delta_refs(entry: DeltaEntry) -> void:
	entry.exit_fn = Callable()
	entry.apply_step_fn = Callable()
	entry.target = null
	entry.last_delta = Vector3.ZERO


func _prune_invalid() -> void:
	var idx: int = _baselines.size() - 1
	while idx >= 0:
		var entry: BaselineEntry = _baselines[idx]
		if not is_instance_valid(entry.target):
			_kill_tween(entry.tween)
			_clear_baseline_refs(entry)
			_baselines.remove_at(idx)
		idx -= 1

	idx = _deltas.size() - 1
	while idx >= 0:
		var entry: DeltaEntry = _deltas[idx]
		if not is_instance_valid(entry.target):
			_kill_tween(entry.tween)
			_clear_delta_refs(entry)
			_deltas.remove_at(idx)
		idx -= 1


func _kill_tween(active_tween: Tween) -> void:
	if active_tween != null and active_tween.is_valid():
		active_tween.kill()