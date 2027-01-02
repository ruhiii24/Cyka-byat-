# What: Dedicated 2D & 3D trauma camera shake engine.

# How: Uses FastNoiseLite smooth waves + delta offsets (next - last),
# so follow cameras glide smoothly and always settle back to exact 0.0 drift when trauma hits zero.
class_name GodFeelCameraShaker
extends RefCounted
## Trauma-based FastNoiseLite camera shaker for Camera2D and Camera3D.
##
## Applies delta offsets each tick so follow cameras never drift off-center
## and always settle back to exact 0.0 offset/rotation when trauma decays.


class Shake2DEntry extends RefCounted:
	var camera: Camera2D = null
	var trauma: float = 0.0
	var decay: float = 1.8
	var max_offset: Vector2 = Vector2(18.0, 18.0)
	var max_roll: float = 0.08
	var noise_time: float = 0.0
	var seed_offset: float = 0.0
	var last_offset: Vector2 = Vector2.ZERO
	var last_roll: float = 0.0


class Shake3DEntry extends RefCounted:
	var camera: Camera3D = null
	var trauma: float = 0.0
	var decay: float = 1.8
	var max_offset: Vector3 = Vector3(0.25, 0.25, 0.1)
	var max_rotation: Vector3 = Vector3(0.05, 0.05, 0.08)
	var noise_time: float = 0.0
	var seed_offset: float = 0.0
	var last_offset: Vector3 = Vector3.ZERO
	var last_rotation: Vector3 = Vector3.ZERO


var _noise: FastNoiseLite = FastNoiseLite.new()
var _shakes_2d: Array[Shake2DEntry] = []
var _shakes_3d: Array[Shake3DEntry] = []


func _init() -> void:
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 2.0
	_noise.seed = 4242


## Adds trauma to a 2D camera (stacks safely up to 1.0).
func add_shake_2d(
	cam: Camera2D,
	trauma: float,
	max_offset: Vector2,
	max_roll: float,
	decay: float
) -> void:
	if not is_instance_valid(cam):
		return
	for entry: Shake2DEntry in _shakes_2d:
		if entry.camera == cam:
			entry.trauma = clampf(entry.trauma + maxf(trauma, 0.0), 0.0, 1.0)
			entry.max_offset = max_offset
			entry.max_roll = max_roll
			entry.decay = maxf(decay, 0.05)
			return
	var created: Shake2DEntry = Shake2DEntry.new()
	created.camera = cam
	created.trauma = clampf(maxf(trauma, 0.0), 0.0, 1.0)
	created.max_offset = max_offset
	created.max_roll = max_roll
	created.decay = maxf(decay, 0.05)
	created.seed_offset = randf() * 100.0
	_shakes_2d.append(created)


## Adds trauma to a 3D camera (stacks safely up to 1.0).
func add_shake_3d(
	cam: Camera3D,
	trauma: float,
	max_offset: Vector3,
	max_rotation: Vector3,
	decay: float
) -> void:
	if not is_instance_valid(cam):
		return
	for entry: Shake3DEntry in _shakes_3d:
		if entry.camera == cam:
			entry.trauma = clampf(entry.trauma + maxf(trauma, 0.0), 0.0, 1.0)
			entry.max_offset = max_offset
			entry.max_rotation = max_rotation
			entry.decay = maxf(decay, 0.05)
			return
	var created: Shake3DEntry = Shake3DEntry.new()
	created.camera = cam
	created.trauma = clampf(maxf(trauma, 0.0), 0.0, 1.0)
	created.max_offset = max_offset
	created.max_rotation = max_rotation
	created.decay = maxf(decay, 0.05)
	created.seed_offset = randf() * 100.0
	_shakes_3d.append(created)


## Advances all active 2D and 3D camera shakes using unscaled real-time delta.
func step(real_delta: float) -> void:
	_step_2d(real_delta)
	_step_3d(real_delta)


## Immediately clears all shakes and removes any residual camera offsets.
func reset_all() -> void:
	for entry2d: Shake2DEntry in _shakes_2d:
		if is_instance_valid(entry2d.camera):
			entry2d.camera.offset -= entry2d.last_offset
			entry2d.camera.rotation -= entry2d.last_roll
	_shakes_2d.clear()

	for entry3d: Shake3DEntry in _shakes_3d:
		if is_instance_valid(entry3d.camera):
			entry3d.camera.position -= entry3d.last_offset
			entry3d.camera.rotation -= entry3d.last_rotation
	_shakes_3d.clear()


## Returns active 2D + 3D shake count (useful for diagnostics and tests).
func get_active_count() -> int:
	return _shakes_2d.size() + _shakes_3d.size()


func _step_2d(real_delta: float) -> void:
	var idx: int = _shakes_2d.size() - 1
	while idx >= 0:
		var entry: Shake2DEntry = _shakes_2d[idx]
		if not is_instance_valid(entry.camera):
			_shakes_2d.remove_at(idx)
			idx -= 1
			continue

		entry.trauma = maxf(entry.trauma - entry.decay * real_delta, 0.0)
		entry.noise_time += real_delta * 25.0
		var next_offset: Vector2 = Vector2.ZERO
		var next_roll: float = 0.0

		if entry.trauma > 0.0:
			var power: float = entry.trauma * entry.trauma
			var nx: float = _noise.get_noise_2d(entry.seed_offset, entry.noise_time)
			var ny: float = _noise.get_noise_2d(entry.seed_offset + 31.7, entry.noise_time)
			var nr: float = _noise.get_noise_2d(entry.seed_offset + 73.1, entry.noise_time)
			next_offset = Vector2(entry.max_offset.x * power * nx, entry.max_offset.y * power * ny)
			next_roll = entry.max_roll * power * nr

		entry.camera.offset += next_offset - entry.last_offset
		entry.camera.rotation += next_roll - entry.last_roll
		entry.last_offset = next_offset
		entry.last_roll = next_roll

		if entry.trauma <= 0.0:
			_shakes_2d.remove_at(idx)
		idx -= 1


func _step_3d(real_delta: float) -> void:
	var idx: int = _shakes_3d.size() - 1
	while idx >= 0:
		var entry: Shake3DEntry = _shakes_3d[idx]
		if not is_instance_valid(entry.camera):
			_shakes_3d.remove_at(idx)
			idx -= 1
			continue

		entry.trauma = maxf(entry.trauma - entry.decay * real_delta, 0.0)
		entry.noise_time += real_delta * 25.0
		var next_offset: Vector3 = Vector3.ZERO
		var next_rot: Vector3 = Vector3.ZERO

		if entry.trauma > 0.0:
			var power: float = entry.trauma * entry.trauma
			var t: float = entry.noise_time
			var s: float = entry.seed_offset
			next_offset = Vector3(
				entry.max_offset.x * power * _noise.get_noise_2d(s, t),
				entry.max_offset.y * power * _noise.get_noise_2d(s + 17.3, t),
				entry.max_offset.z * power * _noise.get_noise_2d(s + 37.9, t)
			)
			next_rot = Vector3(
				entry.max_rotation.x * power * _noise.get_noise_2d(s + 53.1, t),
				entry.max_rotation.y * power * _noise.get_noise_2d(s + 71.7, t),
				entry.max_rotation.z * power * _noise.get_noise_2d(s + 97.3, t)
			)

		entry.camera.position += next_offset - entry.last_offset
		entry.camera.rotation += next_rot - entry.last_rotation
		entry.last_offset = next_offset
		entry.last_rotation = next_rot

		if entry.trauma <= 0.0:
			_shakes_3d.remove_at(idx)
		idx -= 1