extends CharacterBody3D
# Chibi third-person character with walking, jump + far double-jump, landing roll, particles,
# and raycast-based ledge climbing.
# PC: WASD/arrows move, Space jump (again in the air = double jump), mouse look, Esc frees mouse.
# Mobile: the on-screen joystick and jump button from touch_controls.gd.
#
# The body is the user's Rukia GLB, rigged with a real Skeleton3D (see the *rigged.glb files).
# Animations are built in code by anim_lib.gd, the kimono hem is driven by hem_cloth.gd,
# and blinking / mood are the overlays in face.gd. Idle long enough and she sits down.

signal emoted(id: String)

const SPEED := 5.0
const JUMP_VELOCITY := 6.5
const DOUBLE_JUMP_VELOCITY := 7.0
const DOUBLE_JUMP_PUSH := 10.0     # horizontal speed of the second jump: this is what makes it go far
const GRAVITY := 18.0
const GROUND_ACCEL := 60.0
const AIR_ACCEL := 14.0
const FAR_AIR_ACCEL := 2.5         # after a double jump you keep your momentum
const COYOTE_TIME := 0.12
const JUMP_BUFFER := 0.12
const ROLL_MIN_FALL_SPEED := 6.0   # land harder than this and you roll (every normal jump qualifies)
const ROLL_TIME := 0.38
const TURN_SPEED := 12.0
const REACH := 0.8
const CHEST_Y := 1.0
const HEAD_Y := 1.8
const MAX_LEDGE_Y := 2.3
const FALL_Y := -8.0

# --- Parkour: wall run and wall slide ---
const WALL_PROBE := 0.8        # how far ahead she looks for a wall
const WALL_SLIDE_FALL := 2.4   # sliding down a wall is slow and controlled, not a free fall
const WALL_STICK := 0.9        # push into the wall so she does not drift off it
const WALL_RUN_TIME := 1.15    # how long her feet can keep her up before she starts to slide
const WALL_RUN_SPEED := 6.4
const WALL_RUN_GRAVITY := 5.0
const WALL_JUMP_UP := 6.8
const WALL_JUMP_OUT := 7.2
const WALL_COOLDOWN := 0.22    # stops her re-grabbing the same wall right after a kick-off

const SIT_AFTER := 8.0            # seconds of standing still before she sits down
const RUN_SPEED := 4.2
const EMOTES := ["wave", "dance", "cheer", "heart"]
const COMBO_WINDOW := 0.9        # how soon a second slash turns into the backhand cut

const DUST := Color("f4ecda")

var touch: Node = null             # set by main.gd
var cam_yaw := 0.0
var cam_pitch := -0.3
var climbing := false
var rolling := false
var far_jump := false
var jumps_used := 0
var coyote_t := 0.0
var buffer_t := 0.0
var touch_jump := false
var knockback := Vector3.ZERO   # set by hollows when they shove her
var knock_t := 0.0
var wall_mode := ""             # "" | "run" | "slide"
var wall_n := Vector3.ZERO      # outward normal of the wall she is on
var wall_t := 0.0
var wall_cd := 0.0

# The two Rukia GLB outfits (school uniform at the start, reaper after the cat hands over the sword).
const OUT_SCALE := 1.6
const OUT_FEET := 0.04
var outfit_holder: Node3D
var outfits := {}
var outfit := "school"
var sword: Node3D = null
var outfit_t := 0.0

var model: Node3D       # faces the move direction (yaw)
var roll_pivot: Node3D  # rotates for the landing roll, centred on the body
var rig: Node3D         # the primitive fallback body, hidden once the GLB is in
var shadow: MeshInstance3D
var pivot: Node3D
var roll_tween: Tween
var walk_t := 0.0
var idle_t := 0.0

var _state := ""
var _combo := 0                 # which slash the next SLASH press plays
var _combo_t := 0.0
var _emote := ""
var _sitting := false
var _idle_time := 0.0
var _lock_t := 0.0
var _mood := ""

var fx_run: CPUParticles3D
var fx_jump: CPUParticles3D
var fx_djump: CPUParticles3D
var fx_land: CPUParticles3D
var fx_grab: CPUParticles3D
var fx_climb: CPUParticles3D

const PS1 := preload("res://ps1.gd")
const Anim := preload("res://anim_lib.gd")

func _ready() -> void:
	add_to_group("player")
	_setup_input()

	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.4
	cap.height = 1.6
	cs.shape = cap
	cs.position.y = 0.8
	add_child(cs)

	_build_model()
	_build_outfits()
	_build_shadow()
	_build_fx()

	pivot = Node3D.new()
	pivot.position.y = 1.4
	add_child(pivot)
	var cam := Camera3D.new()
	cam.position.z = 3.7
	cam.fov = 60.0
	pivot.add_child(cam)

	if touch != null:
		touch.jump_pressed.connect(func(): touch_jump = true)
		touch.look_moved.connect(_on_touch_look)
	if touch == null or not touch.enabled:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func bump(dir: Vector3, force := 8.0) -> void:
	knockback = dir * force
	knock_t = 0.32
	velocity.y = maxf(velocity.y, 4.2)
	jumps_used = mini(jumps_used, 1)

func _on_touch_look(d: Vector2) -> void:
	cam_yaw -= d.x * 0.005
	cam_pitch = clampf(cam_pitch - d.y * 0.005, -1.2, 0.4)

# --- Model --------------------------------------------------------------------

func _mat(c: Color) -> ShaderMaterial:
	return PS1.mat(c)

