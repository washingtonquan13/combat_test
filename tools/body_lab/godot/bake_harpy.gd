extends "res://tools/body_lab/godot/bake_person.gd"
## Makes the harpy into game files, as bake_person.gd does a person: assets/characters/vitruvian/harpy/ gets body.scn (the
## feathered body with a person's head, eyes and hair) and wings.scn. She has no clothes to take off; the feathers are hers.
## Her clips come from make_harpy_clips.gd. Her model scene, scenes/character_models/vitruvian_harpy_model.tscn, is
## written by hand and stays as it is.
##
## godot --headless --path . -s res://tools/body_lab/godot/bake_harpy.gd [-- --keep] [--only=body|wings] [--into=FOLDER]
## The two halves can run at the same time, once with each --only.
## --into=res://.../ puts everything there instead, for a trial.

const VERSION := LAB + "harpy_body/versions/slim/"
const STAGE := LAB + "cast/harpy/stage"
const HAIR := LAB + "cast/hair/h7/stage_v2"
const FEATHERS := "res://systems/unit_system/feathers.gdshader"
const WING_FEATHERS := "res://systems/unit_system/wing_feathers.gdshader"
## How far her wings close on the ground: 1 is as tight as they go.
const FOLDED := 0.8
## The same for the dead: fallen half open.
const LIMP := 0.3


