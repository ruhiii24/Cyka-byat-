extends Node3D
# The climb: a staircase of rock ledges up the face of the cliff, west of the trail. The trail
# itself still goes up the long way, so nobody gets stuck if a jump is missed.

const PS1 := preload("res://ps1.gd")
const ROCK := Color("6f7488")
const MOSS := Color("4f5c45")
const X := -13.0
const SWAY := 1.4            # ledges take turns left and right
const COUNT := 8
const FIRST_Z := -27.0
const STEP_Z := 1.85
const SIZE := 2.3

var land: Node = null


func _ready() -> void:
	var base := float(land.call("height", X, FIRST_Z))
	var top := float(land.call("height", X, -43.0))
	# equal rises, the last one being the step from the highest ledge onto the clifftop;
	# each stays under a single jump (1.17 m)
	var rise := (top - base) / float(COUNT + 1)
	for i in COUNT:
		var x := X + (-SWAY if i % 2 == 0 else SWAY)
		_ledge(x, FIRST_Z - STEP_Z * i, base + rise * (i + 1))


func _ledge(x: float, z: float, y: float) -> void:
	var tall := y + 1.0      # down into the ground, so there is no gap to fall under
	var size := Vector3(SIZE, tall, SIZE * 0.85)
	var body := StaticBody3D.new()
	body.position = Vector3(x, y - tall * 0.5, z)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	_box(body, size, Vector3.ZERO, PS1.stone(ROCK))
	# a thin cap of moss marks where to land
	_box(body, Vector3(size.x * 0.92, 0.06, size.z * 0.92), Vector3(0, tall * 0.5, 0), PS1.mat(MOSS))


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 70.0
	parent.add_child(mi)