func _part(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.scale = scl
	parent.add_child(mi)
	return mi

func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b

func _ball() -> SphereMesh:
	return SphereMesh.new()

func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	return c

func _build_model() -> void:
	# Kept as a fallback in case an outfit ever fails to load; it is hidden when the GLB is in.
	model = Node3D.new()
	add_child(model)
	roll_pivot = Node3D.new()
	roll_pivot.position.y = 0.8
	model.add_child(roll_pivot)
	rig = Node3D.new()
	rig.scale = Vector3.ONE * 0.8
	rig.position.y = -0.8
	roll_pivot.add_child(rig)
	_part(rig, _box(0.55, 0.5, 0.38), Color("e9cba3"), Vector3(0, 0.92, 0))
	_part(rig, _box(0.58, 0.28, 0.4), Color("1d1d21"), Vector3(0, 0.62, 0))

# --- Outfits, rig and animations ------------------------------------------------

func _build_outfits() -> void:
	outfit_holder = Node3D.new()
	outfit_holder.rotation.y = PI   # the GLBs face +Z, this controller's forward is -Z
	outfit_holder.position.y = OUT_FEET + 0.5 * OUT_SCALE - 0.8
	roll_pivot.add_child(outfit_holder)
	rig.visible = false
	for entry in [["school", "res://rukia_school_rigged.glb"], ["reaper", "res://rukia_reaper_rigged.glb"]]:
		var body: Node3D = (load(entry[1]) as PackedScene).instantiate()
		body.scale = Vector3.ONE * OUT_SCALE
		body.visible = entry[0] == outfit
		outfit_holder.add_child(body)
		outfits[entry[0]] = _rig_body(entry[0], body)
	_play("idle", 0.0)

func _rig_body(id: String, body: Node3D) -> Dictionary:
	var record := {"body": body, "skel": null, "anim": null, "cloth": null, "face": null}
	var skel := _find_skeleton(body)
	if skel == null:
		return record
	_clean_hem_weights(body, skel)
	_paint(body)
	record["skel"] = skel
	record["anim"] = Anim.make_player(body, skel, _biped_clips())
	# The kimono stays one weighted mesh: hem_cloth.gd swings the skirt bones it already has
	# instead of cutting the garment into a second mesh, which left holes at the waist.
	var hem: Node = preload("res://hem_cloth.gd").new()
	body.add_child(hem)
	hem.call("build", skel)
	record["cloth"] = hem
	var holder := BoneAttachment3D.new()
	holder.bone_name = "head"
	skel.add_child(holder)
	var face: Node = preload("res://face.gd").new()
	holder.add_child(face)
	face.setup({
		"eye_l": Vector3(-0.057, 0.291, 0.126),
		"eye_r": Vector3(0.057, 0.291, 0.126),
		"eye_size": Vector2(0.052, 0.052),
		"mouth": Vector3(0.0, 0.242, 0.139),
		"mouth_w": 0.026,
		"skin": Color("f2d6c6"),
	}, skel, "head")
	record["face"] = face
	return record

# --- Cloth separation ---------------------------------------------------------------
# The GLB was welded into one surface: the robe's hip shares vertices with the hands resting
# against it, the sleeve shares vertices with the chest, and a lining under the hem is skinned
# to the feet. Shared vertices mean shared weights, so a swinging hand dragged a sheet of hip
# fabric after it, and every stride threw the foot-weighted lining out through the skirt as
# needles. The garment pieces are separate in reality, so they are separated here:
#
#  - the lining under the hem takes the weights of the cloth it lies against, so it moves with
#    the skirt instead of the boots;
#  - the sleeve and cuff cloth is cut loose from the robe along the seam between their bones,
#    and each side keeps only its own bones, so the arm can no longer pull the dress;
#  - the garment seam (armhole and the sleeve's inner edge) is sewn shut again by giving both
#    copies there the same weights, so it cannot open and there is nothing to stretch across it;
#    the open armhole edges are capped, so the armpit stays closed instead of showing through.
#
# Cutting copies the shared vertices; no triangle is moved or removed, so the model at rest is
# the same shape it was modelled as. The legs are deliberately left welded to the skirt: the
# hem is one continuous piece of cloth and cutting it there tore the skirt off her shins.
const CLOTH_ARM_BONES := [
	"shoulder.L", "upper_arm.L", "forearm.L", "hand.L", "sleeve.L",
	"shoulder.R", "upper_arm.R", "forearm.R", "hand.R", "sleeve.R",
]
const SKIRT_BONES := ["skirt.L", "skirt.R", "skirt.F", "skirt.B"]
const LIMB_BONES := ["thigh.L", "shin.L", "foot.L", "thigh.R", "shin.R", "foot.R"]
# The hand and forearm cloth lies against the robe at rest, and the hand swings most of a metre
# across the run cycle. Sewing that boundary back together ties the hand's cloth to the hips', so
# the seam is left open for these rings around the hands: the pieces slide over each other there
# instead of one dragging the other.
const HAND_BONES := ["hand.L", "forearm.L", "hand.R", "forearm.R"]
const HAND_RINGS := 6          # rings of cloth around the hands left unsewn, see _weld_seam
# The boundary is closed again: both copies of a seam vertex take the robe's weights, so the cut
# line follows the body and the sleeve's own cloth is what moves with the arm.
const LINING_REACH := 0.006    # a lining vertex this close to cloth belongs to that cloth
const LINING_CELL := 0.006     # spatial bucket size for that search
const LINING_SHARE := 0.9      # how purely limb-bound a vertex has to be to count as lining

func _clean_hem_weights(body: Node, skel: Skeleton3D) -> void:
	var n := skel.get_bone_count()
	var arm := PackedByteArray()
	var skirt := PackedByteArray()
	var limb := PackedByteArray()
	var hands := PackedByteArray()
	arm.resize(n)
	skirt.resize(n)
	limb.resize(n)
	hands.resize(n)
	var has_arm := false
	var has_limb := false
	for name in CLOTH_ARM_BONES:
		var i := skel.find_bone(name)
		if i >= 0:
			arm[i] = 1
			has_arm = true
	for name in SKIRT_BONES:
		var i := skel.find_bone(name)
		if i >= 0:
			skirt[i] = 1
	for name in LIMB_BONES:
		var i := skel.find_bone(name)
		if i >= 0:
			limb[i] = 1
			has_limb = true
	for name in HAND_BONES:
		var i := skel.find_bone(name)
		if i >= 0:
			hands[i] = 1
	if not has_arm and not has_limb:
		return
	for c in body.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		var src := mi.mesh as ArrayMesh
		if src == null or src.get_surface_count() == 0:
			continue
		var out := ArrayMesh.new()
		var touched := false
		for s in src.get_surface_count():
			var arrays := src.surface_get_arrays(s)
			var bones := arrays[Mesh.ARRAY_BONES] as PackedInt32Array
			if bones != null and bones.size() >= 8:
				# The packed arrays inside this Array are edited in place by the helpers.
				if _dress_hem_lining(arrays, skirt, limb):
					touched = true
				if _disjoint_arm_cloth(arrays, arm, skirt, hands):
					touched = true
				if _seal_armpit_holes(arrays):
					touched = true
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out.surface_set_material(s, src.surface_get_material(s))
		if touched:
			mi.mesh = out

func _dress_hem_lining(arrays: Array, skirt: PackedByteArray, limb: PackedByteArray) -> bool:
	# The inside of the hem is a second layer of cloth skinned almost entirely to the feet, and
	# some hem vertices are half-skinned to the shins. Both make the hem fly out past the boots
	# when she runs. A limb-bound vertex that lies within a few millimetres of skirt-bound cloth
	# is that lining, and it takes the cloth's weights; a vertex that already rides the skirt at
	# all loses its leg share. Nothing else is touched.
	var src_verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones := arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights := arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	if src_verts == null or bones == null or weights == null:
		return false
	var verts := src_verts.size()
	if bones.size() != verts * 4 or weights.size() != verts * 4:
		return false
	var on_skirt := PackedFloat32Array()
	var on_limb := PackedFloat32Array()
	on_skirt.resize(verts)
	on_limb.resize(verts)
	var any := false
	for v in verts:
		var s := 0.0
		var l := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			if b < 0 or b >= skirt.size():
				continue
			if skirt[b] == 1:
				s += weights[v * 4 + k]
			elif limb[b] == 1:
				l += weights[v * 4 + k]
		on_skirt[v] = s
		on_limb[v] = l
		if s > 0.05 or l > LINING_SHARE:
			any = true
	if not any:
		return false
	var changed := false
	# Bucket the skirt-bound vertices so the lining can find the cloth it lies on.
	var cells := {}
	for v in verts:
		if on_skirt[v] <= 0.5:
			continue
		var key := _cell(src_verts[v])
		if cells.has(key):
			(cells[key] as PackedInt32Array).append(v)
		else:
			var bucket := PackedInt32Array()
			bucket.append(v)
			cells[key] = bucket
	for v in verts:
		if on_skirt[v] > 0.05 and on_limb[v] > 0.05:
			# Half on the cloth, half on the leg: the leg share is dropped, the cloth keeps it.
			var total := 0.0
			for k in 4:
				var b := bones[v * 4 + k]
				if b >= 0 and b < limb.size() and limb[b] == 1:
					weights[v * 4 + k] = 0.0
				total += weights[v * 4 + k]
			if total > 0.0:
				for k in 4:
					weights[v * 4 + k] = weights[v * 4 + k] / total
				changed = true
		elif on_limb[v] > LINING_SHARE:
			var near := _nearest_in_cells(cells, src_verts, src_verts[v], LINING_REACH)
			if near >= 0:
				for k in 4:
					bones[v * 4 + k] = bones[near * 4 + k]
					weights[v * 4 + k] = weights[near * 4 + k]
				changed = true
	return changed

func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / LINING_CELL), floori(p.y / LINING_CELL), floori(p.z / LINING_CELL))

func _nearest_in_cells(cells: Dictionary, src: PackedVector3Array, at: Vector3, reach: float) -> int:
	var base := _cell(at)
	var best := -1
	var best_d := reach * reach
	for dx in 3:
		for dy in 3:
			for dz in 3:
				var key := base + Vector3i(dx - 1, dy - 1, dz - 1)
				if not cells.has(key):
					continue
				for i in cells[key] as PackedInt32Array:
					var d := at.distance_squared_to(src[i])
					if d < best_d:
						best_d = d
						best = i
	return best

