extends Node3D
# What Ichigo dropped on the forest trail. What it is has not been decided yet, so for now it is
# a small warm glow: give _build() a model and main.gd's ITEM_TEXT a line when it is.

signal found

const PS1 := preload("res://ps1.gd")
const WARM := Color("ffcf4d")
const REACH := 3.0
const PASSED_Z := 27.0       # walking on past it counts too, so the floor can never get stuck

var player: Node3D = null
var _spark: MeshInstance3D = null
var _t := 0.0


func _ready() -> void:
	_build()


func _build() -> void:
	var gem := SphereMesh.new()
	gem.radius = 0.14
	gem.height = 0.36
	gem.radial_segments = 4
	gem.rings = 1
	_spark = MeshInstance3D.new()
	_spark.mesh = gem
	_spark.material_override = PS1.glow(WARM, 1.6)
	_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_spark)
	var lamp := OmniLight3D.new()
	lamp.light_color = WARM
	lamp.light_energy = 1.2
	lamp.omni_range = 4.0
	lamp.position.y = 0.5
	add_child(lamp)


func _process(delta: float) -> void:
	_t += delta
	_spark.position.y = 0.45 + 0.08 * sin(_t * 2.5)
	_spark.rotation.y = _t * 1.6
	if player == null:
		return
	var at := player.global_position
	if at.distance_to(global_position) < REACH or at.z < PASSED_Z:
		found.emit()
		queue_free()
