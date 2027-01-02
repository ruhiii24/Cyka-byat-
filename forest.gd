extends Node3D
# Undergrowth along the forest stretch of the trail: ferns, bushes, mossy rocks and fallen logs.
# Uses its own random seed so the rest of the map does not shift. The trees are placed by main.gd.

const PS1 := preload("res://ps1.gd")
const FERN := Color("56663c")
const BUSH := Color("445f2f")
const MOSS := Color("4f5c45")
const WOOD := Color("5c4430")

var land: Node = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 91
	_ferns()
	for i in 30:
		var p := _spot(4.5, 18.0)
		var r := _rng.randf_range(0.45, 0.9)
		_lump(p + Vector3.UP * r * 0.3, r, PS1.leaf(BUSH.darkened(_rng.randf() * 0.15)))
	for i in 10:
		var p := _spot(3.5, 10.0)
		var r := _rng.randf_range(0.4, 0.9)
		var rock := _lump(p + Vector3.UP * r * 0.15, r, PS1.stone(MOSS))
		var body := StaticBody3D.new()
		var shape := SphereShape3D.new()
		shape.radius = r * 0.8
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		rock.add_child(body)
	# fallen logs lying beside the trail
	for spot in [[Vector2(-7.5, 30.0), 70.0], [Vector2(8.5, 16.0), -35.0], [Vector2(-10.0, 9.0), 20.0]]:
		_log(spot[0], spot[1])


# A point on the forest floor between `near` and `far` metres from the trail.
func _spot(near: float, far: float) -> Vector3:
	for attempt in 40:
		var x := _rng.randf_range(-24.0, 24.0)
		var z := _rng.randf_range(6.0, 39.0)
		var d := float(land.call("trail_distance", x, z))
		if d >= near and d <= far:
			return Vector3(x, float(land.call("height", x, z)), z)
	return Vector3(-20.0, float(land.call("height", -20.0, 20.0)), 20.0)


func _lump(pos: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var ball := SphereMesh.new()
	ball.radius = r
	ball.height = r * 1.4
	ball.radial_segments = 7
	ball.rings = 3
	var mi := MeshInstance3D.new()
	mi.mesh = ball
	mi.material_override = mat
	mi.position = pos
	mi.rotation.y = _rng.randf() * TAU
	mi.visibility_range_end = 45.0
	add_child(mi)
	return mi


func _log(at: Vector2, yaw: float) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(at.x, float(land.call("height", at.x, at.y)) + 0.25, at.y)
	body.rotation_degrees = Vector3(0.0, yaw, 90.0)
	var shape := CylinderShape3D.new()
	shape.radius = 0.32
	shape.height = 3.2
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	var trunk := CylinderMesh.new()
	trunk.bottom_radius = 0.34
	trunk.top_radius = 0.28
	trunk.height = 3.2
	trunk.radial_segments = 8
	trunk.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = trunk
	mi.material_override = PS1.mat(WOOD)
	mi.visibility_range_end = 45.0
	body.add_child(mi)
	add_child(body)


# Each fern is a rosette of seven arching fronds; all of them are drawn in one go.
func _ferns() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 7:
		var a := k * TAU / 7.0
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := out.cross(Vector3.UP) * 0.11
		var mid := out * 0.35 + Vector3.UP * 0.38
		var tip := out * 0.75 + Vector3.UP * 0.18
		for v in [Vector3.ZERO, mid - side, mid + side, mid - side, tip, mid + side]:
			st.add_vertex(v)
	st.generate_normals()
	var frond := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = FERN
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	# sorted into 12 m cells: one drawing for the whole forest could never be culled
	var cells: Dictionary = {}
	for i in 160:
		var p := _spot(2.6, 9.0)
		var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.6, 1.2))
		var key := Vector2i(floori(p.x / 12.0), floori(p.z / 12.0))
		var list: Array = cells.get(key, [])
		list.append(Transform3D(b, p))
		cells[key] = list
	for list: Array in cells.values():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = frond
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i] as Transform3D)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 2   # not drawn in water reflections
		mi.visibility_range_end = 40.0
		add_child(mi)