func _disjoint_arm_cloth(arrays: Array, arm: PackedByteArray, skirt: PackedByteArray, hand_bones: PackedByteArray) -> bool:
	var index := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
	var src_verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var bones := arrays[Mesh.ARRAY_BONES] as PackedInt32Array
	var weights := arrays[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array
	if index == null or src_verts == null or bones == null or weights == null:
		return false
	var verts := src_verts.size()
	if index.size() < 3 or bones.size() != verts * 4 or weights.size() != verts * 4:
		return false
	var tris := index.size() / 3
	# A vertex is arm cloth when the arm bones outweigh everything else it rides, unless it is
	# also riding a skirt panel: that is robe fabric that happened to catch a sleeve weight.
	var is_arm := PackedByteArray()
	is_arm.resize(verts)
	var mixed := false
	for v in verts:
		var on_arm := 0.0
		var on_skirt := 0.0
		var on_rest := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			var w := weights[v * 4 + k]
			if b < 0 or b >= arm.size() or w <= 0.0:
				continue
			if arm[b] == 1:
				on_arm += w
			else:
				on_rest += w
			if skirt[b] == 1:
				on_skirt += w
		if on_arm > on_rest + 0.0001 and on_skirt < 0.2:
			is_arm[v] = 1
			mixed = true
	if not mixed:
		return false
	# How many rings of cloth sit between this vertex and the hand: 0 on the hand cloth itself,
	# HAND_RINGS out in the sleeve. Used to keep the seam open around the hands.
	var dist := PackedInt32Array()
	dist.resize(verts)
	dist.fill(HAND_RINGS + 1)
	for v in verts:
		var on_hand := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			if b >= 0 and b < hand_bones.size() and hand_bones[b] == 1:
				on_hand += weights[v * 4 + k]
		if on_hand > 0.5:
			dist[v] = 0
	for step in HAND_RINGS:
		var next := dist.duplicate()
		for t in tris:
			var near := false
			for k in 3:
				if dist[index[t * 3 + k]] <= step:
					near = true
			if not near:
				continue
			for k in 3:
				var v := index[t * 3 + k]
				if next[v] > step + 1:
					next[v] = step + 1
		dist = next
	# A triangle belongs to the piece most of its corners belong to; one with corners in both
	# pieces stays on the robe, so the robe never loses a triangle.
	var tri_arm := PackedByteArray()
	tri_arm.resize(tris)
	var split := false
	for t in tris:
		var n := is_arm[index[t * 3]] + is_arm[index[t * 3 + 1]] + is_arm[index[t * 3 + 2]]
		if n >= 2:
			tri_arm[t] = 1
			split = true
	if not split:
		return false
	# Copy the shared corners once per piece, then bind each copy to that piece's bones.
	var map := PackedInt32Array()
	map.resize(verts * 2)
	map.fill(-1)
	var from := PackedInt32Array()
	var label_of := PackedByteArray()
	var count := 0
	for t in tris:
		var l := tri_arm[t]
		for k in 3:
			var v := index[t * 3 + k]
			var key := v * 2 + l
			if map[key] < 0:
				map[key] = count
				from.append(v)
				label_of.append(l)
				count += 1
	if count == verts:
		return false
	var nv := PackedVector3Array()
	nv.resize(count)
	for i in count:
		nv[i] = src_verts[from[i]]
	var normals_present := arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array
	var tangents_present := arrays[Mesh.ARRAY_TANGENT] is PackedFloat32Array
	var colors_present := arrays[Mesh.ARRAY_COLOR] is PackedColorArray
	var uv_present := arrays[Mesh.ARRAY_TEX_UV] is PackedVector2Array
	var uv2_present := arrays[Mesh.ARRAY_TEX_UV2] is PackedVector2Array
	var src_n := PackedVector3Array()
	var src_t := PackedFloat32Array()
	var src_c := PackedColorArray()
	var src_uv := PackedVector2Array()
	var src_uv2 := PackedVector2Array()
	var nn := PackedVector3Array()
	var nt := PackedFloat32Array()
	var nc := PackedColorArray()
	var nuv := PackedVector2Array()
	var nuv2 := PackedVector2Array()
	if normals_present:
		src_n = arrays[Mesh.ARRAY_NORMAL]
		nn.resize(count)
	if tangents_present:
		src_t = arrays[Mesh.ARRAY_TANGENT]
		nt.resize(count * 4)
	if colors_present:
		src_c = arrays[Mesh.ARRAY_COLOR]
		nc.resize(count)
	if uv_present:
		src_uv = arrays[Mesh.ARRAY_TEX_UV]
		nuv.resize(count)
	if uv2_present:
		src_uv2 = arrays[Mesh.ARRAY_TEX_UV2]
		nuv2.resize(count)
	var nb := PackedInt32Array()
	nb.resize(count * 4)
	var nw := PackedFloat32Array()
	nw.resize(count * 4)
	var has_weights := PackedByteArray()
	has_weights.resize(count)
	for i in count:
		var v := from[i]
		if normals_present:
			nn[i] = src_n[v]
		if tangents_present:
			for k in 4:
				nt[i * 4 + k] = src_t[v * 4 + k]
		if colors_present:
			nc[i] = src_c[v]
		if uv_present:
			nuv[i] = src_uv[v]
		if uv2_present:
			nuv2[i] = src_uv2[v]
		# An arm copy keeps the arm bones, a robe copy keeps everything else. That is what stops
		# a hand from dragging the hip it was welded to.
		var keep := 0.0
		for k in 4:
			var b := bones[v * 4 + k]
			var w := weights[v * 4 + k]
			nb[i * 4 + k] = b
			var mismatched := b >= 0 and b < arm.size() and (arm[b] == 1) != (label_of[i] == 1)
			if mismatched:
				w = 0.0
			nw[i * 4 + k] = w
			keep += w
		if keep > 0.0:
			for k in 4:
				nw[i * 4 + k] = nw[i * 4 + k] / keep
			has_weights[i] = 1
		else:
			# No bone of its own piece yet. Fixed up per triangle below, so it never ends up
			# unskinned and never reaches for the other piece's bones.
			for k in 4:
				nw[i * 4 + k] = weights[v * 4 + k]
	_coherent_corners(nb, nw, has_weights, index, tri_arm, tris, map)
	var seam := _seam_edges(index, tri_arm, tris, is_arm)
	var ni := PackedInt32Array()
	ni.resize(index.size())
	for t in tris:
		var l := tri_arm[t]
		for k in 3:
			ni[t * 3 + k] = map[index[t * 3 + k] * 2 + l]
	# The cut seam is shut again by giving both copies of a seam vertex the robe side's weights, so
	# the cut line moves with the body and no strip is pulled across it. Around the hands it is
	# left open on purpose: there the hand's cloth and the robe's are two layers lying against
	# each other, and sewing them ties the swing of the hand to the hip.
	for key in seam:
		if dist[key.x] < HAND_RINGS or dist[key.y] < HAND_RINGS:
			continue
		_weld_seam(nb, nw, map, key.x)
		_weld_seam(nb, nw, map, key.y)
	arrays[Mesh.ARRAY_VERTEX] = nv
	if normals_present:
		arrays[Mesh.ARRAY_NORMAL] = nn
	if tangents_present:
		arrays[Mesh.ARRAY_TANGENT] = nt
	if colors_present:
		arrays[Mesh.ARRAY_COLOR] = nc
	if uv_present:
		arrays[Mesh.ARRAY_TEX_UV] = nuv
	if uv2_present:
		arrays[Mesh.ARRAY_TEX_UV2] = nuv2
	arrays[Mesh.ARRAY_BONES] = nb
	arrays[Mesh.ARRAY_WEIGHTS] = nw
	arrays[Mesh.ARRAY_INDEX] = ni
	return true

func _coherent_corners(bones: PackedInt32Array, weights: PackedFloat32Array, has_weights: PackedByteArray, index: PackedInt32Array, tri_arm: PackedByteArray, tris: int, map: PackedInt32Array) -> void:
	# A triangle can be mostly one piece while one corner rides only the other: the cuff sharing a
	# corner with the hip, for instance. That corner then follows the wrong half, and the triangle
	# it belongs to is pulled across her whole body as she runs. Such a corner takes the weights
	# of the triangle's other corners instead, so each triangle moves as a single piece.
	for t in tris:
		var l := tri_arm[t]
		var c0 := map[index[t * 3] * 2 + l]
		var c1 := map[index[t * 3 + 1] * 2 + l]
		var c2 := map[index[t * 3 + 2] * 2 + l]
		var corners := [c0, c1, c2]
		for a in 3:
			var dst: int = corners[a]
			if dst < 0 or has_weights[dst] == 1:
				continue
			for b in 3:
				var src: int = corners[b]
				if b == a or src < 0 or has_weights[src] == 0:
					continue
				for k in 4:
					bones[dst * 4 + k] = bones[src * 4 + k]
					weights[dst * 4 + k] = weights[src * 4 + k]
				has_weights[dst] = 1
				break

func _seam_edges(index: PackedInt32Array, tri_arm: PackedByteArray, tris: int, is_arm: PackedByteArray) -> Array:
	# Edges with a sleeve triangle on one side and a robe triangle on the other: the stitch line
	# the split just opened. Each vertex already exists twice, once bound to each piece. Every arm
	# triangle has an arm corner on each of its edges, so skipping edges with no arm corner keeps
	# the scan off the rest of the body without missing a seam.
	var open := {}
	var seam := []
	for t in tris:
		for e in 3:
			var a := index[t * 3 + e]
			var b := index[t * 3 + (e + 1) % 3]
			if is_arm[a] == 0 and is_arm[b] == 0:
				continue
			var key := Vector2i(mini(a, b), maxi(a, b))
			if open.has(key):
				if open[key] != tri_arm[t]:
					seam.append(key)
				open.erase(key)
			else:
				open[key] = tri_arm[t]
	return seam

func _weld_seam(bones: PackedInt32Array, weights: PackedFloat32Array, map: PackedInt32Array, v: int) -> void:
	# The two copies of a seam vertex move as a single point, so the split boundary cannot open
	# and nothing has to stretch across it. The robe copy's weights are the ones both take: the
	# sleeve's own cloth is what follows the arm, never the skirt.
	var src := map[v * 2]
	var dst := map[v * 2 + 1]
	if src < 0 or dst < 0:
		return
	for k in 4:
		bones[dst * 4 + k] = bones[src * 4 + k]
		weights[dst * 4 + k] = weights[src * 4 + k]

# --- Armpit seal ----------------------------------------------------------------
# The sleeve is a shell that meets the robe only along the armhole seam, and the robe is hollow:
# there is no body inside it, so a slit under the shoulder looks straight through the character.
# After the split the seam is welded, but the model also arrives with a few unsewn openings
# around the armhole, and those are capped here with a fan of cloth. The caps sit inside the
# garment, so they are only ever seen as lining.
const ARMPIT_X := 0.05       # wider than this from the spine is shoulder, not neckline
const ARMPIT_Y0 := -0.06     # between these heights: above the cuff, below the jaw
const ARMPIT_Y1 := 0.13
const ARMPIT_MIN_LOOP := 6   # ignore slivers and a single missing triangle

func _seal_armpit_holes(arrays: Array) -> bool:
	var index := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
	var verts := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
	if index == null or verts == null or index.size() < 9:
		return false
	var tris := index.size() / 3
	# Only the shoulder band is scanned (with a margin), otherwise this walks every edge on the
	# body to find a handful of holes.
	var near := PackedByteArray()
	near.resize(verts.size())
	for v in verts.size():
		var p := verts[v]
		if absf(p.x) > 0.02 and p.y > ARMPIT_Y0 - 0.05 and p.y < ARMPIT_Y1 + 0.05:
			near[v] = 1
	var count := {}
	for t in tris:
		for e in 3:
			var a := index[t * 3 + e]
			var b := index[t * 3 + (e + 1) % 3]
			if a < 0 or b < 0 or a >= verts.size() or b >= verts.size():
				continue
			if near[a] == 0 and near[b] == 0:
				continue
			var key := Vector2i(mini(a, b), maxi(a, b))
			count[key] = count.get(key, 0) + 1
	var adj := {}
	for key in count:
		if count[key] != 1:
			continue
		if not adj.has(key.x):
			adj[key.x] = []
		if not adj.has(key.y):
			adj[key.y] = []
		(adj[key.x] as Array).append(key.y)
		(adj[key.y] as Array).append(key.x)
	var seen := {}
	var extra := PackedInt32Array()
	for start in adj:
		if seen.has(start):
			continue
		var loop: Array = []
		var prev := -1
		var cur: int = start
		var closed := false
		while true:
			seen[cur] = true
			loop.append(cur)
			var ring: Array = adj[cur]
			if ring.size() != 2:
				break
			var nxt: int = ring[0] if ring[0] != prev else ring[1]
			if nxt == start:
				closed = loop.size() >= ARMPIT_MIN_LOOP
				break
			if seen.has(nxt):
				break
			prev = cur
			cur = nxt
		if not closed:
			continue
		var inside := true
		for v in loop:
			var p := verts[v]
			if absf(p.x) < ARMPIT_X or p.y < ARMPIT_Y0 or p.y > ARMPIT_Y1:
				inside = false
				break
		if not inside:
			continue
		# A fan from one rim vertex: no new vertices, so the cap inherits the rim's skin and UVs.
		for i in range(1, loop.size() - 1):
			extra.append(loop[0]); extra.append(loop[i]); extra.append(loop[i + 1])
		for i in range(1, loop.size() - 1):
			extra.append(loop[0]); extra.append(loop[i + 1]); extra.append(loop[i])
	if extra.is_empty():
		return false
	var out := index.duplicate()
	out.append_array(extra)
	arrays[Mesh.ARRAY_INDEX] = out
	return true

func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var found := _find_skeleton(c)
		if found != null:
			return found
	return null

func _paint(body: Node3D) -> void:
	# The imported outfits keep their painted atlas through the character material: sharp filtering,
	# smooth normals and rim light. The island's PS1 material turned her near-black cloth into one
	# flat silhouette, which is the one place the 1998 look had to give way.
	_paint_walk(body)

func _paint_walk(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			for i in mi.mesh.get_surface_count():
				var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
				if src != null and src.albedo_texture != null:
					mi.set_surface_override_material(i, PS1.char_mat(src.albedo_texture))
	for c in n.get_children():
		_paint_walk(c)

func _current() -> Dictionary:
	return outfits.get(outfit, {})

func set_outfit(name: String) -> void:
	if not outfits.has(name):
		return
	outfit = name
	for k in outfits:
		var rec: Dictionary = outfits[k]
		(rec["body"] as Node3D).visible = (k == name)
		var anim := rec["anim"] as AnimationPlayer
		if anim != null:
			anim.stop()
	_state = ""
	_play("idle", 0.0)
	_hold_sword()

func _play(clip: String, blend := 0.18) -> void:
	var rec := _current()
	var anim := rec.get("anim", null) as AnimationPlayer
	if anim == null or not anim.has_animation(clip):
		return
	if _state == clip and anim.is_playing():
		return
	anim.play(clip, blend)
	_state = clip

func _face() -> Node:
	return _current().get("face", null)

func _set_mood(m: String) -> void:
	if _mood == m:
		return
	_mood = m
	var f := _face()
	if f != null:
		f.call("set_mood", m)

func give_sword() -> void:
	if sword != null:
		return
	sword = preload("res://sword.gd").new()
	sword.set("player", self)
	sword.set("enabled", true)
	_hold_sword()

func _hand_holder(rec: Dictionary) -> Node3D:
	# A BoneAttachment3D rides on hand.R, so the katana inherits every wrist and elbow rotation the
	# clips produce. Each outfit has its own skeleton, so each one gets its own holder.
	if rec.get("hand", null) != null:
		return rec["hand"] as Node3D
	var skel := rec.get("skel", null) as Skeleton3D
	if skel == null or skel.find_bone("hand.R") < 0:
		return null
	var hold := BoneAttachment3D.new()
	hold.name = "HandHold"
	hold.bone_name = "hand.R"
	skel.add_child(hold)
	rec["hand"] = hold
	return hold

func _hold_sword() -> void:
	if sword == null:
		return
	var hold := _hand_holder(_current())
	if hold == null or sword.get_parent() == hold:
		return
	if sword.get_parent() != null:
		sword.get_parent().remove_child(sword)
	hold.add_child(sword)
	# The hand bone's local +Y runs down her fingers, so leaving the katana in that basis laid it flat
	# and shot the blade backwards through her hips. Half a turn about the hand's X puts the blade
	# straight up out of the fist with the handle hanging below it, and a little more leans it back
	# off her hair. Every attack clip then swings it from there.
	var upright := Basis(Vector3.RIGHT, PI + 0.15)
	sword.transform = Transform3D(upright * Basis(Vector3.UP, -0.12), Vector3.ZERO)

func swing(id: String) -> void:
	# sword.gd calls this when a skill fires. The body clip is an attack pose, and _lock_t stops the
	# idle/walk logic cutting it off half way through.
	var rec := _current()
	var anim := rec.get("anim", null) as AnimationPlayer
	var clip := "atk_" + id
	if id == "slash":
		# Two cuts alternate while the combo window is open, so mashing SLASH reads as a
		# right-then-left pair instead of the same swing twice.
		clip = "atk_slash2" if _combo == 1 else "atk_slash"
		_combo = 1 - _combo
		_combo_t = COMBO_WINDOW
	if anim == null or not anim.has_animation(clip):
		return
	_sitting = false
	_emote = ""
	rolling = false
	_state = clip
	_lock_t = maxf(anim.get_animation(clip).length - 0.05, 0.12)
	anim.play(clip, 0.06)

# --- Emotes ---------------------------------------------------------------------

func play_emote(id: String) -> bool:
	if not EMOTES.has(id) or climbing or not is_on_floor():
		return false
	_sitting = false
	_emote = id
	_lock_t = 0.0
	_set_mood("happy")
	_play("emote_" + id, 0.15)
	emoted.emit(id)
	return true

# --- Animation ------------------------------------------------------------------

func _biped_clips() -> Dictionary:
	var Z := Vector3.ZERO
	return {
		"idle": {"len": 2.6, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Z], [1.3, Vector3(0, -0.008, 0)], [2.6, Z]]},
			{"bone": "chest", "rot": [[0.0, Z], [1.3, Vector3(1.6, 0, 0)], [2.6, Z]]},
			{"bone": "head", "rot": [[0.0, Z], [0.9, Vector3(1.0, 5.0, 1.2)], [1.9, Vector3(-1.0, -4.0, -1.0)], [2.6, Z]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Z], [1.3, Vector3(2.0, 0, 2.0)], [2.6, Z]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Z], [1.3, Vector3(2.0, 0, -2.0)], [2.6, Z]]},
		]},
		"walk": {"len": 0.86, "loop": true, "tracks": [
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-24, 0, 0)], [0.43, Vector3(22, 0, 0)], [0.86, Vector3(-24, 0, 0)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(22, 0, 0)], [0.43, Vector3(-24, 0, 0)], [0.86, Vector3(22, 0, 0)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(6, 0, 0)], [0.22, Vector3(46, 0, 0)], [0.5, Vector3(8, 0, 0)], [0.86, Vector3(6, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(34, 0, 0)], [0.43, Vector3(6, 0, 0)], [0.68, Vector3(46, 0, 0)], [0.86, Vector3(34, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(18, 0, 3)], [0.43, Vector3(-18, 0, 3)], [0.86, Vector3(18, 0, 3)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-18, 0, -3)], [0.43, Vector3(18, 0, -3)], [0.86, Vector3(-18, 0, -3)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(-14, 0, 0)], [0.86, Vector3(-14, 0, 0)]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-14, 0, 0)], [0.86, Vector3(-14, 0, 0)]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.012, 0)], [0.215, Vector3(0, 0.022, 0)], [0.43, Vector3(0, -0.012, 0)], [0.645, Vector3(0, 0.022, 0)], [0.86, Vector3(0, -0.012, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(2, 6, 0)], [0.43, Vector3(2, -6, 0)], [0.86, Vector3(2, 6, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, -4, 0)], [0.43, Vector3(0, 4, 0)], [0.86, Vector3(0, -4, 0)]]},
		]},
		# A kimono reaches her ankles, so the run cannot be the usual knee-to-the-chest sprint: a
		# 42 degree thigh lift drove her knee straight through the front panel and left the shin
		# hanging out of the robe at every other phase. The stride is a quick scissor instead - short
		# steps, a fast 0.54 s cycle, bent elbows - and the skirt keeps covering her legs.
		"run": {"len": 0.54, "loop": true, "tracks": [
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-26, 0, 0)], [0.27, Vector3(24, 0, 0)], [0.54, Vector3(-26, 0, 0)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(24, 0, 0)], [0.27, Vector3(-26, 0, 0)], [0.54, Vector3(24, 0, 0)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(16, 0, 0)], [0.14, Vector3(58, 0, 0)], [0.35, Vector3(20, 0, 0)], [0.54, Vector3(16, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(46, 0, 0)], [0.27, Vector3(16, 0, 0)], [0.41, Vector3(58, 0, 0)], [0.54, Vector3(46, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(27, 0, 4)], [0.27, Vector3(-25, 0, 4)], [0.54, Vector3(27, 0, 4)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-25, 0, -4)], [0.27, Vector3(27, 0, -4)], [0.54, Vector3(-25, 0, -4)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(-52, 0, 0)], [0.54, Vector3(-52, 0, 0)]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-52, 0, 0)], [0.54, Vector3(-52, 0, 0)]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.012, 0)], [0.135, Vector3(0, 0.022, 0)], [0.27, Vector3(0, -0.012, 0)], [0.405, Vector3(0, 0.022, 0)], [0.54, Vector3(0, -0.012, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(8, 6, 0)], [0.27, Vector3(8, -6, 0)], [0.54, Vector3(8, 6, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(-5, -4, 0)], [0.27, Vector3(-5, 4, 0)], [0.54, Vector3(-5, -4, 0)]]},
		]},
		"jump": {"len": 0.45, "loop": false, "tracks": [
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-34, 0, 0)], [0.3, Vector3(-14, 0, 0)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-24, 0, 0)], [0.3, Vector3(-6, 0, 0)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(44, 0, 0)], [0.3, Vector3(18, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(36, 0, 0)], [0.3, Vector3(14, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-96, 0, 22)], [0.3, Vector3(-60, 0, 26)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-96, 0, -22)], [0.3, Vector3(-60, 0, -26)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(-20, 0, 0)], [0.3, Vector3(-12, 0, 0)]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-20, 0, 0)], [0.3, Vector3(-12, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(6, 0, 0)], [0.3, Vector3(2, 0, 0)]]},
		]},
		"fall": {"len": 0.5, "loop": true, "tracks": [
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-16, 0, 6)], [0.5, Vector3(-8, 0, 8)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(6, 0, -8)], [0.5, Vector3(0, 0, -6)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(24, 0, 0)], [0.5, Vector3(16, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(30, 0, 0)], [0.5, Vector3(22, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-30, 0, 62)], [0.5, Vector3(-20, 0, 70)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-30, 0, -62)], [0.5, Vector3(-20, 0, -70)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(-4, 0, 0)], [0.5, Vector3(-2, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(-8, 0, 0)], [0.5, Vector3(-4, 0, 0)]]},
		]},
		"land": {"len": 0.24, "loop": false, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.1, 0)], [0.24, Vector3(0, -0.02, 0)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-26, 0, 4)], [0.24, Vector3(-4, 0, 2)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-26, 0, -4)], [0.24, Vector3(-4, 0, -2)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(38, 0, 0)], [0.24, Vector3(8, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(38, 0, 0)], [0.24, Vector3(8, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(14, 0, 0)], [0.24, Vector3(1, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-26, 0, 26)], [0.24, Vector3(0, 0, 2)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-26, 0, -26)], [0.24, Vector3(0, 0, -2)]]},
		]},
		"climb": {"len": 0.62, "loop": true, "tracks": [
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-150, 0, 10)], [0.31, Vector3(-110, 0, 10)], [0.62, Vector3(-150, 0, 10)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-110, 0, -10)], [0.31, Vector3(-150, 0, -10)], [0.62, Vector3(-110, 0, -10)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-40, 0, 0)], [0.31, Vector3(-10, 0, 0)], [0.62, Vector3(-40, 0, 0)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-10, 0, 0)], [0.31, Vector3(-40, 0, 0)], [0.62, Vector3(-10, 0, 0)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(50, 0, 0)], [0.62, Vector3(50, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(30, 0, 0)], [0.62, Vector3(30, 0, 0)]]},
		]},
		"sit_down": {"len": 0.5, "loop": false, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(0, -0.2, -0.03)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(-84, 0, 4)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(-84, 0, -4)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(86, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(86, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(6, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 0, 0)], [0.5, Vector3(-2, 0, 0)]]},
		]},
		"sit_idle": {"len": 3.2, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.2, -0.03)], [1.6, Vector3(0, -0.207, -0.03)], [3.2, Vector3(0, -0.2, -0.03)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-84, 0, 4)]], },
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-84, 0, -4)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(86, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(86, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(6, 0, 0)], [1.6, Vector3(8, 0, 0)], [3.2, Vector3(6, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(-2, 0, 0)], [1.0, Vector3(-4, 3, 0)], [2.2, Vector3(-1, -3, 0)], [3.2, Vector3(-2, 0, 0)]]},
		]},
		"stand_up": {"len": 0.36, "loop": false, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.2, -0.03)], [0.36, Vector3(0, 0, 0)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-84, 0, 4)], [0.36, Vector3(-6, 0, 2)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-84, 0, -4)], [0.36, Vector3(-6, 0, -2)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(86, 0, 0)], [0.36, Vector3(10, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(86, 0, 0)], [0.36, Vector3(10, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(6, 0, 0)], [0.36, Vector3(0, 0, 0)]]},
		]},
		"emote_wave": {"len": 1.6, "loop": false, "tracks": [
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-40, 0, -30)], [0.25, Vector3(-20, 0, -150)], [0.5, Vector3(-20, 0, -128)], [0.75, Vector3(-20, 0, -152)], [1.0, Vector3(-20, 0, -128)], [1.25, Vector3(-20, 0, -150)], [1.6, Vector3(-40, 0, -30)]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.3, Vector3(-6, 0, -24)], [1.2, Vector3(-6, 0, -18)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 0, 0)], [0.4, Vector3(-4, 0, 9)], [1.3, Vector3(-4, 0, 9)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(0, 0, 0)], [0.4, Vector3(0, 0, 5)], [1.3, Vector3(0, 0, 5)], [1.6, Vector3(0, 0, 0)]]},
		]},
		"emote_dance": {"len": 2.4, "loop": true, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.03, 0)], [0.3, Vector3(0, 0.04, 0)], [0.6, Vector3(0, -0.03, 0)], [0.9, Vector3(0, 0.04, 0)], [1.2, Vector3(0, -0.03, 0)], [1.5, Vector3(0, 0.04, 0)], [1.8, Vector3(0, -0.03, 0)], [2.1, Vector3(0, 0.04, 0)], [2.4, Vector3(0, -0.03, 0)]]},
			{"bone": "hips", "rot": [[0.0, Vector3(0, -12, -6)], [0.6, Vector3(0, 12, 6)], [1.2, Vector3(0, -12, -6)], [1.8, Vector3(0, 12, 6)], [2.4, Vector3(0, -12, -6)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-40, 0, 130)], [0.6, Vector3(-150, 0, 30)], [1.2, Vector3(-40, 0, 130)], [1.8, Vector3(-150, 0, 30)], [2.4, Vector3(-40, 0, 130)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-150, 0, -30)], [0.6, Vector3(-40, 0, -130)], [1.2, Vector3(-150, 0, -30)], [1.8, Vector3(-40, 0, -130)], [2.4, Vector3(-150, 0, -30)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(-30, 0, 0)]], },
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-30, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 10, 6)], [0.6, Vector3(0, -10, -6)], [1.2, Vector3(0, 10, 6)], [1.8, Vector3(0, -10, -6)], [2.4, Vector3(0, 10, 6)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-14, 0, 6)], [0.6, Vector3(6, 0, 6)], [1.2, Vector3(-14, 0, 6)], [1.8, Vector3(6, 0, 6)], [2.4, Vector3(-14, 0, 6)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(6, 0, -6)], [0.6, Vector3(-14, 0, -6)], [1.2, Vector3(6, 0, -6)], [1.8, Vector3(-14, 0, -6)], [2.4, Vector3(6, 0, -6)]]},
		]},
		"emote_cheer": {"len": 1.2, "loop": false, "tracks": [
			{"bone": "hips", "pos": [[0.0, Vector3.ZERO], [0.2, Vector3(0, 0.08, 0)], [0.5, Vector3(0, 0, 0)], [1.2, Vector3.ZERO]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.2, Vector3(-30, 0, 155)], [0.8, Vector3(-30, 0, 150)], [1.2, Vector3(0, 0, 0)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.2, Vector3(-30, 0, -155)], [0.8, Vector3(-30, 0, -150)], [1.2, Vector3(0, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 0, 0)], [0.2, Vector3(-10, 0, 0)], [0.8, Vector3(-8, 0, 0)], [1.2, Vector3(0, 0, 0)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.25, Vector3(-16, 0, 4)], [0.6, Vector3(0, 0, 0)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.25, Vector3(-16, 0, -4)], [0.6, Vector3(0, 0, 0)]]},
		]},
		"emote_heart": {"len": 1.6, "loop": false, "tracks": [
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.35, Vector3(-46, 0, 40)], [1.2, Vector3(-46, 0, 38)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.35, Vector3(-46, 0, -40)], [1.2, Vector3(-46, 0, -38)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(0, 0, 0)], [0.35, Vector3(-84, 0, -20)], [1.2, Vector3(-80, 0, -20)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(0, 0, 0)], [0.35, Vector3(-84, 0, 20)], [1.2, Vector3(-80, 0, 20)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "chest", "rot": [[0.0, Vector3(0, 0, 0)], [0.4, Vector3(4, 0, 0)], [1.2, Vector3(4, 0, 0)], [1.6, Vector3(0, 0, 0)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 0, 0)], [0.4, Vector3(-6, 0, 12)], [1.2, Vector3(-6, 0, 10)], [1.6, Vector3(0, 0, 0)]]},
		]},
		"atk_slash": {"len": 0.55, "loop": false, "tracks": [
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-30, 10, -34)], [0.12, Vector3(-118, -18, -96)], [0.22, Vector3(-58, 10, -26)], [0.32, Vector3(20, 24, 36)], [0.44, Vector3(-8, 6, -6)], [0.55, Vector3.ZERO]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-38, 0, 0)], [0.12, Vector3(-76, 0, -8)], [0.26, Vector3(-10, 0, 0)], [0.55, Vector3.ZERO]]},
			{"bone": "hand.R", "rot": [[0.0, Vector3(0, 0, -10)], [0.12, Vector3(0, 0, -42)], [0.24, Vector3(0, 0, 18)], [0.55, Vector3.ZERO]]},
			{"bone": "shoulder.R", "rot": [[0.0, Vector3.ZERO], [0.12, Vector3(-10, 0, -8)], [0.32, Vector3(6, 0, 6)], [0.55, Vector3.ZERO]]},
			{"bone": "chest", "rot": [[0.0, Vector3(0, 4, 0)], [0.12, Vector3(-6, -22, -4)], [0.32, Vector3(8, 20, 4)], [0.46, Vector3(2, 6, 0)], [0.55, Vector3.ZERO]]},
			{"bone": "hips", "rot": [[0.0, Vector3(0, 2, 0)], [0.12, Vector3(0, -12, -2)], [0.32, Vector3(0, 12, 2)], [0.55, Vector3.ZERO]]},
			{"bone": "hips", "pos": [[0.0, Vector3.ZERO], [0.12, Vector3(0, -0.02, 0)], [0.24, Vector3(0, -0.05, 0.01)], [0.55, Vector3.ZERO]]},
			{"bone": "head", "rot": [[0.0, Vector3.ZERO], [0.12, Vector3(-4, -10, 0)], [0.32, Vector3(3, 12, 0)], [0.55, Vector3.ZERO]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-6, 0, 2)], [0.22, Vector3(-16, 0, 3)], [0.55, Vector3(-2, 0, 1)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(6, 0, -2)], [0.22, Vector3(2, 0, -3)], [0.55, Vector3.ZERO]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(8, 0, 0)], [0.22, Vector3(16, 0, 0)], [0.55, Vector3(2, 0, 0)]]},
		]},
		"atk_slash2": {"len": 0.50, "loop": false, "tracks": [
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(24, 22, 32)], [0.10, Vector3(8, 32, 56)], [0.24, Vector3(-72, -10, -22)], [0.34, Vector3(-104, -22, -62)], [0.44, Vector3(-20, -6, -14)], [0.50, Vector3.ZERO]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-18, 0, 10)], [0.10, Vector3(-40, 0, 16)], [0.26, Vector3(-30, 0, 0)], [0.50, Vector3.ZERO]]},
			{"bone": "hand.R", "rot": [[0.0, Vector3(0, 0, 12)], [0.10, Vector3(0, 0, 30)], [0.26, Vector3(0, 0, -20)], [0.50, Vector3.ZERO]]},
			{"bone": "shoulder.R", "rot": [[0.0, Vector3(4, 0, 0)], [0.10, Vector3(8, 0, 6)], [0.26, Vector3(-10, 0, -12)], [0.50, Vector3.ZERO]]},
			{"bone": "chest", "rot": [[0.0, Vector3(2, 12, 0)], [0.10, Vector3(4, 22, 3)], [0.26, Vector3(-4, -18, -3)], [0.38, Vector3(-1, -6, 0)], [0.50, Vector3.ZERO]]},
			{"bone": "hips", "rot": [[0.0, Vector3(0, 6, 0)], [0.10, Vector3(0, 14, 2)], [0.26, Vector3(0, -12, -2)], [0.50, Vector3.ZERO]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.02, 0)], [0.12, Vector3(0, -0.045, 0)], [0.28, Vector3(0, -0.01, 0)], [0.50, Vector3.ZERO]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 6, 0)], [0.10, Vector3(0, 10, 0)], [0.26, Vector3(-4, -10, 0)], [0.50, Vector3.ZERO]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-4, 0, 2)], [0.26, Vector3(-12, 0, 3)], [0.50, Vector3.ZERO]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(4, 0, -2)], [0.26, Vector3(2, 0, -3)], [0.50, Vector3.ZERO]]},
		]},
		"atk_tsukishiro": {"len": 0.95, "loop": false, "tracks": [
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(-160, 0, -14)], [0.30, Vector3(-176, 2, -8)], [0.42, Vector3(34, 0, -4)], [0.56, Vector3(28, 0, -2)], [0.74, Vector3(6, 0, 0)], [0.95, Vector3.ZERO]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(-28, 0, 0)], [0.30, Vector3(-18, 0, 0)], [0.42, Vector3(4, 0, 0)], [0.74, Vector3(2, 0, 0)], [0.95, Vector3.ZERO]]},
			{"bone": "hand.R", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(0, 0, -14)], [0.30, Vector3(0, 0, -20)], [0.42, Vector3(0, 0, 8)], [0.95, Vector3.ZERO]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(-150, 8, 24)], [0.30, Vector3(-166, 10, 18)], [0.42, Vector3(18, 8, 14)], [0.74, Vector3(6, 0, 4)], [0.95, Vector3.ZERO]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(-46, 0, 0)], [0.30, Vector3(-38, 0, 0)], [0.42, Vector3.ZERO], [0.95, Vector3.ZERO]]},
			{"bone": "chest", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(16, 0, 0)], [0.30, Vector3(20, 0, 0)], [0.42, Vector3(-22, 0, 0)], [0.62, Vector3(-14, 0, 0)], [0.95, Vector3.ZERO]]},
			{"bone": "hips", "pos": [[0.0, Vector3.ZERO], [0.18, Vector3(0, 0.03, 0)], [0.30, Vector3(0, 0.04, 0)], [0.42, Vector3(0, -0.16, 0.02)], [0.66, Vector3(0, -0.09, 0.01)], [0.95, Vector3.ZERO]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3.ZERO], [0.30, Vector3(-4, 0, 2)], [0.42, Vector3(-34, 0, 6)], [0.74, Vector3(-12, 0, 2)], [0.95, Vector3.ZERO]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3.ZERO], [0.42, Vector3(-34, 0, -6)], [0.74, Vector3(-12, 0, -2)], [0.95, Vector3.ZERO]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3.ZERO], [0.42, Vector3(52, 0, 0)], [0.74, Vector3(20, 0, 0)], [0.95, Vector3.ZERO]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3.ZERO], [0.42, Vector3(52, 0, 0)], [0.74, Vector3(20, 0, 0)], [0.95, Vector3.ZERO]]},
			{"bone": "head", "rot": [[0.0, Vector3.ZERO], [0.18, Vector3(-8, 0, 0)], [0.42, Vector3(10, 0, 0)], [0.95, Vector3.ZERO]]},
		]},
		"atk_hakuren": {"len": 1.00, "loop": false, "tracks": [
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-40, 0, -30)], [0.20, Vector3(-96, -38, -128)], [0.32, Vector3(-112, -34, -142)], [0.48, Vector3(-74, 46, -16)], [0.62, Vector3(-58, 58, 16)], [0.80, Vector3(-40, 26, -6)], [1.00, Vector3.ZERO]]},
			{"bone": "forearm.R", "rot": [[0.0, Vector3(-40, 0, 0)], [0.20, Vector3(-74, 0, 0)], [0.32, Vector3(-80, 0, 0)], [0.48, Vector3(-14, 0, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "hand.R", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(0, 0, -44)], [0.32, Vector3(0, 0, -52)], [0.48, Vector3(0, 0, 26)], [1.00, Vector3.ZERO]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(-34, -6, 42)], [0.32, Vector3(-42, -8, 52)], [0.48, Vector3(-24, 6, 64)], [0.80, Vector3(-10, 0, 24)], [1.00, Vector3.ZERO]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(-30, 0, 0)], [0.48, Vector3(-14, 0, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "chest", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(6, -30, 0)], [0.32, Vector3(8, -34, -4)], [0.48, Vector3(8, 30, 4)], [0.64, Vector3(2, 14, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "hips", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(0, -18, 0)], [0.32, Vector3(0, -22, 0)], [0.48, Vector3(0, 22, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "hips", "pos": [[0.0, Vector3.ZERO], [0.20, Vector3(0, -0.04, 0)], [0.48, Vector3(0, -0.07, 0.03)], [0.72, Vector3(0, -0.02, 0.01)], [1.00, Vector3.ZERO]]},
			{"bone": "head", "rot": [[0.0, Vector3.ZERO], [0.20, Vector3(-4, -16, 0)], [0.48, Vector3(0, 18, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3.ZERO], [0.28, Vector3(-36, 0, 4)], [0.52, Vector3(-16, 0, 2)], [1.00, Vector3.ZERO]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3.ZERO], [0.28, Vector3(34, 0, 0)], [0.52, Vector3(14, 0, 0)], [1.00, Vector3.ZERO]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3.ZERO], [0.28, Vector3(18, 0, -4)], [0.52, Vector3(-8, 0, -2)], [1.00, Vector3.ZERO]]},
		]},
		"wall_run": {"len": 0.5, "loop": true, "tracks": [
			{"bone": "chest", "rot": [[0.0, Vector3(6, 0, -14)], [0.25, Vector3(6, 0, -16)], [0.5, Vector3(6, 0, -14)]]},
			{"bone": "head", "rot": [[0.0, Vector3(0, 0, 10)], [0.5, Vector3(0, 0, 10)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-40, 0, 6)], [0.25, Vector3(30, 0, 6)], [0.5, Vector3(-40, 0, 6)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(30, 0, -6)], [0.25, Vector3(-40, 0, -6)], [0.5, Vector3(30, 0, -6)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(24, 0, 0)], [0.13, Vector3(76, 0, 0)], [0.32, Vector3(18, 0, 0)], [0.5, Vector3(24, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(56, 0, 0)], [0.25, Vector3(24, 0, 0)], [0.38, Vector3(76, 0, 0)], [0.5, Vector3(56, 0, 0)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-120, 0, 30)], [0.25, Vector3(-60, 0, 30)], [0.5, Vector3(-120, 0, 30)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(30, 0, -40)], [0.25, Vector3(-70, 0, -40)], [0.5, Vector3(30, 0, -40)]]},
			{"bone": "hips", "pos": [[0.0, Vector3(0, -0.02, 0)], [0.25, Vector3(0, 0.02, 0)], [0.5, Vector3(0, -0.02, 0)]]},
		]},
		"wall_slide": {"len": 0.7, "loop": true, "tracks": [
			{"bone": "chest", "rot": [[0.0, Vector3(10, 0, -14)], [0.35, Vector3(7, 0, -11)], [0.7, Vector3(10, 0, -14)]]},
			{"bone": "head", "rot": [[0.0, Vector3(-8, 0, 12)], [0.35, Vector3(-6, 0, 10)], [0.7, Vector3(-8, 0, 12)]]},
			{"bone": "upper_arm.L", "rot": [[0.0, Vector3(-150, 0, 34)], [0.35, Vector3(-140, 0, 30)], [0.7, Vector3(-150, 0, 34)]]},
			{"bone": "forearm.L", "rot": [[0.0, Vector3(-30, 0, 0)], [0.7, Vector3(-30, 0, 0)]]},
			{"bone": "upper_arm.R", "rot": [[0.0, Vector3(-40, 0, -50)], [0.35, Vector3(-30, 0, -46)], [0.7, Vector3(-40, 0, -50)]]},
			{"bone": "thigh.L", "rot": [[0.0, Vector3(-26, 0, 8)], [0.7, Vector3(-26, 0, 8)]]},
			{"bone": "thigh.R", "rot": [[0.0, Vector3(-8, 0, -10)], [0.7, Vector3(-8, 0, -10)]]},
			{"bone": "shin.L", "rot": [[0.0, Vector3(56, 0, 0)], [0.7, Vector3(56, 0, 0)]]},
			{"bone": "shin.R", "rot": [[0.0, Vector3(30, 0, 0)], [0.7, Vector3(30, 0, 0)]]},
		]},
	}

