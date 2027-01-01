extends Object
# Tree canopies made of individual leaves. A few meshes are built once and shared by every tree.
# Near trees get many small leaves, far ones fewer and bigger, so a phone can keep up.

const VARIANTS := 3
const NEAR := 24.0          # metres where the detailed canopy hands over to the simple one
# clump centre (above the trunk's middle, for a tree of size 1), radius, share of the leaves
const CLUMPS := [
	[Vector3(0.0, 1.8, 0.0), 1.55, 0.46],
	[Vector3(0.0, 3.0, 0.0), 1.15, 0.24],
	[Vector3(0.95, 2.2, 0.35), 0.85, 0.15],
	[Vector3(-0.85, 2.35, -0.55), 0.85, 0.15],
]
const DETAIL := [[1300, 0.36], [300, 0.72]]   # leaf count and leaf length: near, far

const SHADER := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
uniform vec3 albedo : source_color = vec3(0.24, 0.35, 0.17);
varying vec3 puff;      // direction out of the clump, so the canopy shades as a soft volume
void vertex() {
	puff = NORMAL;
	vec3 at = MODEL_MATRIX[3].xyz + VERTEX;
	float sway = sin(TIME * 1.7 + at.x * 1.9 + at.y * 2.3 + at.z * 1.3) * 0.025;
	VERTEX.x += sway * UV.x;     // the stalk end stays still, the tip moves
	VERTEX.y += sway * 0.5 * UV.x;
	// same vertex snapping as the rest of the island
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	if (clip.w > 0.0001) {
		clip.xy = (floor(clip.xy / clip.w * 150.0 + 0.5) / 150.0) * clip.w;
	}
	POSITION = clip;
}
void fragment() {
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(puff, 0.0)).xyz);
	ALBEDO = albedo * COLOR.rgb;
	EMISSION = ALBEDO * 0.06;
	ROUGHNESS = 1.0;
}
void light() {
	float ndl = clamp((dot(NORMAL, LIGHT) + 0.35) / 1.35, 0.0, 1.0);
	DIFFUSE_LIGHT += ndl * ATTENUATION * LIGHT_COLOR / PI;
	// sun coming through the thin leaves when she looks toward it
	float through = pow(clamp(dot(VIEW, -LIGHT), 0.0, 1.0), 3.0);
	DIFFUSE_LIGHT += through * mix(0.5, 1.0, ATTENUATION) * 2.2 * vec3(1.0, 0.9, 0.45) * LIGHT_COLOR / PI;
}
"""

static var _meshes: Array = []
static var _mats: Array = []

static func add(parent: Node3D, size: float, color: Color, wood: Material) -> void:
	if _meshes.is_empty():
		_build(color)
	var variant := randi() % VARIANTS
	var yaw := randf() * TAU
	var mat: Material = _mats[randi() % _mats.size()]
	for level in 2:
		var mi := MeshInstance3D.new()
		mi.mesh = _meshes[variant][level]
		mi.material_override = mat
		mi.scale = Vector3.ONE * size
		mi.rotation.y = yaw
		if level == 0:
			mi.visibility_range_end = NEAR
		else:
			mi.visibility_range_begin = NEAR
		parent.add_child(mi)
	# a few branches reaching from the trunk into the clumps
	for c in range(1, CLUMPS.size()):
		var from := Vector3(0.0, 0.7, 0.0) * size
		var to: Vector3 = (CLUMPS[c][0] as Vector3).rotated(Vector3.UP, yaw) * size
		var branch := CylinderMesh.new()
		branch.bottom_radius = 0.13 * size
		branch.top_radius = 0.04 * size
		branch.height = from.distance_to(to)
		branch.radial_segments = 5
		branch.rings = 1
		var bi := MeshInstance3D.new()
		bi.mesh = branch
		bi.material_override = wood
		bi.position = (from + to) * 0.5
		bi.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
		parent.add_child(bi)

static func _build(color: Color) -> void:
	var shader := Shader.new()
	shader.code = SHADER
	for shade in [0.0, 0.08, 0.16]:
		var m := ShaderMaterial.new()
		m.shader = shader
		m.set_shader_parameter("albedo", color.lightened(shade))
		_mats.append(m)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for v in VARIANTS:
		var levels: Array = []
		for level in DETAIL:
			levels.append(_canopy(rng, level[0], level[1]))
		_meshes.append(levels)

static func _canopy(rng: RandomNumberGenerator, count: int, length: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	for clump in CLUMPS:
		var centre: Vector3 = clump[0]
		var radius: float = clump[1]
		for i in int(count * float(clump[2])):
			var out := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
			# mostly on the outside of the clump, a few deeper in, a bit flattened top to bottom
			var depth := radius * (1.0 - 0.45 * pow(rng.randf(), 2.0))
			var at := centre + out * depth * Vector3(1.0, 0.85, 1.0)
			# the leaf hangs outward and a little down, turned at random
			var along := (out + Vector3(rng.randfn(), rng.randfn() - 0.6, rng.randfn()) * 0.7).normalized()
			var side := along.cross(out + Vector3(0.01, 1.0, 0.02)).normalized()
			side = side.rotated(along, rng.randf_range(-0.9, 0.9))
			var len_i := length * rng.randf_range(0.75, 1.25)
			var bend := side.cross(along).normalized() * len_i * 0.08
			var light := rng.randf_range(0.75, 1.2) * lerpf(0.75, 1.05, clampf((depth / radius - 0.55) / 0.45, 0.0, 1.0))
			var base := verts.size()
			verts.append_array([at, at + along * len_i * 0.45 + side * len_i * 0.28 + bend,
					at + along * len_i, at + along * len_i * 0.45 - side * len_i * 0.28 + bend])
			for k in 4:
				normals.append(out)
				colors.append(Color(light, light, light * 0.95))
			uvs.append_array([Vector2(0, 0), Vector2(0.5, 0), Vector2(1, 0), Vector2(0.5, 1)])
			index.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
