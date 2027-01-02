extends Node
# A real (planar) reflection for the water: a second camera, mirrored under the surface, draws the
# scene into a small picture that the water shader lays over itself. One camera serves both waters:
# the pond when she is near it, the sea when she is down on the beach. It runs at half size and
# skips grass and flowers, so a phone can afford it.

const RANGE := 24.0                      # metres from the pond where the reflection switches on
const LAYERS := 0xFFFFF & ~(2 | 4)       # everything except grass/shells (2) and the water (4)
const BEACH_Z := 34.0                    # south of this she is on the shore
const SEA_Y := -4.0                      # the sea's height (_add_sea in main.gd)

var center := Vector3.ZERO               # middle of the water surface
var water: ShaderMaterial = null
var sea: ShaderMaterial = null
var _view := SubViewport.new()
var _cam := Camera3D.new()


func _ready() -> void:
	process_priority = 100               # after the game camera has moved this frame
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	_cam.cull_mask = LAYERS
	_cam.far = 80.0
	_view.add_child(_cam)
	_cam.current = true
	water.set_shader_parameter("mirror", _view.get_texture())
	sea.set_shader_parameter("mirror", _view.get_texture())


func _process(_delta: float) -> void:
	var main := get_viewport().get_camera_3d()
	var at_pond := main != null and main.global_position.distance_to(center) < RANGE
	# under the sea counts too, on whichever side of the island she went in
	var at_sea := main != null and not at_pond \
			and (main.global_position.z > BEACH_Z or main.global_position.y < SEA_Y)
	var on := at_pond or at_sea
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	water.set_shader_parameter("mirror_on", 1.0 if at_pond else 0.0)
	sea.set_shader_parameter("mirror_on", 1.0 if at_sea else 0.0)
	if not on:
		return
	var level := center.y if at_pond else SEA_Y
	var want := Vector2i(get_viewport().get_visible_rect().size * 0.5)
	if _view.size != want:
		_view.size = want
	var t := main.global_transform
	var x := t.basis.x
	var y := t.basis.y
	var z := t.basis.z
	# position and axes flipped through the water plane; "up" is negated again so the camera
	# is not inside out, which is why the shader reads the picture upside down
	_cam.global_transform = Transform3D(
			Basis(Vector3(x.x, -x.y, x.z), Vector3(-y.x, y.y, -y.z), Vector3(z.x, -z.y, z.z)),
			Vector3(t.origin.x, 2.0 * level - t.origin.y, t.origin.z))
	_cam.fov = main.fov
	_cam.keep_aspect = main.keep_aspect
	_cam.near = main.near