func _animate(delta: float, moving: bool, on_floor: bool) -> void:
	_lock_t = maxf(_lock_t - delta, 0.0)
	_combo_t = maxf(_combo_t - delta, 0.0)
	if _combo_t <= 0.0:
		_combo = 0
	var speed := Vector2(velocity.x, velocity.z).length()
	if moving or not on_floor or climbing:
		_idle_time = 0.0
	else:
		_idle_time += delta

	var want := "idle"
	if climbing:
		want = "climb"
	elif wall_mode == "run":
		want = "wall_run"
	elif wall_mode == "slide":
		want = "wall_slide"
	elif rolling:
		want = "jump"
	elif _lock_t > 0.0 and _state.begins_with("atk_"):
		# a sword swing keeps the arms even in mid air: attack poses outrank jump and fall
		want = _state
	elif _emote != "":
		want = "emote_" + _emote
	elif not on_floor:
		want = "jump" if velocity.y > 0.4 else "fall"
	elif _lock_t > 0.0:
		want = _state
	elif _sitting:
		want = "sit_idle"
	elif moving:
		want = "run" if speed > RUN_SPEED else "walk"
	elif _idle_time > SIT_AFTER:
		_sitting = true
		_play("sit_down", 0.2)
		_state = "sit_idle"
		var anim := _current().get("anim", null) as AnimationPlayer
		if anim != null:
			anim.queue("sit_idle")
		want = "sit_idle"

	if _sitting and (moving or not on_floor or climbing or _emote != ""):
		_sitting = false
		_lock_t = 0.32
		_play("stand_up", 0.12)
		want = "stand_up"

	if want == "idle":
		_set_mood("sleepy" if _sitting else "neutral")
	elif want == "jump":
		_set_mood("surprised")
	elif want == "fall":
		_set_mood("surprised")
	elif want.begins_with("emote_"):
		_set_mood("happy")
	elif want == "sit_idle":
		_set_mood("sleepy")
	else:
		_set_mood("neutral")
	_play(want)

	if _emote != "":
		var anim := _current().get("anim", null) as AnimationPlayer
		if anim == null or not anim.is_playing():
			_emote = ""
		elif anim.current_animation != "emote_" + _emote:
			_emote = ""

