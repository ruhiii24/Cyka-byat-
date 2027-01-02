## What: A tiny "delivery envelope" created every time play() is called.
## Why: Instead of passing 9 messy arguments (target, intensity, dir, cam2d, cam3d, vault,
## service, preview, token) to every single feedback effect, we pack them into one tidy envelope
## (GodFeelContext).
## When: Built fresh inside GodFeelPlayer.play() and passed to every feedback in the stack.
## How: It also includes smart helper methods (resolve_target, resolve_camera_2d,
## resolve_camera_3d) so every feedback automatically finds the right node or active camera
## without repeating boilerplate code!
## Benefits: Super easy to add new context fields in v2.0 (like hit_world_position or attacker)
## without breaking any existing user feedbacks!
## Drawback: Creates one tiny lightweight RefCounted object per play() call (garbage-collected
## automatically with negligible cost).

class_name GodFeelContext
extends RefCounted
## Execution snapshot passed into every `GodFeelFeedback._execute()` call.
##
## Carries the resolved target, intensity multiplier, impact direction, active
## cameras, safe state vault, global service handle, and editor preview flag.

## The `GodFeelPlayer` (or host node) that initiated playback.
var player: Node = null
## The default target node resolved for this playback (e.g., player's parent).
var target: Node = null
## Global intensity scalar multiplied into each feedback's strength (default 1.0).
var intensity: float = 1.0
## Optional impact/knockback direction vector (XY used in 2D/UI, XYZ in 3D).
var direction: Vector3 = Vector3.ZERO
## Optional explicit Camera2D override; auto-resolved from Viewport if null.
var camera_2d: Camera2D = null
## Optional explicit Camera3D override; auto-resolved from Viewport if null.
var camera_3d: Camera3D = null
## Global `GodFeel` service (null only in isolated tests or editor preview).
var service: GodFeelService = null
## Safe state vault used to cache baselines and track delta offsets.
var vault: GodFeelStateVault = null
## True when triggered via the in-editor "Test Feel" Inspector button.
var is_editor_preview: bool = false
## Monotonic playback ID used to cancel stale delayed/sequential callbacks.
var play_token: int = 0


## Resolves the target node for a specific feedback, honoring optional `target_path`.
func resolve_target(target_path: NodePath) -> Node:
	if not target_path.is_empty():
		if is_instance_valid(player):
			var from_player: Node = player.get_node_or_null(target_path)
			if is_instance_valid(from_player):
				return from_player
		if is_instance_valid(target):
			var from_target: Node = target.get_node_or_null(target_path)
			if is_instance_valid(from_target):
				return from_target
	return target if is_instance_valid(target) else null


## Resolves the active `Camera2D` (explicit override -> path -> viewport active camera).
func resolve_camera_2d(camera_path: NodePath = NodePath("")) -> Camera2D:
	if not camera_path.is_empty():
		var by_path: Node = resolve_target(camera_path)
		if by_path is Camera2D:
			return by_path as Camera2D
	if is_instance_valid(camera_2d):
		return camera_2d
	var vp: Viewport = _get_viewport()
	if vp != null:
		return vp.get_camera_2d()
	return null


## Resolves the active `Camera3D` (explicit override -> path -> viewport active camera).
func resolve_camera_3d(camera_path: NodePath = NodePath("")) -> Camera3D:
	if not camera_path.is_empty():
		var by_path: Node = resolve_target(camera_path)
		if by_path is Camera3D:
			return by_path as Camera3D
	if is_instance_valid(camera_3d):
		return camera_3d
	var vp: Viewport = _get_viewport()
	if vp != null:
		return vp.get_camera_3d()
	return null


## Returns a valid SceneTree if either player, target, or service is in the tree.
func get_scene_tree() -> SceneTree:
	if is_instance_valid(player) and player.is_inside_tree():
		return player.get_tree()
	if is_instance_valid(target) and target.is_inside_tree():
		return target.get_tree()
	if is_instance_valid(service) and service.is_inside_tree():
		return service.get_tree()
	return null


## Returns a valid node capable of creating Tweens (`target` preferred, else `player`).
func get_tween_host(resolved_target: Node = null) -> Node:
	if is_instance_valid(resolved_target) and resolved_target.is_inside_tree():
		return resolved_target
	if is_instance_valid(player) and player.is_inside_tree():
		return player
	if is_instance_valid(service) and service.is_inside_tree():
		return service
	return null


func _get_viewport() -> Viewport:
	if is_instance_valid(player) and player.is_inside_tree():
		return player.get_viewport()
	if is_instance_valid(target) and target.is_inside_tree():
		return target.get_viewport()
	if is_instance_valid(service) and service.is_inside_tree():
		return service.get_viewport()
	return null
