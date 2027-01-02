extends Node3D
# The pond's dressing: lily pads with a few flowers, reeds along the shore and mossy rocks at the
# water's edge. The stepping-stone crossing down the middle is left clear. Uses its own random
# seed so the rest of the map does not shift. The water and the stones are made by main.gd.

const PS1 := preload("res://ps1.gd")
const CENTER := Vector2(0.0, -8.0)
const WATER_Y := -0.125            # the top of the water disc
const EDGE := 7.7                  # just inside the disc's rim
const CROSSING := 2.4              # half width kept clear for the stepping stones
const PAD := Color("445f2f")
const REED := Color("56663c")
const HEAD := Color("5c4430")
const PINK := Color("8a4a5c")
const CREAM := Color("9c9a88")
const MOSS := Color("4f5c45")

var land: Node = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 17
	_lilies()
	_reeds()
	_rocks()


# Where the shore comes out of the water along this bearing, as a distance from the middle.
func _waterline(angle: float) -> float:
	var d := 4.0
	while d < EDGE:
		var p := CENTER + Vector2(cos(angle), sin(angle)) * d
		if float(land.call("height", p.x, p.y)) > WATER_Y:
			return d
		d += 0.2
	return EDGE


# A bearing and shore point clear of the crossing.
func _shore(inset: float) -> Vector3:
	for attempt in 40:
		var a := _rng.randf() * TAU
		var d := _waterline(a) - inset
		var p := CENTER + Vector2(cos(a), sin(a)) * d
		if absf(p.x) > CROSSING + 1.0:
			return Vector3(p.x, float(land.call("height", p.x, p.y)), p.y)
	return Vector3(CENTER.x - 6.0, WATER_Y, CENTER.y)


func _lilies() -> void:
	# one pad: a flat disc with a wedge cut out of it, one metre across
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 9:
		var a := 0.5 + k * (TAU - 0.5) / 9.0
		var b := 0.5 + (k + 1) * (TAU - 0.5) / 9.0
		for v in [Vector3.ZERO, Vector3(cos(a), 0, sin(a)) * 0.5, Vector3(cos(b), 0, sin(b)) * 0.5]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var pads: Array[Transform3D] = []
	var flowers: Array[Vector3] = []
	for cluster in 9:
		# clusters take turns left and right of the stones
		var side := -1.0 if cluster % 2 == 0 else 1.0
		var middle := CENTER + Vector2(side * _rng.randf_range(3.2, 5.0), _rng.randf_range(-4.0, 4.0))
		for i in _rng.randi_range(3, 6):
			var p := middle + Vector2(_rng.randf_range(-0.9, 0.9), _rng.randf_range(-0.9, 0.9))
			var off := p - CENTER
			if absf(p.x) < CROSSING or off.length() > _waterline(off.angle()) - 0.5:
				continue
			var at := Vector3(p.x, WATER_Y + 0.012 + pads.size() * 0.0002, p.y)
			var turn := Basis(Vector3.UP, _rng.randf() * TAU)
			pads.append(Transform3D(turn.scaled(Vector3.ONE * _rng.randf_range(0.45, 0.85)), at))
			if i == 0 and cluster % 3 != 2:
				flowers.append(at)
	_scatter(st.commit(), PAD, pads)

	var bud := CylinderMesh.new()
	bud.top_radius = 0.14
	bud.bottom_radius = 0.03
	bud.height = 0.12
	bud.radial_segments = 6
	bud.rings = 1
	var pink: Array[Transform3D] = []
	var cream: Array[Transform3D] = []
	for i in flowers.size():
		var t := Transform3D(Basis.IDENTITY, flowers[i] + Vector3.UP * 0.07)
		if i % 2 == 0:
			pink.append(t)
		else:
			cream.append(t)
	_scatter(bud, PINK, pink)
	_scatter(bud, CREAM, cream)


func _reeds() -> void:
	# a blade: a thin triangle, one metre tall, standing on its base
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(-0.025, 0, 0), Vector3(0.025, 0, 0), Vector3(0, 1, 0)]:
		st.set_normal(Vector3.BACK)
		st.add_vertex(v)
	var blades: Array[Transform3D] = []
	var heads: Array[Transform3D] = []
	for clump in 16:
		var middle := _shore(0.5)
		for i in 11:
			var x := middle.x + _rng.randf_range(-0.35, 0.35)
			var z := middle.z + _rng.randf_range(-0.35, 0.35)
			var base := Vector3(x, float(land.call("height", x, z)), z)
			var tall := _rng.randf_range(0.7, 1.4)
			var lean := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, _rng.randf_range(-0.18, 0.18))
			blades.append(Transform3D(lean * Basis.from_scale(Vector3(1, tall, 1)), base))
			if i < 3:
				# the brown cattail heads ride near the top of the tallest stems
				heads.append(Transform3D(lean, base + lean.y * tall * 0.9))
	_scatter(st.commit(), REED, blades)
	var head := CylinderMesh.new()
	head.top_radius = 0.04
	head.bottom_radius = 0.04
	head.height = 0.22
	head.radial_segments = 5
	head.rings = 1
	_scatter(head, HEAD, heads)


func _rocks() -> void:
	for i in 12:
		var at := _shore(0.1)
		var r := _rng.randf_range(0.3, 0.75)
		var ball := SphereMesh.new()
		ball.radius = r
		ball.height = r * 1.3
		ball.radial_segments = 7
		ball.rings = 3
		var rock := MeshInstance3D.new()
		rock.mesh = ball
		rock.material_override = PS1.stone(MOSS.darkened(_rng.randf() * 0.15))
		rock.position = at + Vector3.UP * r * 0.15
		rock.rotation.y = _rng.randf() * TAU
		rock.visibility_range_end = 45.0
		add_child(rock)
		var body := StaticBody3D.new()
		var shape := SphereShape3D.new()
		shape.radius = r * 0.8
		var col := CollisionShape3D.new()
		col.shape = shape
		body.add_child(col)
		rock.add_child(body)


# Draws every copy of one small mesh in a single go.
func _scatter(mesh: Mesh, color: Color, xforms: Array[Transform3D]) -> void:
	if xforms.is_empty():
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = 2   # not drawn in the pond reflection
	mi.visibility_range_end = 45.0
	add_child(mi)