func _roll() -> void:
	if rolling:
		return
	rolling = true
	roll_pivot.rotation.x = 0.0
	roll_pivot.scale = Vector3.ONE * 0.85
	roll_tween = create_tween()
	roll_tween.tween_property(roll_pivot, "rotation:x", -TAU, ROLL_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	roll_tween.tween_callback(_end_roll)

func _end_roll() -> void:
	roll_pivot.rotation.x = 0.0
	roll_pivot.scale = Vector3.ONE
	rolling = false

func _limb(at: Vector3, color: Color, r: float, h: float, shoe: bool) -> Node3D:
	var p := Node3D.new()
	p.position = at
	rig.add_child(p)
	_part(p, _capsule(r, h), color, Vector3(0, -h * 0.45, 0))
	if shoe:
		_part(p, _box(0.22, 0.13, 0.32), Color("2a2a2f"), Vector3(0, -0.42, -0.04))
	return p

func _build_shadow() -> void:
	shadow = MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = 0.45
	m.bottom_radius = 0.45
	m.height = 0.01
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0, 0, 0, 0.28)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.mesh = m
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.top_level = true
	add_child(shadow)

func _update_shadow() -> void:
	var hit := _ray(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 60.0)
	shadow.visible = not hit.is_empty()
	if not hit.is_empty():
		shadow.global_position = hit.position + Vector3(0, 0.03, 0)

