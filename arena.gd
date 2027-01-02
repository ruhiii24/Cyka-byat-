extends Node3D
# A broken ring of standing stones round the arena before the gate, open where the trail comes in
# and where the gate stands.

const PS1 := preload("res://ps1.gd")
const STONE := Color("6f7488")
const CENTER := Vector2(0.0, -59.0)
const RADIUS := 10.5
const HEIGHTS := [3.4, 2.1, 4.0, 1.4, 2.8, 3.7, 1.8, 3.0]
const ANGLES := [48.0, 76.0, 104.0, 132.0, 228.0, 256.0, 284.0, 312.0]   # degrees, 0 = toward the beach

var land: Node = null


func _ready() -> void:
	for i in ANGLES.size():
		var a := deg_to_rad(float(ANGLES[i]))
		var p := CENTER + Vector2(sin(a), cos(a)) * RADIUS
		var tall := float(HEIGHTS[i])
		var body := StaticBody3D.new()
		body.position = Vector3(p.x, float(land.call("height", p.x, p.y)) + tall * 0.5 - 0.3, p.y)
		body.rotation.y = a
		body.rotation.z = 0.06 if i % 2 == 0 else -0.05
		var shape := BoxShape3D.new()
		shape.size = Vector3(1.2, tall, 0.8)
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		var mesh := BoxMesh.new()
		mesh.size = shape.size
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = PS1.stone(STONE.darkened(0.15))
		mi.visibility_range_end = 80.0
		body.add_child(mi)
		add_child(body)
