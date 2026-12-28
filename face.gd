extends Node3D
# --- Face ---------------------------------------------------------------------
# The imported characters have their eyes painted into the texture, so they cannot blink and have
# no expression bones. This sits on the head bone and adds a small pair of eyelid shutters and a
# mouth, sized in the model's own units. A shutter is a skin-coloured sliver pinned above the eye:
# sliding it down to full height hides the painted eye, sliding it back up reads as a blink.
# Moods move the same shutters (a happy squint, a sleepy half-close) and swap the mouth shape.
#
# Everything is placed in the head bone's space from character-space points, because bone space
# and model space do not share an origin.

const PS1 := preload("res://ps1.gd")

const MOUTHS := ["smile", "o", "frown"]

# Painted-eye expressions (reaper): a patch draped over her own eyes, textured with versions of
# those same eyes. Hidden for every mood not listed, so neutral is the model exactly as painted.
const EYE_DATA := preload("res://face_reaper_data.gd")
const EYE_MOODS := ["happy", "excited", "sad", "angry", "sleepy"]
const EYE_BLINKS := ["neutral", "surprised", "excited", "sad", "angry"]   # moods with open eyes
var _decal: MeshInstance3D = null
var _decal_mats := {}

var cfg := {}
var skel: Skeleton3D
var head := ""
var _eyes: Array[Node3D] = []
var _shutters: Array[MeshInstance3D] = []
var _shutter_base: Array[Vector3] = []
var _lashes: Array[MeshInstance3D] = []
var _mouths := {}
var _lid_rest := 0.0
var _lid := 0.0
var _blink := 0.0
var _blink_t := 2.0
var _blink_left := 0.0

const BLINK_TIME := 0.22     # long enough that even a slow tablet frame shows a closed lid
var _mood := "neutral"

func setup(p_cfg: Dictionary, p_skel: Skeleton3D, p_head: String) -> void:
	cfg = p_cfg
	skel = p_skel
	head = p_head
	var head_rest: Transform3D = skel.get_bone_global_rest(skel.find_bone(head))
	# two eyes, mirrored around the face centre
	var l: Vector3 = cfg["eye_l"]
	var r: Vector3 = cfg["eye_r"]
	if cfg.get("eye_decals", false):
		_make_decal(head_rest.affine_inverse())
	else:
		for point in [l, r]:
			_make_lid(head_rest.affine_inverse() * point)
	_make_mouths(head_rest.affine_inverse() * (cfg["mouth"] as Vector3))
	set_process(true)

func _make_decal(to_bone: Transform3D) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	for v in EYE_DATA.VERTS:
		verts.append(to_bone * (v as Vector3))
		normals.append((to_bone.basis * Vector3(v.x * 3.0, 0.0, 1.0)).normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(EYE_DATA.UVS)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(EYE_DATA.TRIS)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_decal = MeshInstance3D.new()
	_decal.mesh = mesh
	_decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decal.visible = false
	add_child(_decal)
	# the same character material as her body, so the patch shades like the face around it
	for kind in EYE_MOODS + ["blink"]:
		_decal_mats[kind] = PS1.char_mat(load("res://face_reaper_%s.png" % kind) as Texture2D)

func _update_decal() -> void:
	var shown := _mood if EYE_MOODS.has(_mood) else ""
	if _blink_left > 0.0 and EYE_BLINKS.has(_mood):
		# half, closed, half: a lid that travels reads better than one that snaps shut
		var p := 1.0 - _blink_left / BLINK_TIME
		shown = "sleepy" if p < 0.25 or p > 0.7 else "blink"
	_decal.visible = shown != ""
	if shown != "":
		_decal.material_override = _decal_mats[shown]

func _lid_mat() -> ShaderMaterial:
	return PS1.mat(cfg.get("skin", Color("f6ded0")))

func _dark_mat() -> ShaderMaterial:
	return PS1.mat(cfg.get("ink", Color("3a2430")))

func _make_lid(at: Vector3) -> void:
	var size: Vector2 = cfg.get("eye_size", Vector2(0.05, 0.05))
	var pivot := Node3D.new()
	pivot.position = at + Vector3(0, size.y * 0.55, 0)
	add_child(pivot)
	var ball := SphereMesh.new()
	ball.radial_segments = 8
	ball.rings = 4
	ball.radius = 0.5
	ball.height = 1.0
	var lid := MeshInstance3D.new()
	lid.mesh = ball
	lid.material_override = _lid_mat()
	var base := Vector3(size.x * 0.72, size.y * 0.72, 0.024)
	lid.scale = Vector3(base.x, 0.0001, base.z)   # starts tucked up above the eye
	lid.position = Vector3(0, -size.y * 0.55, size.y * 0.05)
	pivot.add_child(lid)
	_shutters.append(lid)
	_shutter_base.append(base)
	# the lash line rides on the shutter's bottom edge so a closed eye still reads as an eye
	var lash := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x * 0.95, 0.006, 0.006)
	lash.mesh = box
	lash.material_override = _dark_mat()
	lash.position = Vector3(0, -size.y * 0.95, size.y * 0.058)
	lash.visible = false
	pivot.add_child(lash)
	_lashes.append(lash)
	_eyes.append(pivot)