# --- Particles ------------------------------------------------------------------

func _make_fx(color: Color, amount: int, life: float, v_min: float, v_max: float, size: float, grav_y: float, spread: float, one_shot: bool, flat := 0.0, radius := 0.15) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false          # particles stay where they were spawned
	p.direction = Vector3.UP
	p.spread = spread
	p.flatness = flat
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0, grav_y, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = radius
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var curve := Curve.new()
	curve.add_point(Vector2(0, 1))
	curve.add_point(Vector2(1, 0))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.set_color(0, color)
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	var m := SphereMesh.new()
	m.radius = 0.5
	m.height = 1.0
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material = mat
	p.mesh = m
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _build_fx() -> void:
	fx_run = _make_fx(Color(DUST, 0.75), 14, 0.45, 0.3, 1.0, 0.24, 0.8, 30.0, false, 0.0, 0.18)
	fx_run.position = Vector3(0, 0.06, 0)
	fx_jump = _make_fx(Color(DUST, 0.85), 10, 0.4, 1.5, 2.6, 0.26, 0.0, 90.0, true, 1.0, 0.2)
	fx_djump = _make_fx(Color("ffd35a"), 16, 0.55, 2.0, 4.0, 0.2, 0.0, 180.0, true, 0.0, 0.25)
	fx_land = _make_fx(Color(DUST, 0.9), 18, 0.5, 2.0, 3.6, 0.32, 0.0, 90.0, true, 1.0, 0.25)
	fx_grab = _make_fx(Color("c9a37a"), 12, 0.5, 1.0, 2.5, 0.2, -6.0, 80.0, true, 0.0, 0.2)
	fx_climb = _make_fx(Color("b98a5c"), 10, 0.55, 0.4, 1.4, 0.16, -8.0, 80.0, false, 0.0, 0.12)

