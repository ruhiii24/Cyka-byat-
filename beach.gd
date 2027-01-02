extends Node3D
# The beach where she starts: the picnic spot from the intro, driftwood, rocks, shells and
# tufts of dune grass. Uses its own random seed so the rest of the map does not shift.

const PS1 := preload("res://ps1.gd")
const RED := Color("7d2f2a")        # the gate's red
const CREAM := Color("9c9a88")      # the pale flower colour
const WOOD := Color("7a5a40")
const ROCK := Color("6f7488")
const DUNE := Color("6f7040")

var land: Node = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 48
	_picnic(Vector3(-3.2, 0.0, 49.5))
	for drift in [[Vector2(7.5, 46.0), 35.0, 2.6], [Vector2(-10.0, 53.0), -20.0, 3.2], [Vector2(12.0, 57.0), 80.0, 2.0]]:
		_driftwood(drift[0], drift[1], drift[2])
	for rock in [[Vector2(-13, 45), 1.1], [Vector2(-15, 47), 0.6], [Vector2(14, 49), 1.4],
			[Vector2(16, 51), 0.7], [Vector2(-7, 61), 0.9], [Vector2(9, 63), 1.2], [Vector2(-18, 56), 1.5]]:
		_boulder(rock[0], rock[1])
	_shells()
	_dune_grass()


func _on_ground(x: float, z: float, up := 0.0) -> Vector3:
	return Vector3(x, float(land.call("height", x, z)) + up, z)


func _mesh(mesh: Mesh, color: Color, pos: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = PS1.mat(color)
	mi.position = pos
	mi.visibility_range_end = 55.0   # small props are not drawn from far away
	(parent if parent != null else self).add_child(mi)
	return mi


func _picnic(at: Vector3) -> void:
	var cloth := Node3D.new()
	cloth.position = _on_ground(at.x, at.z, 0.03)
	cloth.rotation_degrees.y = 18.0
	add_child(cloth)
	var square := BoxMesh.new()
	square.size = Vector3(0.45, 0.04, 0.45)
	for ix in 5:
		for iz in 4:
			_mesh(square, RED if (ix + iz) % 2 == 0 else CREAM,
					Vector3((ix - 2) * 0.45, 0.0, (iz - 1.5) * 0.45), cloth)
	var basket := BoxMesh.new()
	basket.size = Vector3(0.55, 0.3, 0.38)
	_mesh(basket, WOOD, Vector3(-0.7, 0.17, -0.45), cloth)
	var handle := TorusMesh.new()
	handle.inner_radius = 0.19
	handle.outer_radius = 0.23
	handle.rings = 10
	handle.ring_segments = 4
	_mesh(handle, WOOD.darkened(0.25), Vector3(-0.7, 0.32, -0.45), cloth).rotation_degrees.x = 90.0


func _driftwood(at: Vector2, yaw: float, length: float) -> void:
	var body := StaticBody3D.new()
	body.position = _on_ground(at.x, at.y, 0.18)
	body.rotation_degrees = Vector3(0.0, yaw, 90.0)
	var shape := CylinderShape3D.new()
	shape.radius = 0.24
	shape.height = length
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	var log_mesh := CylinderMesh.new()
	log_mesh.bottom_radius = 0.26
	log_mesh.top_radius = 0.19
	log_mesh.height = length
	log_mesh.radial_segments = 7
	log_mesh.rings = 1
	_mesh(log_mesh, WOOD.lightened(0.18), Vector3.ZERO, body)
	var stub := CylinderMesh.new()
	stub.bottom_radius = 0.09
	stub.top_radius = 0.05
	stub.height = 0.6
	stub.radial_segments = 5
	stub.rings = 1
	_mesh(stub, WOOD.lightened(0.18), Vector3(0.24, length * 0.18, 0.0), body).rotation_degrees.z = -55.0


func _boulder(at: Vector2, r: float) -> void:
	var body := StaticBody3D.new()
	body.position = _on_ground(at.x, at.y, r * 0.2)
	var shape := SphereShape3D.new()
	shape.radius = r * 0.85
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)
	var ball := SphereMesh.new()
	ball.radius = r
	ball.height = r * 1.4
	ball.radial_segments = 7
	ball.rings = 3
	var rock := _mesh(ball, ROCK.darkened(0.12), Vector3.ZERO, body)
	rock.material_override = PS1.stone(ROCK.darkened(0.12))
	rock.rotation.y = _rng.randf() * TAU


func _shells() -> void:
	var shell := SphereMesh.new()
	shell.radius = 0.09
	shell.height = 0.07
	shell.radial_segments = 6
	shell.rings = 2
	var spots: Array[Transform3D] = []
	for i in 110:
		var p := _on_ground(_rng.randf_range(-22, 22), _rng.randf_range(46, 68), 0.02)
		if p.y < -3.4:
			continue
		var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(1.0, 1.0, 0.7) * _rng.randf_range(0.6, 1.3))
		spots.append(Transform3D(b, p))
	_scatter(shell, PS1.mat(CREAM.lightened(0.15)), spots)


func _dune_grass() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		var a := k * TAU / 5.0
		var side := Vector3(cos(a), 0.0, sin(a))
		var across := side.cross(Vector3.UP) * 0.03
		st.add_vertex(side * 0.05 - across)
		st.add_vertex(side * 0.05 + across)
		st.add_vertex(side * 0.28 + Vector3.UP * (0.55 + 0.1 * (k % 2)))
	st.generate_normals()
	var blades := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = DUNE
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var spots: Array[Transform3D] = []
	# in clumps along the back and sides of the beach, never on the open middle
	for i in 26:
		var x := _rng.randf_range(7, 24) * (1.0 if i % 2 == 0 else -1.0)
		var z := _rng.randf_range(41, 55)
		for j in 5:
			var p := _on_ground(x + _rng.randf_range(-1.0, 1.0), z + _rng.randf_range(-1.0, 1.0))
			if p.y < 0.0:
				continue
			spots.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * _rng.randf_range(0.7, 1.4)), p))
	_scatter(blades, mat, spots)


func _scatter(mesh: Mesh, mat: Material, spots: Array[Transform3D]) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, spots[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 45.0
	mi.layers = 2
	add_child(mi)