func _make_mouths(at: Vector3) -> void:
	var w: float = float(cfg.get("mouth_w", 0.03))
	# smile: three short bars bent upward; o: a small disc; frown: bent the other way
	for kind in MOUTHS:
		var pivot := Node3D.new()
		pivot.position = at
		add_child(pivot)
		if not cfg.get("show_mouth", true):
			_mouths[kind] = pivot   # left empty so set_mood still drives the eyelids
			continue
		if kind == "o":
			var disc := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = w * 0.32
			cyl.bottom_radius = w * 0.32
			cyl.height = 0.004
			cyl.radial_segments = 8
			disc.mesh = cyl
			disc.rotation_degrees = Vector3(90, 0, 0)
			disc.material_override = _dark_mat()
			pivot.add_child(disc)
		else:
			var bend := 1.0 if kind == "smile" else -1.0
			for i in 3:
				var bar := MeshInstance3D.new()
				var box := BoxMesh.new()
				box.size = Vector3(w * 0.34, 0.0045, 0.005)
				bar.mesh = box
				bar.material_override = _dark_mat()
				var dx := (i - 1) * w * 0.30
				bar.position = Vector3(dx, bend * absf(dx) * 0.45, 0.0)
				bar.rotation_degrees = Vector3(0, 0, -bend * (i - 1) * 18.0)
				pivot.add_child(bar)
		pivot.visible = kind == "smile"
		_mouths[kind] = pivot

func blink() -> void:
	_blink_left = BLINK_TIME

func set_mood(mood: String) -> void:
	if not _mouths.has("smile"):
		_mood = mood
		return
	_mood = mood
	for kind in _mouths:
		(_mouths[kind] as Node3D).visible = false
	match mood:
		"happy":
			_lid_rest = 0.55
			(_mouths["smile"] as Node3D).visible = true
		"sad":
			_lid_rest = 0.35
			(_mouths["frown"] as Node3D).visible = true
		"surprised":
			_lid_rest = 0.0
			(_mouths["o"] as Node3D).visible = true
		"sleepy":
			_lid_rest = 0.8
		_:
			_lid_rest = 0.0
			(_mouths["smile"] as Node3D).visible = true

func _process(delta: float) -> void:
	_blink_t -= delta
	if _blink_t <= 0.0:
		blink()
		_blink_t = randf_range(2.6, 6.5)
	# a blink closes fast, holds a moment, then opens again; the mood's resting squint returns
	if _blink_left > 0.0:
		_blink_left = maxf(_blink_left - delta, 0.0)
		var p := 1.0 - _blink_left / BLINK_TIME
		_blink = clampf(p / 0.25, 0.0, 1.0) if p < 0.7 else clampf((1.0 - p) / 0.3, 0.0, 1.0)
	else:
		_blink = 0.0
	_lid = lerpf(_lid, clampf(_lid_rest + _blink, 0.0, 1.0), clampf(delta * 24.0, 0.0, 1.0))
	for i in _shutters.size():
		var lid := _shutters[i]
		if is_instance_valid(lid):
			var base := _shutter_base[i]
			# coverage grows the shutter from its top edge down over the painted eye; the base
			# size must be multiplied, not replaced, or a "closed" lid becomes a metre-long slab
			lid.scale = Vector3(base.x, maxf(base.y * _lid, 0.0001), base.z)
	for i in _lashes.size():
		var lash := _lashes[i]
		if is_instance_valid(lash):
			lash.visible = _lid > 0.25
	if _decal != null:
		_update_decal()