func _burst(p: CPUParticles3D, at: Vector3) -> void:
	p.global_position = at
	p.restart()
	p.emitting = true

# --- Control ------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw -= event.relative.x * 0.003
		cam_pitch = clampf(cam_pitch - event.relative.y * 0.003, -1.2, 0.4)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and (touch == null or not touch.enabled):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _get_move_input() -> Vector2:
	var kb := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if kb.length() > 0.05:
		return kb
	if touch != null and touch.move_vec.length() > 0.05:
		return touch.move_vec
	return Vector2.ZERO

func _physics_process(delta: float) -> void:
	pivot.rotation = Vector3(cam_pitch, cam_yaw, 0)
	if global_position.y < FALL_Y:
		global_position = Vector3(0, 1, 4)
		velocity = Vector3.ZERO
		climbing = false
		_end_roll()
	_update_shadow()

	if climbing:
		var fwd_c := -model.global_transform.basis.z
		fx_climb.global_position = global_position + fwd_c * 0.4 + Vector3(0, 1.4, 0)
		fx_climb.emitting = true
		fx_run.emitting = false
		_animate(delta, false, false)
		return
	fx_climb.emitting = false

	var want_jump := Input.is_action_just_pressed("jump") or touch_jump
	touch_jump = false
	if want_jump:
		buffer_t = JUMP_BUFFER
	else:
		buffer_t = maxf(buffer_t - delta, 0.0)

	var input := _get_move_input()
	var dir := Basis(Vector3.UP, cam_yaw) * Vector3(input.x, 0, input.y)
	if dir.length() > 1.0:
		dir = dir.normalized()
	var moving := dir.length() > 0.1
	if moving and _emote != "":
		_emote = ""
	var fwd := -model.global_transform.basis.z

	var on_floor := is_on_floor()
	if on_floor and velocity.y <= 0.1:
		coyote_t = COYOTE_TIME
		jumps_used = 0
		far_jump = false
	else:
		coyote_t = maxf(coyote_t - delta, 0.0)

	_wall_step(delta, dir, moving, on_floor)

	# --- Jumping ---
	if buffer_t > 0.0 and wall_mode != "":
		# Kick off the wall: away from it and up, and she keeps one air jump.
		var n := wall_n
		velocity = n * WALL_JUMP_OUT + Vector3.UP * WALL_JUMP_UP
		model.rotation.y = atan2(-n.x, -n.z)
		jumps_used = 1
		far_jump = true
		buffer_t = 0.0
		coyote_t = 0.0
		wall_mode = ""
		wall_t = 0.0
		wall_cd = WALL_COOLDOWN
		_burst(fx_djump, global_position + Vector3(0, 0.9, 0))
		_play("jump", 0.06)
	if buffer_t > 0.0:
		if _sitting:
			_sitting = false
			_lock_t = 0.3
			_play("stand_up", 0.1)
		if coyote_t > 0.0 and jumps_used == 0:
			velocity.y = JUMP_VELOCITY
			jumps_used = 1
			coyote_t = 0.0
			buffer_t = 0.0
			_burst(fx_jump, global_position + Vector3(0, 0.1, 0))
		elif jumps_used == 0:
			# walked off an edge and the grace time ran out: still counts as the first jump
			velocity.y = JUMP_VELOCITY
			jumps_used = 1
			buffer_t = 0.0
			_burst(fx_djump, global_position + Vector3(0, 0.9, 0))
		elif jumps_used == 1:
			# Double jump: higher, and a big forward push so you travel far.
			var push := dir.normalized() if moving else fwd
			velocity.y = DOUBLE_JUMP_VELOCITY
			velocity.x = push.x * DOUBLE_JUMP_PUSH
			velocity.z = push.z * DOUBLE_JUMP_PUSH
			model.rotation.y = atan2(-push.x, -push.z)
			jumps_used = 2
			far_jump = true
			buffer_t = 0.0
			_burst(fx_djump, global_position + Vector3(0, 0.9, 0))

	# --- Movement ---
	if moving and wall_mode == "":
		var target := atan2(-dir.x, -dir.z)
		model.rotation.y = lerp_angle(model.rotation.y, target, clampf(TURN_SPEED * delta, 0, 1))
	if wall_mode == "":
		var accel := GROUND_ACCEL if on_floor else (FAR_AIR_ACCEL if far_jump else AIR_ACCEL)
		var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(dir.x, dir.z) * SPEED, accel * delta)
		velocity.x = hv.x
		velocity.z = hv.y
	if knock_t > 0.0:   # a Hollow shoved her: override the walk for a moment, then let go
		knock_t -= delta
		velocity.x = knockback.x
		velocity.z = knockback.z
		knockback = knockback.move_toward(Vector3.ZERO, 26.0 * delta)
	if not on_floor and wall_mode == "":
		velocity.y = maxf(velocity.y - GRAVITY * delta, -30.0)
		if moving and _try_ledge():
			_animate(delta, false, false)
			return

	var pre_vy := velocity.y
	var was_on_floor := on_floor
	move_and_slide()
	var now_on_floor := is_on_floor()

	if now_on_floor and not was_on_floor:
		_burst(fx_land, global_position + Vector3(0, 0.1, 0))
		wall_mode = ""
		wall_t = 0.0
		if pre_vy < -ROLL_MIN_FALL_SPEED:
			_roll()

	fx_run.emitting = now_on_floor and Vector2(velocity.x, velocity.z).length() > 2.0
	_animate(delta, moving, now_on_floor)
	_animate_outfit(delta, moving, now_on_floor)