func _start() -> void:
	_id = "harpy"
	_opt["id"] = _id
	_from = ProjectSettings.globalize_path(VERSION + "build")
	_out = _opt.get("into", HOME + _id + "/")
	_face_home = _out
	_new_eyes = NewEyes.of(_id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	var only: String = _opt.get("only", "")
	quit(0 if (only == "wings" or _bake()) and (only == "body" or _wings()) else 1)


func _bake() -> bool:
	var stage := ProjectSettings.globalize_path(STAGE)
	_stages = [stage]
	var from := _glb(_from + "/model.glb")
	var data := _json(_from + "/model.json")
	var place := _json(_from + "/body.json")
	var back := _placed(place.basis, place.origin).affine_inverse()
	var coat_data := _json(_from.get_base_dir() + "/coat/model.json")
	var person := Person.new()
	_joints(person, coat_data)
	person.fight_expression = &"snarl"

	var body := Node3D.new()
	body.name = "Body"
	var bones: Skeleton3D = from.find_children("*", "Skeleton3D", true, false)[0]
	_adopt(bones, body)
	bones.name = "GeneralSkeleton"
	bones.motion_scale = data.hips
	var parts: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in bones.find_children("*", "MeshInstance3D", true, false):
		parts.append(mesh)
	var made := {}
	for i in parts[0].skin.get_bind_count():
		var named := String(parts[0].skin.get_bind_name(i))
		made[named if named else bones.get_bone_name(parts[0].skin.get_bind_bone(i))] = parts[0].skin.get_bind_pose(i).affine_inverse()
	var mount := BoneAttachment3D.new()
	mount.name = "HeadMount"
	bones.add_child(mount)
	mount.bone_name = "Head"
	var head := Node3D.new()
	head.name = "Head"
	head.transform = _placed(data.head_basis, data.head_origin)
	mount.add_child(head)
	var eyes := {}
	var skull: Array
	var skull_skin: Skin
	for mesh in parts:
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			if part.begins_with("body_") or part.begins_with("cover"):
				continue # the feathered body takes its place
			var arrays := mesh.mesh.surface_get_arrays(i)
			if part == "skin_0":
				skull = mesh.mesh.surface_get_arrays(i)
				skull_skin = mesh.skin
			if _new_eyes and (part.begins_with("eye_") or part == "lid_edge"):
				continue
			if part.begins_with("eye_"):
				var side := "Left" if part.begins_with("eye_L") else "Right"
				eyes[side] = _eye(person, arrays, back, side)
				head.add_child(eyes[side])
				continue
			var material := _face_material(part)
			if not material:
				return false
			bones.add_child(_part(mesh, i, arrays, part, material, part.begins_with("skin_"), false))
		mesh.free()
	from.free()
	_eye_settings(person)
	if _new_eyes:
		eyes = _wear_new_eyes(person, bones, head, made["Head"] * head.transform)
		if eyes.is_empty():
			return false
	_coat(bones)

	_stages = [ProjectSettings.globalize_path(HAIR), stage]
	if not _hair_words():
		return false
	var springs := _hair(head)
	for layer: MeshInstance3D in head.find_children("*Scalp", "MeshInstance3D", true, false):
		_bend_with(layer, skull, skull_skin, bones, made["Head"] * head.transform)
	if not _balls(springs, bones, mount, made):
		return false
	var swing := _json(_staged("hair_swing.json"))
	springs.set_meta(&"groomed", swing.get("groomed", false))

	var behaviour := Behaviour.new()
	behaviour.name = "VitruvianBody"
	bones.add_child(behaviour)
	behaviour.person = _save(person, _out + "person.res")
	behaviour.eye_left = eyes.Left
	behaviour.eye_right = eyes.Right
	behaviour.hair_swing = springs
	behaviour.hair_catches = swing.get("wind", 1.0)
	_sheaths(bones)
	_own(body, body)
	bones.unique_name_in_owner = true
	var scene := PackedScene.new()
	scene.pack(body)
	var saved := _save(scene, _out + "body.scn")
	body.free()
	_report()
	return saved != null


## The feathered body: skin where it shows, the feathers, the bird's legs and the talons.
func _coat(bones: Skeleton3D) -> void:
	var folder := _from.get_base_dir() + "/coat"
	_read.clear() # its meshes have the names of the first file's
	var from := _glb(folder + "/model.glb")
	for mesh: MeshInstance3D in from.find_children("*", "MeshInstance3D", true, false):
		var talons := SurfaceTool.new()
		var claw: Material
		for i in mesh.mesh.get_surface_count():
			var bm := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			var part := bm.resource_name
			if part == "talons": # ten of one material: drawn as one
				talons.append_from(mesh.mesh, i, Transform3D.IDENTITY)
				claw = claw if claw else _plain(bm, part)
				continue
			var material: Material
			if part == "feathers":
				material = _material(FEATHERS, {"feather_picture": _kept(bm.albedo_texture, part + "_colour", true),
						"feather_bumps": _kept(bm.normal_texture, part + "_normal", false),
						"feather_flow": _picture(folder + "/feather_flow.png", _out, false),
						"along_picture": _upright(mesh.mesh.surface_get_arrays(i))})
			elif part in ["body_1", "body_2"]:
				material = _skin(_kept(bm.albedo_texture, part + "_colour", true), _kept(bm.normal_texture, part + "_normal", false),
						_kept(bm.roughness_texture, part + "_rough", false), BODY_PORES[part.right(1)])
			else:
				material = _plain(bm, part)
			bones.add_child(_part(mesh, i, mesh.mesh.surface_get_arrays(i), part, material, part != "feathers", false))
		if claw:
			var made := MeshInstance3D.new()
			made.name = "Talons"
			made.mesh = talons.commit()
			made.mesh.surface_set_material(0, claw)
			made.mesh.resource_name = "talons"
			made.skin = mesh.skin
			made.skeleton = NodePath("..")
			made.extra_cull_margin = 0.5
			bones.add_child(made)
	from.free()


func _wings() -> bool:
	_read.clear()
	var wings := _glb(_from.get_base_dir() + "/wings.glb")
	_disown(wings)
	wings.name = "Wings"
	for mesh: MeshInstance3D in wings.find_children("*", "MeshInstance3D", true, false):
		var home := mesh.get_parent()
		for i in mesh.mesh.get_surface_count():
			var bm := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			var part := bm.resource_name
			var loose := part == "sculpt_loose"
			var pictures := {"feather_picture": _kept(bm.albedo_texture, part + "_colour", true),
					"feather_bumps": _kept(bm.normal_texture, part + "_normal", false)}
			if loose:
				pictures.merge({"feather_flow": _picture(_from.get_base_dir() + "/coat/feather_flow.png", _out, false),
						"along_picture": _upright(mesh.mesh.surface_get_arrays(i)), "softness": 0.5})
			else:
				pictures.merge({"roughness": 0.78, "backlight": Color(0.05, 0.035, 0.025)})
			if part == "sculpt_feathers": # stiff, giving at the tips
				pictures.merge({"rows": 15.0, "softness": 0.55, "bend": 2.0, "most": 0.32, "flutter": 0.07})
			var made := _part(mesh, i, mesh.mesh.surface_get_arrays(i), part, _material(FEATHERS if loose else WING_FEATHERS, pictures), false, false)
			made.extra_cull_margin = 1.0
			made.transform = mesh.transform
			made.skeleton = mesh.skeleton
			home.add_child(made)
		mesh.free()
	(wings.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D).name = "Bones"
	var player: AnimationPlayer = wings.find_children("*", "AnimationPlayer", true, false)[0]
	var clips := AnimationLibrary.new()
	var fold := player.get_animation("fold")
	clips.add_animation("Folded", _again(fold, 6.0, true, func(t: float) -> float: return FOLDED + 0.02 * sin(TAU * t / 6.0)))
	clips.add_animation("Unfold", _again(fold, 0.5, false, func(t: float) -> float: return FOLDED * (1.0 - smoothstep(0.0, 0.5, t))))
	clips.add_animation("Fold", _again(fold, 1.1, false, func(t: float) -> float: return FOLDED * smoothstep(0.0, 1.1, t)))
	clips.add_animation("Limp", _again(fold, 0.6, false, func(t: float) -> float: return lerpf(FOLDED, LIMP, smoothstep(0.0, 0.6, t))))
	var beat: Animation = player.get_animation("beat").duplicate(true)
	beat.loop_mode = Animation.LOOP_LINEAR
	clips.add_animation("Flutter", beat)
	for library in player.get_animation_library_list():
		player.remove_animation_library(library)
	player.add_animation_library("", clips)
	player.set_blend_time("Unfold", "Flutter", 0.3)
	player.set_blend_time("Fold", "Folded", 0.3)
	_named_bones(wings, player)
	_own(wings, wings)
	var scene := PackedScene.new()
	scene.pack(wings)
	var saved := _save(scene, _out + "wings.scn")
	print("wings: beat %.2f s, bones at %s" % [beat.length, wings.get_path_to(wings.find_child("Bones", true, false))])
	wings.free()
	return saved != null


## The clip read at other moments: `when` gives, for each second of the new clip, how far into the old one (0 to 1) it is.
func _again(clip: Animation, seconds: float, loops: bool, when: Callable) -> Animation:
	var out := Animation.new()
	out.length = seconds
	out.loop_mode = Animation.LOOP_LINEAR if loops else Animation.LOOP_NONE
	for t in clip.get_track_count():
		var kind := clip.track_get_type(t)
		var to := out.add_track(kind)
		out.track_set_path(to, clip.track_get_path(t))
		for f in roundi(seconds * 30.0) + 1:
			var at: float = clampf(when.call(f / 30.0), 0.0, 1.0) * clip.length
			match kind:
				Animation.TYPE_ROTATION_3D:
					out.rotation_track_insert_key(to, f / 30.0, clip.rotation_track_interpolate(t, at))
				Animation.TYPE_POSITION_3D:
					out.position_track_insert_key(to, f / 30.0, clip.position_track_interpolate(t, at))
				Animation.TYPE_SCALE_3D:
					out.scale_track_insert_key(to, f / 30.0, clip.scale_track_interpolate(t, at))
	return out


## The clips after their skeleton was given its new name.
func _named_bones(wings: Node, player: AnimationPlayer) -> void:
	var bones := String(player.get_node(player.root_node).get_path_to(wings.find_child("Bones", true, false)) if player.is_inside_tree() else wings.get_path_to(wings.find_child("Bones", true, false)))
	for clip in player.get_animation_list():
		var a := player.get_animation(clip)
		for t in a.get_track_count():
			a.track_set_path(t, NodePath(bones + ":" + String(a.track_get_path(t)).get_slice(":", 1)))


## 1 where a feather's picture runs upright from quill to tip, -1 where it runs back.
func _upright(arrays: Array) -> float:
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var rows: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var agree := 0
	for i in range(0, corners.size() - 1, 3):
		var a := corners[i]
		var b := corners[i + 1]
		var up := signf(floorf(rows[b].y) - floorf(rows[a].y))
		var upright := normals[a].cross(Vector3(tangents[a * 4], tangents[a * 4 + 1], tangents[a * 4 + 2])) * tangents[a * 4 + 3]
		agree += int(signf(upright.dot(points[b] - points[a]) * up))
	return 1.0 if agree > 0 else -1.0


## A material as the file has it, with its pictures compressed.
func _plain(from: BaseMaterial3D, part: String) -> BaseMaterial3D:
	var m: BaseMaterial3D = from.duplicate()
	for slot: String in ["albedo", "normal", "roughness", "metallic", "ao", "emission", "backlight"]:
		var picture: Texture2D = m.get(slot + "_texture")
		if picture:
			m.set(slot + "_texture", _kept(picture, part + "_" + slot, slot in ["albedo", "emission"]))
	return m


## A picture that came inside a file, compressed and saved under `file`. One used twice is saved once.
var _had := {}


func _kept(from: Texture2D, file: String, colour: bool) -> Texture2D:
	if not from:
		return null
	if _had.has(from):
		return _had[from]
	if _opt.has("keep") and ResourceLoader.exists(_out + file + ".res"):
		return load(_out + file + ".res")
	var image := from.get_image()
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	if image.get_width() > BODY_SHEET:
		image.resize(BODY_SHEET, BODY_SHEET * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB if colour else Image.COMPRESS_SOURCE_GENERIC)
	var path := _out + file + ".res"
	_pictures[path] = image.get_data_size()
	_had[from] = _save(ImageTexture.create_from_image(image), path)
	return _had[from]
