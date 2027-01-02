# What: Fires off sparks, dust puffs, confetti, or blood bursts!

# Why: Supports all 4 Godot particle types (GPUParticles2D, CPUParticles2D, GPUParticles3D,
# CPUParticles3D)—either triggering a particle node already sitting in your scene,
# OR spawning a one-shot particle .tscn at the hit spot and auto-deleting it after free_delay
# seconds so memory never leaks!

# How: When spawning a scene, it attaches to the target’s parent (so if the enemy explodes and
# disappears,
# the sparks finish flying cleanly in the world instead of vanishing mid-air!).

# Drawback: Spawning brand-new GPUParticles scenes for the very first time on Web/Mobile can
# briefly compile a shader—for super-busy bullet-hell games,
# reusing an existing particle node (particle_node_path) is faster.

@tool
class_name GFParticles
extends GodFeelFeedback
## Triggers existing 2D/3D GPU/CPU particles or spawns auto-cleaned one-shot scenes.

## Path to an existing GPUParticles2D/3D or CPUParticles2D/3D node.
@export var particle_node_path: NodePath = NodePath("")
## Optional particle scene to instantiate at the target's position.
@export var spawn_scene: PackedScene = null
## Position offset applied when spawning `spawn_scene` (XY for 2D, XYZ for 3D).
@export var spawn_offset: Vector3 = Vector3.ZERO
## Automatically deletes spawned particle scenes after `free_delay` seconds.
@export var auto_free_spawned: bool = true
## Real-time seconds before a spawned particle scene is freed.
@export_range(0.1, 30.0, 0.1, "or_greater") var free_delay: float = 2.0
## Restarts existing one-shot particle emitters cleanly on every trigger.
@export var restart_existing: bool = true


func get_estimated_duration() -> float:
	if spawn_scene != null and auto_free_spawned:
		return maxf(free_delay, 0.1)
	return 0.0


func _execute(context: GodFeelContext) -> float:
	var triggered_any: bool = false
	var lifetime: float = 0.0

	if not particle_node_path.is_empty():
		var existing: Node = context.resolve_target(particle_node_path)
		if is_instance_valid(existing):
			lifetime = maxf(lifetime, _trigger_particle_node(existing))
			triggered_any = true

	if spawn_scene != null:
		var spawned_dur: float = _spawn_particles(context)
		lifetime = maxf(lifetime, spawned_dur)
		triggered_any = true

	if not triggered_any:
		var fallback: Node = context.resolve_target(target_path)
		if is_instance_valid(fallback):
			lifetime = maxf(lifetime, _trigger_particle_node(fallback))
	return lifetime


func _trigger_particle_node(node: Node) -> float:
	if node is GPUParticles2D:
		var p: GPUParticles2D = node as GPUParticles2D
		if restart_existing:
			p.restart()
		p.emitting = true
		return p.lifetime
	if node is CPUParticles2D:
		var p: CPUParticles2D = node as CPUParticles2D
		if restart_existing:
			p.restart()
		p.emitting = true
		return p.lifetime
	if node is GPUParticles3D:
		var p: GPUParticles3D = node as GPUParticles3D
		if restart_existing:
			p.restart()
		p.emitting = true
		return p.lifetime
	if node is CPUParticles3D:
		var p: CPUParticles3D = node as CPUParticles3D
		if restart_existing:
			p.restart()
		p.emitting = true
		return p.lifetime
	return 0.0


func _spawn_particles(context: GodFeelContext) -> float:
	var target: Node = context.resolve_target(target_path)
	var parent_host: Node = _resolve_spawn_parent(target, context)
	if not is_instance_valid(parent_host):
		return 0.0

	var instance: Node = spawn_scene.instantiate()
	if instance == null:
		return 0.0
	parent_host.add_child(instance)
	_align_spawned_transform(instance, target)

	var max_life: float = _trigger_recursive(instance)
	if auto_free_spawned:
		var cleanup_wait: float = maxf(free_delay, max_life)
		_schedule_cleanup(instance, cleanup_wait, context)
		return cleanup_wait
	return max_life


func _resolve_spawn_parent(target: Node, context: GodFeelContext) -> Node:
	if is_instance_valid(target) and is_instance_valid(target.get_parent()):
		return target.get_parent()
	if is_instance_valid(context.player) and is_instance_valid(context.player.get_parent()):
		return context.player.get_parent()
	return context.get_tween_host(target)


func _align_spawned_transform(instance: Node, target: Node) -> void:
	if instance is Node2D and target is Node2D:
		var i2d: Node2D = instance as Node2D
		var t2d: Node2D = target as Node2D
		i2d.global_position = t2d.global_position + Vector2(spawn_offset.x, spawn_offset.y)
	elif instance is Node3D and target is Node3D:
		var i3d: Node3D = instance as Node3D
		var t3d: Node3D = target as Node3D
		i3d.global_position = t3d.global_position + spawn_offset


func _trigger_recursive(node: Node) -> float:
	var max_life: float = _trigger_particle_node(node)
	for child: Node in node.get_children():
		max_life = maxf(max_life, _trigger_recursive(child))
	return max_life


func _schedule_cleanup(instance: Node, wait_sec: float, context: GodFeelContext) -> void:
	var tree: SceneTree = context.get_scene_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(wait_sec, true, false, true)
	timer.timeout.connect(
		func() -> void:
			if is_instance_valid(instance):
				instance.queue_free(),
		CONNECT_ONE_SHOT
	)