func _animate_outfit(delta: float, moving: bool, on_floor: bool) -> void:
	# Only the shadow of the old whole-body lean survives: the rig now does the real work, but a
	# tiny root tilt keeps her from looking bolted to the floor while the animation eases in.
	if outfit_holder == null:
		return
	outfit_t += delta * (9.0 if moving else 2.0)
	var lean := -0.03 if moving else 0.0
	if not on_floor:
		lean = -0.06
	var roll := 0.0
	if wall_mode != "" and wall_n != Vector3.ZERO:
		# shoulders tip toward the wall she is holding on to
		var side := -model.global_transform.basis.x.dot(wall_n)
		roll = 0.3 * signf(side)
	outfit_holder.rotation.z = lerpf(outfit_holder.rotation.z, roll, clampf(10.0 * delta, 0.0, 1.0))
	outfit_holder.rotation.x = lerpf(outfit_holder.rotation.x, lean, clampf(8.0 * delta, 0.0, 1.0))

# --- Wall run / wall slide --------------------------------------------------
# Parkour reads best when the wall does the work: while she is airborne and pressing into a wall her
# feet stick to it. Move along it and she runs (reduced gravity, capped time), stop pushing and it
# becomes a slow slide, and a jump kicks her away from it with a fresh air jump.

func _wall_normal(dir: Vector3) -> Vector3:
	# Probe where she is heading plus a little to either side, so a wall she runs along at an angle
	# is still found.
	var o := global_position + Vector3(0, 1.0, 0)
	var tries: Array[Vector3] = []
	if dir.length() > 0.2:
		tries.append(dir.normalized())
	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length() > 0.4:
		tries.append(flat.normalized())
	if tries.is_empty():
		tries.append(-model.global_transform.basis.z)
	for d in tries:
		for ang in [0.0, 0.55, -0.55]:
			var dd := d.rotated(Vector3.UP, ang)
			var hit := _ray(o, o + dd * WALL_PROBE)
			if hit.is_empty():
				continue
			var n: Vector3 = hit.normal
			if absf(n.y) < 0.4:
				return n.normalized()
	return Vector3.ZERO

func _wall_step(delta: float, dir: Vector3, moving: bool, on_floor: bool) -> void:
	wall_cd = maxf(wall_cd - delta, 0.0)
	if on_floor or climbing or wall_cd > 0.0 or rolling:
		wall_mode = ""
		wall_t = 0.0
		return
	var n := _wall_normal(dir)
	if n == Vector3.ZERO:
		wall_mode = ""
		wall_t = 0.0
		return
	var into := -dir.dot(n)
	var carried := -Vector3(velocity.x, 0, velocity.z).normalized().dot(n)
	# is_on_wall() is what makes running *along* a wall work: pressing sideways gives no "into"
	# component at all, only the contact from the last move_and_slide.
	if into < 0.2 and carried < 0.2 and not is_on_wall():
		wall_mode = ""
		wall_t = 0.0
		return
	wall_n = n
	wall_t += delta
	var tangent := n.cross(Vector3.UP).normalized()
	var along := dir.dot(tangent)
	if moving and absf(along) > 0.35 and wall_t < WALL_RUN_TIME and velocity.y > -7.0:
		wall_mode = "run"
		var goal := tangent * signf(along) * WALL_RUN_SPEED - n * WALL_STICK
		velocity.x = lerpf(velocity.x, goal.x, clampf(10.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, goal.z, clampf(10.0 * delta, 0.0, 1.0))
		velocity.y = maxf(velocity.y - WALL_RUN_GRAVITY * delta, -1.2)
		var face := tangent * signf(along)
		model.rotation.y = lerp_angle(model.rotation.y, atan2(-face.x, -face.z), clampf(12.0 * delta, 0.0, 1.0))
	else:
		wall_mode = "slide"
		velocity.x = lerpf(velocity.x, -n.x * WALL_STICK, clampf(8.0 * delta, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, -n.z * WALL_STICK, clampf(8.0 * delta, 0.0, 1.0))
		velocity.y = maxf(velocity.y - GRAVITY * 0.35 * delta, -WALL_SLIDE_FALL)
		if moving:
			model.rotation.y = lerp_angle(model.rotation.y, atan2(n.x, n.z), clampf(6.0 * delta, 0.0, 1.0))

# --- Ledge climbing -------------------------------------------------------
# Probes the real geometry with rays instead of snapping to an object's bounding box,
# so rotated walls work.

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

func _try_ledge() -> bool:
	var fwd := -model.global_transform.basis.z
	var o := global_position
	var chest := _ray(o + Vector3(0, CHEST_Y, 0), o + Vector3(0, CHEST_Y, 0) + fwd * REACH)
	if chest.is_empty():
		return false
	var n: Vector3 = chest.normal
	if absf(n.y) > 0.3:
		return false
	if not _ray(o + Vector3(0, HEAD_Y, 0), o + Vector3(0, HEAD_Y, 0) + fwd * REACH).is_empty():
		return false
	var p: Vector3 = chest.position - n * 0.3
	var top := _ray(Vector3(p.x, o.y + MAX_LEDGE_Y, p.z), Vector3(p.x, o.y + 0.6, p.z))
	if top.is_empty() or top.normal.y < 0.7:
		return false
	_climb(top.position, n)
	return true

func _climb(top_pos: Vector3, wall_normal: Vector3) -> void:
	climbing = true
	velocity = Vector3.ZERO
	far_jump = false
	if roll_tween:
		roll_tween.kill()
	_end_roll()
	_burst(fx_grab, global_position + Vector3(0, 1.4, 0) - wall_normal * 0.3)
	var up := Vector3(global_position.x, top_pos.y, global_position.z)
	var onto := top_pos - wall_normal * 0.5
	var t := create_tween()
	t.tween_property(self, "global_position", up, 0.25).set_trans(Tween.TRANS_SINE)
	t.tween_property(self, "global_position", onto, 0.2).set_trans(Tween.TRANS_SINE)
	t.tween_callback(_finish_climb)

func _finish_climb() -> void:
	climbing = false
	jumps_used = 0
	_burst(fx_land, global_position + Vector3(0, 0.1, 0))

# --- Input map (defined in code so project.godot stays tiny) ---------------

func _setup_input() -> void:
	var map := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
