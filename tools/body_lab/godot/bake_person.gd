extends SceneTree
## Makes one finished body-lab person into game files: body, clothes, hair and compressed pictures under
## assets/characters/vitruvian/ID/, what everyone shares under .../shared/, a CharacterModel scene and a UnitDefinition.
## Nothing it writes needs importing, and nothing in the game reads reports/ afterwards.
##
## godot --headless --path . -s res://tools/body_lab/godot/bake_person.gd -- --id=w5
##   --name=TEXT     default "Vitruvian W5"
##   --from=DIR      default reports/body_lab/cast/ID: model.glb, model.json, worn.glb, stage/
##   --hair=DIR      tries on a hairstyle that is not in FROM/stage yet. Any file in it goes before the one of the same name
##                   there, old copies of the face included; a finished person needs nothing here
##   --made=DIR      the clothes' own pictures; default FROM/made, else reports/body_lab/clothes/moulded
##   --height=1.70   of the person, metres
##   --as=ID         writes to this id instead, for a trial that leaves the finished person alone; delete what it wrote afterwards
##   --face=ID       this is ID, already baked, in another body type: the pictures of the face stay ID's, no hair is baked in
##                   (CharacterPreset.hair gives it) and no UnitDefinition is written
##   --card          only writes the model scene and the definition again, after a new portrait
##   --keep          uses the pictures already baked, except those whose original has changed since
##
## A face fitted to Vitruvian's own eyes (reports/body_lab/heads/eye_unit/ID) is put on them and wears them (new_eyes.gd); any other keeps
## the eye it had.
##
## Clothes are welded, triangle remnants under the clothes are left out, each part of the face is a mesh of its own that
## holds only the shapes that move it (FaceDriver finds them by name), and body skin pictures are cut to the part that shows.

const Person := preload("res://systems/unit_system/vitruvian_person.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")
const Behaviour := preload("res://systems/unit_system/vitruvian_body.gd")
const NewEyes := preload("res://tools/body_lab/godot/new_eyes.gd")
const HOME := "res://assets/characters/vitruvian/"
const LAB := "res://reports/body_lab/"
const TOOLS := "res://tools/body_lab/godot/"
## The same materials as head_stage.gd, full_stage.gd and dressed_stage.gd, which the people were approved on.
const PORES := {"0": 25.0, "1": 54.0, "2": 42.0}
const BODY_PORES := {"1": 54.0, "2": 95.0, "3": 150.0}
## Largest picture for body skin, in pixels: hands and forearms at this size still have two or more to the millimetre.
const BODY_SHEET := 2048
## What each garment is made of: the shader, its small repeating picture (weaves/make_weaves.py) and how wide one tile and
## the garment's whole picture sheet are, in metres, so that threads are drawn at their real size.
const FABRICS := {
	"shirt": {shader = "cloth", weave = "jersey", tile = 0.0224, sheet = 1.4648, weave_depth = 0.9, thread_contrast = 0.9,
			fuzz = 0.2, fuzz_spread = 0.5, fuzz_colour = Color(1.0, 0.97, 0.92), softness = 0.1}, # no fold_depth: on pale, nearly smooth cloth it reads as dirt
	"trousers": {shader = "cloth", weave = "denim", tile = 0.032, sheet = 1.7457, weave_depth = 1.0, thread_contrast = 1.0,
			fuzz = 0.14, fuzz_spread = 0.45, fuzz_colour = Color(0.62, 0.72, 0.9), softness = 0.05, fold_depth = 0.4},
	"boots": {shader = "leather", weave = "leather", tile = 0.048, sheet = 0.8697, weave_depth = 0.9, thread_contrast = 0.7,
			polish = 0.6, fold_depth = 0.35},
}
const HAIR_COLOUR := Color(0.055, 0.036, 0.028)
const BRAID_RADIUS := 0.0059
## Everything a hairstyle's files may say. Any other word stops the bake, because one passed over in silence shows only as
## hair of the wrong colour. "hair" and "tint" are two names for the colour of the loose hair, a plain picture colour.
const HAIR_KEYS := ["brows", "brows_light", "lashes", "lashes_light", "shade", "hair", "tint", "hair_look", "strand_look"]
const SWING_KEYS := ["stiffness", "tip_softness", "drag", "radius", "wind", "differs", "momentum", "drags", "groomed"]
## Metres from the camera at which a hairstyle with a hair_far.glb changes to it, and how far past that line before it
## changes back. At 1080 lines and a 50 degree lens a head is then about 60 lines high.
const HAIR_FAR := 5.0
const HAIR_FAR_MARGIN := 0.5
## A part starts out hidden and shows only once it is a margin inside its range. So the near hair's range runs past the
## change and the far hair's starts before it: on somebody who first appears near the change, one of them always shows.
const HAIR_FAR_OVERLAP := HAIR_FAR_MARGIN
## The fine hairs at the hairline do not leave at once: they fade out from this far before their distance to this far past it.
const BABY_HAIR_FADES := 1.5
## Stays at every distance: without it the skin shines through between the parting and the twists, a brown patch from afar.
const HAIR_STAYS := "SheetsBed"
## A part with fewer triangles than this is what clothes left over of a covered one.
const REMNANT := 10
## How a mesh's own extra numbers are stored, and whether a point follows eight bones; without these they would be read as something else.
const CUSTOMS := 0xFFF << Mesh.ARRAY_FORMAT_CUSTOM_BASE | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
## Parts that lie on or inside the skin, whose shadow nobody can see: a third of a head's triangles, drawn again per lamp.
const SHADOWLESS := ["mouth", "lid_edge", "brow_shade", "brows", "baby_hair", "hair_cap", "scalp"]
## Parts too fine to see from farther than this, in metres. The painted brow stays when its hairs go.
const SEEN_WITHIN := {"baby_hair": 6.5, "lid_edge": 5.0, "lashes": 10.0, "brows": 10.0, "mouth": 12.0}
## Smallest movement worth a shape, in metres.
const MOVES := 0.00001
const BABY_HAIR_MOVES := 0.002 # a quarter of a million points, so only the shapes that visibly shift the hairline
## CharacterModel.SURFACE_REACH, written out: naming that class here would load the whole game, without its autoloads.
const SHEATH_REACH := 0.05
## Nothing this far out is a hip or a back: it is a hand, or a claw.
const SHEATH_FARTHEST := 0.3
## Words UnitOutline leaves out of the outline: parts inside or flat on the head.
const NAMES := {"brows": "eyebrow", "brow_shade": "eyebrow_shade", "lashes": "eyelash", "mouth": "teeth_and_tongue",
		"baby_hair": "groom_baby_hair", "hair_cap": "groom_cap", "scalp": "groom_scalp"}

var _opt := {}
var _id: String
var _from: String
var _stages: Array[String]
var _out: String
var _shared := HOME + "shared/"
var _face_home: String # where the pictures of the face are
var _new_eyes: NewEyes # null where the face was not fitted to them
var _read := {} # mesh name -> the mesh as it was read
var _pictures := {} # path written -> bytes on the graphics card


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=")
		_opt[p[0]] = p[1] if p.size() > 1 else "1"
	_start()


## bake_outfit.gd does something else here.
func _start() -> void:
	var whose: String = _opt["id"]
	_id = _opt.get("as", whose)
	_from = _opt.get("from", ProjectSettings.globalize_path(LAB + "cast/" + whose))
	_stages = [_opt.get("hair", _from + "/stage"), _from + "/stage"]
	_out = HOME + _id + "/"
	_face_home = HOME + _opt.get("face", _id) + "/"
	_new_eyes = NewEyes.of(_opt.get("face", whose))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_shared))
	if _opt.has("card"):
		_write_model()
		_write_definition()
		quit()
		return
	quit(0 if _bake() else 1)


func _bake() -> bool:
	if not _hair_words():
		return false
	var data := _json(_from + "/model.json")
	var from := _glb(_from + "/model.glb")
	if data.is_empty() or not from:
		return false
	var worn := _glb(_from + "/worn.glb")
	if not worn:
		return false # never an uncovered body
	for mesh: MeshInstance3D in worn.find_children("*", "MeshInstance3D", true, false):
		var outward := _outward(mesh.mesh.surface_get_arrays(0))
		print("  %s: %d%% of its triangles face the way their normals do" % [mesh.name, roundi(outward * 100.0)])
		if outward < 0.5:
			push_error("%s is wound inside out in %s/worn.glb" % [mesh.name, _from])
			return false
	var place := _json(_staged("body.json"))
	var back := _placed(place.basis, place.origin).affine_inverse()
	var person := Person.new()
	person.face = _opt.get("face", "")
	_joints(person, data)

	var body := Node3D.new()
	body.name = "Body"
	var bones: Skeleton3D = from.find_children("*", "Skeleton3D", true, false)[0]
	_adopt(bones, body)
	bones.name = "GeneralSkeleton"
	bones.motion_scale = data.hips
	var parts: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in bones.find_children("*", "MeshInstance3D", true, false):
		parts.append(mesh)
	var mount := BoneAttachment3D.new()
	mount.name = "HeadMount"
	bones.add_child(mount)
	mount.bone_name = "Head"
	var head := Node3D.new() # what moves with the skull: hair and eyes, in the head file's own space
	head.name = "Head"
	head.transform = _placed(data.head_basis, data.head_origin)
	mount.add_child(head)
	var made := {} # where each bone stood when the body was made
	for i in parts[0].skin.get_bind_count():
		var named := String(parts[0].skin.get_bind_name(i))
		made[named if named else bones.get_bone_name(parts[0].skin.get_bind_bone(i))] = parts[0].skin.get_bind_pose(i).affine_inverse()
	var eyes := {}
	var known := {}
	var skull: Array # the head's skin, which the painted hair layer bends with
	var skull_skin: Skin
	var aside := _json(_from + "/layers.json") # what comes back into sight when a garment is taken off
	if aside.is_empty():
		push_error("No layers.json beside " + _from + "/worn.glb: dress them again")
		return false
	var slots: Dictionary = aside.slots
	for mesh in parts:
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			var arrays := mesh.mesh.surface_get_arrays(i)
			var hidden := _aside(part, aside.left.get(part, {}))
			if part == "baby_hair" and _opt.has("face"):
				known[part] = true
				continue
			var triangles := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			known[part] = true
			if part == "skin_0":
				skull = mesh.mesh.surface_get_arrays(i)
				skull_skin = mesh.skin
			if part.begins_with("eye_"):
				if not _new_eyes:
					var side := "Left" if part.begins_with("eye_L") else "Right"
					eyes[side] = _eye(person, arrays, back, side)
					head.add_child(eyes[side])
			elif part == "lid_edge" and _new_eyes:
				pass # the fitted lids have their own
			else:
				var body_skin := part.begins_with("body_")
				var material: Material
				if part.begins_with("cover"):
					material = _cover()
				else:
					material = _body_skin(part, arrays, hidden) if body_skin else _face_material(part)
				if not material:
					return false
				if triangles >= REMNANT:
					bones.add_child(_part(mesh, i, arrays, part, material, body_skin or part.begins_with("skin_"), false))
				_hidden(bones, mesh, part, material, hidden, false)
		mesh.free()

	for mesh: MeshInstance3D in worn.find_children("*", "MeshInstance3D", true, false):
		var piece := String(mesh.name)
		bones.add_child(_part(mesh, 0, mesh.mesh.surface_get_arrays(0), piece, _cloth(piece), true, true))
		bones.get_child(-1).set_meta(&"slot", piece)
		_hidden(bones, mesh, piece, bones.get_child(-1).mesh.surface_get_material(0), _aside(piece, aside.left.get(piece, {})), true)
	worn.free()
	from.free()
	if not known.has("baby_hair") and not _opt.has("face"):
		_hairline(head)
	var springs := _hair(head) if not _opt.has("face") else null
	for layer: MeshInstance3D in head.find_children("*Scalp", "MeshInstance3D", true, false):
		_bend_with(layer, skull, skull_skin, bones, made["Head"] * head.transform)
	if springs and FileAccess.file_exists(_staged("hair_shapes.json")):
		HairBody.capsules(springs, _json(_staged("hair_shapes.json")), bones)
	elif springs and not _balls(springs, bones, mount, made):
		return false

	var behaviour := Behaviour.new()
	behaviour.name = "VitruvianBody"
	bones.add_child(behaviour)
	_eye_settings(person)
	if _new_eyes:
		eyes = _wear_new_eyes(person, bones, head, made["Head"] * head.transform)
		if eyes.is_empty():
			return false
	behaviour.person = _save(person, _out + "person.res")
	behaviour.eye_left = eyes.Left
	behaviour.eye_right = eyes.Right
	behaviour.hair_swing = springs
	if springs and _json(_staged("hair_swing.json")).has("momentum"):
		springs.set_meta(&"momentum", _json(_staged("hair_swing.json")).momentum)
	if springs and _json(_staged("hair_swing.json")).get("groomed", false):
		springs.set_meta(&"groomed", true)
	behaviour.hair_catches = _json(_staged("hair_swing.json")).get("wind", 1.0)
	behaviour.slots = slots
	_sheaths(bones)
	_own(body, body)
	bones.unique_name_in_owner = true
	var scene := PackedScene.new()
	scene.pack(body)
	if not _save(scene, _out + "body.scn"):
		return false
	body.free()
	_write_model()
	if not _opt.has("face"):
		_write_definition()
	_report()
	return true


## Where a person's stage file is: with the hairstyle being tried on if it has one of that name, otherwise with the rest.
func _staged(file: String) -> String:
	for folder in _stages:
		if FileAccess.file_exists(folder + "/" + file):
			return folder + "/" + file
	return _stages[-1] + "/" + file


# --- meshes


## The parts of one surface that garments hide. Each is a mesh of its own, tagged with the outfits it shows under
## (vitruvian_body.gd, SHOWS), and starts out of sight because everything is worn.
func _hidden(bones: Skeleton3D, mesh: MeshInstance3D, part: String, material: Material, hidden: Dictionary, weld: bool) -> void:
	for shows: String in hidden:
		var arrays: Array = hidden[shows]
		if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 < REMNANT:
			continue
		var like := MeshInstance3D.new()
		like.mesh = _put_aside(part, shows).get_mesh()
		like.mesh.resource_name = _put_aside(part, shows).resource_name
		like.skin = mesh.skin
		var made := _part(like, 0, arrays, part, material, true, weld)
		like.free()
		made.name = "%sUnder%s" % [part.to_pascal_case(), shows]
		made.set_meta(&"shows", int(shows))
		made.visible = false
		bones.add_child(made)


## The arrays of the meshes that hold what garments hide of one part, by the outfits they show under. No node of the file
## shows these meshes; wear.py put them there.
func _aside(part: String, keys: Dictionary) -> Dictionary:
	var out := {}
	for shows: String in keys:
		out[shows] = _put_aside(part, shows).get_surface_arrays(0)
	return out


func _put_aside(part: String, shows: String) -> ImporterMesh:
	for named: String in _read: # the reader puts the scene's name in front
		if named.ends_with("%s_under_%s" % [part, shows]):
			return _read[named]
	push_error("%s has nothing kept aside for outfits %s: dress them again" % [part, shows])
	return null


## The plain underwear that is there whenever the garment over it is not.
func _cover() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.17, 0.17, 0.19)
	m.roughness = 0.9
	return m


func _part(from: MeshInstance3D, surface: int, arrays: Array, part: String, material: Material, lods: bool, weld: bool) -> MeshInstance3D:
	var source: ArrayMesh = from.mesh
	# From the reader's own copy, because a renderer that draws nothing does not give a mesh's shapes back.
	var read: ImporterMesh = _read[source.resource_name]
	var keep := _weld(arrays, weld)
	var base := _pick(arrays, keep)
	var now: PackedInt32Array = keep.now
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in index.size():
		index[i] = now[index[i]]
	base[Mesh.ARRAY_INDEX] = index
	if weld:
		base[Mesh.ARRAY_TANGENT] = null # cloth.gdshader works its own out
	var made := ImporterMesh.new()
	made.set_blend_shape_mode(source.blend_shape_mode)
	var names := PackedStringArray()
	var shapes: Array[Array] = []
	for s in read.get_blend_shape_count():
		names.append(read.get_blend_shape_name(s))
		shapes.append(_pick(read.get_surface_blend_shape_arrays(surface, s), keep))
	var refitted := _new_eyes != null and _new_eyes.has(part) and not source.resource_name.contains("_under_")
	if refitted and not _new_eyes.refit(part, base, names, shapes):
		return null
	var rest: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var kept: Array[Array] = []
	var least := BABY_HAIR_MOVES if part == "baby_hair" else MOVES
	for s in shapes.size():
		var moved: PackedVector3Array = shapes[s][Mesh.ARRAY_VERTEX]
		var far := 0.0
		for i in rest.size():
			far = maxf(far, rest[i].distance_squared_to(moved[i]))
		if far > least * least:
			if weld:
				shapes[s][Mesh.ARRAY_TANGENT] = null
			made.add_blend_shape(names[s])
			kept.append(shapes[s])
	var named := String(NAMES.get(part, part))
	material.resource_name = named
	if refitted and part == "lids": # a wet strip for each eye, hung from the skull (_wear_new_eyes)
		for side in NewEyes.SIDES:
			var one := base.duplicate()
			one[Mesh.ARRAY_INDEX] = _new_eyes.strip(base, side)
			one[Mesh.ARRAY_BONES] = null
			one[Mesh.ARRAY_WEIGHTS] = null
			made.add_surface(Mesh.PRIMITIVE_TRIANGLES, one, kept, {}, null, named + side)
	else:
		made.add_surface(Mesh.PRIMITIVE_TRIANGLES, base, kept, {}, material, named,
				from.mesh.surface_get_format(surface) & CUSTOMS)
	if lods:
		made.generate_lods(25.0, 60.0, [])
	var out := MeshInstance3D.new()
	out.name = part.to_pascal_case()
	out.mesh = made.get_mesh()
	out.mesh.resource_name = named
	if from.skin:
		out.skin = from.skin
		out.skeleton = NodePath("..")
	out.extra_cull_margin = 0.5
	if part in SHADOWLESS:
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part in SEEN_WITHIN:
		out.visibility_range_end = SEEN_WITHIN[part]
		out.visibility_range_end_margin = HAIR_FAR_MARGIN
	if part == "baby_hair": # blended, so it can fade
		out.visibility_range_end_margin = BABY_HAIR_FADES
		out.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	print("  %-10s %6d points (%d before) %6d triangles, %d shapes" % [part, rest.size(),
			(arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), index.size() / 3, kept.size()])
	if lods:
		print("    coarser ones: ", range(made.get_surface_lod_count(0)).map(func(i: int) -> int: return made.get_surface_lod_indices(0, i).size() / 3))
	return out


## Share of a mesh's triangles that face the same way as the normals of their points. Godot's front faces run clockwise.
func _outward(arrays: Array) -> float:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var agree := 0
	for i in range(0, index.size(), 3):
		var a := index[i]
		var b := index[i + 1]
		var c := index[i + 2]
		var faces := (points[c] - points[a]).cross(points[b] - points[a])
		agree += int(faces.dot(normals[a] + normals[b] + normals[c]) > 0.0)
	return agree / (index.size() / 3.0)


## Which points to keep, `old` by new number, and `now`, the new number of every old one. Unused points always go;
## with `weld`, points that agree in place, normal and picture become one.
func _weld(arrays: Array, weld: bool) -> Dictionary:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var now := PackedInt32Array()
	now.resize(points.size())
	now.fill(-1)
	var old := PackedInt32Array()
	var seen := {}
	for i in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
		if now[i] >= 0:
			continue
		if weld:
			var key := [points[i], normals[i].snappedf(0.001), uvs[i]]
			var same: int = seen.get(key, -1)
			if same >= 0:
				now[i] = same
				continue
			seen[key] = old.size()
		now[i] = old.size()
		old.append(i)
	return {old = old, now = now}


func _pick(arrays: Array, keep: Dictionary) -> Array:
	var old: PackedInt32Array = keep.old
	var points: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for kind in Mesh.ARRAY_MAX:
		if kind == Mesh.ARRAY_INDEX or arrays[kind] == null:
			continue
		var all: Variant = arrays[kind]
		var each: int = all.size() / points
		var picked: Variant = all.duplicate()
		picked.resize(old.size() * each)
		for i in old.size():
			for k in each:
				picked[i * each + k] = all[old[i] * each + k]
		out[kind] = picked
	return out


# --- materials


func _skin(albedo: Texture2D, normal: Texture2D, rough: Texture2D, pores: float) -> ShaderMaterial:
	var white := _white()
	var m := _material("res://tools/body_lab/godot/skin.gdshader", {
		"texture_albedo": albedo, "texture_normal": normal,
		"texture_roughness": rough if rough else white, "roughness": 1.0 if rough else 0.616, "specular": 0.5,
		"texture_metallic": white, "ambient_occlusion_texture": white, "texture_translucency": white,
		"use_micro_detail": true, "micro_detail_scale": pores,
		"texture_micro_detail": load("res://addons/human_shaders/Resources/MicroDetail/skin_micro_nrm_ao.png"),
		"use_noise": false, "subsurface_scattering_strength": 0.12, "tinted_shadow_penumbra": true,
	})
	var own := _json(_staged("skin.json")) # takes back what the pore picture adds, so the skin keeps its own colour
	if own.has("albedo"):
		m.set_shader_parameter("albedo", _colour(own.albedo).linear_to_srgb())
	return m


## Clothes hide most of a body sheet, so only the square that shows is kept, at full detail. Moves the part's picture
## coordinates to match.
func _body_skin(part: String, arrays: Array, hidden := {}) -> ShaderMaterial:
	const GRID := 128
	const MARGIN := 24.0
	var n := part.get_slice("_", 1)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var box := Rect2(uvs[arrays[Mesh.ARRAY_INDEX][0]], Vector2.ZERO)
	for i in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
		box = box.expand(uvs[i])
	for shows: String in hidden:
		for uv in hidden[shows][Mesh.ARRAY_TEX_UV] as PackedVector2Array:
			box = box.expand(uv)
	var size := Image.load_from_file(_staged("bskin%s.png" % n)).get_width()
	var low := Vector2i(((box.position * size - Vector2.ONE * MARGIN) / GRID).floor()).clampi(0, size / GRID)
	var high := Vector2i(((box.end * size + Vector2.ONE * MARGIN) / GRID).ceil()).clampi(0, size / GRID)
	var side := maxi(high.x - low.x, high.y - low.y) * GRID
	var cut := Rect2i(0, 0, size, size)
	if side < size and Rect2(0, 0, 1, 1).encloses(box):
		cut = Rect2i((low * GRID).min(Vector2i.ONE * (size - side)), Vector2i(side, side))
		for i in uvs.size():
			uvs[i] = (uvs[i] * size - Vector2(cut.position)) / side
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		for shows: String in hidden:
			var under: PackedVector2Array = hidden[shows][Mesh.ARRAY_TEX_UV]
			for i in under.size():
				under[i] = (under[i] * size - Vector2(cut.position)) / side
			hidden[shows][Mesh.ARRAY_TEX_UV] = under
	print("  %s: kept %d of %d of its sheet" % [part, cut.size.x, size])
	return _skin(_picture(_staged("bskin%s.png" % n), _out, true, cut, false, "", BODY_SHEET), _picture(_staged("bnorm%s.png" % n), _out, false, cut, false, "", BODY_SHEET),
			_picture(_staged("brough%s.png" % n), _out, false, cut, true, "", BODY_SHEET), BODY_PORES[n] * cut.size.x / size)


func _face_material(part: String) -> ShaderMaterial:
	if part.begins_with("skin_"):
		var n := part.get_slice("_", 1)
		var rough := _staged("rough%s.png" % n)
		if n == "0" and not FileAccess.file_exists(rough):
			rough = ProjectSettings.globalize_path(LAB + "skin/female_0_rough.png")
		var colour: String = _new_eyes.folder + "skin.png" if _new_eyes and n == "0" else _staged("skin%s.png" % n)
		var bumps := _staged("norm%s.png" % n)
		if _new_eyes and n == "0" and FileAccess.file_exists(_new_eyes.folder + "norm0.png"): # Vitruvian's own upper lid, from eye_unit/lid_paint.py
			bumps = _new_eyes.folder + "norm0.png"
			rough = _new_eyes.folder + "rough0.png"
		var size := Image.load_from_file(_staged("skin%s.png" % n)).get_width() # the fitted one was drawn on a larger sheet
		var face := _skin(_picture(colour, _face_home, true, Rect2i(), false, "", size), _picture(bumps, _face_home, false),
				_picture(rough, _face_home, false, Rect2i(), true) if FileAccess.file_exists(rough) else null, PORES[n])
		if FileAccess.file_exists(_staged("thin%s.png" % n)): # the ears, from heads/thin_pass/thin.py
			face.set_shader_parameter("texture_thin", _picture(_staged("thin%s.png" % n), _face_home, false, Rect2i(), true))
		var own := _json(_staged("skin.json"))
		if n == "0" and own.has("wrinkles"): # from heads/wrinkles/draw.py: one picture for everyone, each face its own strengths
			face.set_shader_parameter("texture_wrinkles", _picture(ProjectSettings.globalize_path(LAB + "heads/wrinkles/wrinkles.png"),
					_shared, false, Rect2i(), false, "face"))
			face.set_shader_parameter("wrinkle_strength", Vector4(own.wrinkles[0], own.wrinkles[1], own.wrinkles[2], own.wrinkles[3]))
		return face
	match part:
		"mouth":
			var own := _json(_staged("mouth.json"))
			var skin := ProjectSettings.globalize_path(LAB + "skin/")
			var m := _material(TOOLS + ("mouth_bounce.gdshader" if own.get("bounce", false) or own.has("teeth_tint") else "mouth.gdshader"), {
				"color_picture": _picture(skin + "mouth_color.png", _shared, true),
				"roughness_picture": _picture(skin + "mouth_rough.png", _shared, false),
				"height_picture": _picture(skin + "mouth_height.exr", _shared, false)})
			if own.has("teeth_tint"):
				m.set_shader_parameter("teeth_tint", _v(own.teeth_tint))
			for setting: String in own.get("shade", {}):
				var to: Variant = own.shade[setting]
				m.set_shader_parameter(setting, Color(to[0], to[1], to[2]) if to is Array else to)
			return m
		"lids", "lid_edge":
			var own: Dictionary = _json(_staged("eye.json")).get("lids", {})
			var set_to := {}
			for setting: String in own:
				set_to[setting] = _v(own[setting]) if own[setting] is Array else own[setting]
			return _material(TOOLS + "lid_rim.gdshader", set_to)
		"hair_cap":
			return _material(TOOLS + "hair_cap.gdshader", {"colour_picture": _picture(_staged("hair_cap.png"), _out, false)})
		"brows", "lashes", "brow_shade", "baby_hair":
			return _face_hair(part)
	push_error("Unknown part of the model: " + part)
	return null


## Colours come from the person's hair.json (brows, brows_light, lashes, lashes_light, and shade, how strong the sheet under
## the brow is): beside the head, else with the head's own approved stage, else near-black.
func _face_hair(part: String) -> ShaderMaterial:
	var own := _json(_staged("hair.json"))
	if own.is_empty():
		own = _json(ProjectSettings.globalize_path(LAB + "heads/head%s/hair/faithful_stage/hair.json" % _opt["id"].right(1)))
	var kind := "lashes" if part == "lashes" else "brows"
	var m := _material(TOOLS + ("hair_shade.gdshader" if part == "brow_shade" else "hair.gdshader"), {
		"colour": HAIR_COLOUR.darkened(0.8) if part == "lashes" else HAIR_COLOUR,
		"light_colour": HAIR_COLOUR.lightened(0.05 if part == "lashes" else 0.12)})
	m.render_priority = 1 # over the scalp-hair layer, which is see-through too
	if part == "brows":
		m.set_shader_parameter("fade", 0.6)
		m.set_shader_parameter("cover", 0.92)
	if part != "baby_hair" and own.has(kind):
		m.set_shader_parameter("colour", _colour(own[kind]))
		m.set_shader_parameter("light_colour", _colour(own[kind + "_light"]))
	if part == "brow_shade" and own.has("shade"):
		m.set_shader_parameter("strength", own.shade)
	return m


func _cloth(piece: String) -> ShaderMaterial:
	var made: String = _opt.get("made", _from + "/made")
	if not FileAccess.file_exists("%s/%s/colour.png" % [made, piece]):
		made = ProjectSettings.globalize_path(LAB + "clothes/moulded")
	var made_of: Dictionary = FABRICS[piece]
	var settings := {
		"colour": _picture("%s/%s/colour.png" % [made, piece], _shared, true, Rect2i(), false, piece),
		"folds": _picture("%s/%s/normal.png" % [made, piece], _shared, false, Rect2i(), false, piece),
		"weave": _picture(ProjectSettings.globalize_path(TOOLS + "weaves/%s.png" % made_of.weave), _shared, false, Rect2i(), false, "weave"),
		"weave_repeats": roundf(made_of.sheet / made_of.tile)}
	for key: String in made_of:
		if key not in ["shader", "weave", "tile", "sheet"]:
			settings[key] = made_of[key]
	return _material(TOOLS + made_of.shader + ".gdshader", settings)


## The fine hairs along the hairline, which move with the brow, when the hairstyle came after the person was put together:
## they are then in the hairstyle's own head file, and not in model.glb.
func _hairline(head: Node3D) -> void:
	var file: String = _stages[0] + "/head4.glb"
	if not FileAccess.file_exists(file):
		return
	var from := _glb(file)
	for mesh: MeshInstance3D in from.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			if part == "baby_hair":
				var made := _part(mesh, i, mesh.mesh.surface_get_arrays(i), part, _face_material(part), false, false)
				made.transform = mesh.transform
				head.add_child(made)
	from.free()


## Whether every word in the hairstyle's files is one this tool knows.
func _hair_words() -> bool:
	var own := _json(_staged("hair.json"))
	var wrong := []
	for key: String in own:
		if key not in HAIR_KEYS:
			wrong.append("hair.json: " + key)
	if own.has("hair") and own.has("tint"):
		wrong.append("hair.json: both hair and tint")
	var settings: Array = (load(TOOLS + "hair_sheets.gdshader") as Shader).get_shader_uniform_list().map(
			func(u: Dictionary) -> String: return u.name)
	var look: Dictionary = own.get("hair_look", {})
	for key: String in look:
		if key not in settings or not look[key] is float:
			wrong.append("hair.json, hair_look: " + key)
	var strands := []
	for kind: String in ["hair_sheets_v2", "hair_ropes_v2"]:
		strands.append_array((load(TOOLS + kind + ".gdshader") as Shader).get_shader_uniform_list().map(
				func(u: Dictionary) -> String: return u.name))
	var strand_look: Dictionary = own.get("strand_look", {})
	for key: String in strand_look:
		if key not in strands or not (strand_look[key] is float or strand_look[key] is Array and strand_look[key].size() == 3):
			wrong.append("hair.json, strand_look: " + key)
	for key: String in _json(_staged("hair_swing.json")):
		if key not in SWING_KEYS:
			wrong.append("hair_swing.json: " + key)
	for word: String in wrong:
		push_error("Not something this tool can use, in " + word)
	return wrong.is_empty()


## Loose hair and braids, on their own skeleton with springs. Returns the springs, or null for hair that does not move.
## A lighter hair_far.glb hangs on the same bones, and takes over at a distance.
func _hair(head: Node3D) -> SpringBoneSimulator3D:
	if not FileAccess.file_exists(_staged("hair.glb")):
		return null
	var from := _glb(_staged("hair.glb"))
	from.name = "Hair"
	head.add_child(from)
	_disown(from)
	var near := _dress(from)
	var bones: Skeleton3D
	for found: Skeleton3D in from.find_children("*", "Skeleton3D", true, false):
		bones = found
	if FileAccess.file_exists(_staged("hair_far.glb")):
		var light := _glb(_staged("hair_far.glb"))
		for part in near:
			if part.name == HAIR_STAYS:
				continue
			part.visibility_range_end = HAIR_FAR + HAIR_FAR_OVERLAP
			part.visibility_range_end_margin = HAIR_FAR_MARGIN
		for part in _dress(light, "far_"):
			part.name = "Far" + part.name
			part.visibility_range_begin = HAIR_FAR - HAIR_FAR_OVERLAP
			part.visibility_range_begin_margin = HAIR_FAR_MARGIN
			var onto: Node = from
			if part.skin:
				var own: Skeleton3D = part.get_parent()
				assert(own.get_concatenated_bone_names() == bones.get_concatenated_bone_names())
				onto = bones
			part.get_parent().remove_child(part)
			onto.add_child(part)
		light.free()
	if bones and FileAccess.file_exists(_staged("hair_shapes.json")): # fitted to the person's own skin and clothes, with springs to match
		var swing := _json(_staged("hair_swing.json"))
		var springs := HairBody.springs(bones, swing, _json(_staged("hair_shapes.json")))
		for i in (swing.get("drags", []) as Array).size(): # each twist loses its swing at its own pace, so they do not go as one
			springs.set_drag(i, swing.drags[i])
		return springs
	return _swing(bones) if bones else null


## Lets the painted hair layer bend with the skin it lies on, which follows the neck low on the back of the head. Held by the
## skull alone it sank into the skin there and ended in a hard edge. `into` takes the head file's space to the body's.
func _bend_with(layer: MeshInstance3D, skin: Array, binds: Skin, bones: Skeleton3D, into: Transform3D) -> void:
	const CELL := 0.002
	var under: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = skin[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = skin[Mesh.ARRAY_WEIGHTS]
	var each := ids.size() / under.size()
	var cells := {}
	for i in under.size():
		cells.get_or_add(Vector3i((under[i] / CELL).floor()), []).append(i)
	var arrays := layer.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	var own_ids := PackedInt32Array()
	var own_weights := PackedFloat32Array()
	var to := into * layer.transform
	var worst := 0.0
	for i in points.size():
		points[i] = to * points[i]
		normals[i] = to.basis * normals[i]
		var t := to.basis * Vector3(tangents[i * 4], tangents[i * 4 + 1], tangents[i * 4 + 2])
		for k in 3:
			tangents[i * 4 + k] = t[k]
		var near := []
		var cell := Vector3i((points[i] / CELL).floor())
		for x in range(-1, 2):
			for y in range(-1, 2):
				for z in range(-1, 2):
					near.append_array(cells.get(cell + Vector3i(x, y, z), []))
		var best := -1
		var least := INF
		for j: int in (near if near else range(under.size())):
			var far := points[i].distance_squared_to(under[j])
			if far < least:
				least = far
				best = j
		worst = maxf(worst, least)
		own_ids.append_array(ids.slice(best * each, (best + 1) * each))
		own_weights.append_array(weights.slice(best * each, (best + 1) * each))
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_BONES] = own_ids
	arrays[Mesh.ARRAY_WEIGHTS] = own_weights
	var bent := ArrayMesh.new()
	bent.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if each == 8 else 0)
	bent.surface_set_material(0, layer.mesh.surface_get_material(0))
	bent.surface_set_name(0, layer.mesh.surface_get_name(0))
	bent.resource_name = layer.mesh.resource_name
	layer.mesh = bent
	layer.transform = Transform3D.IDENTITY
	layer.get_parent().remove_child(layer)
	bones.add_child(layer)
	layer.skin = binds
	layer.skeleton = NodePath("..")
	print("  %s bends with the skin, at most %.1f mm from the point it follows" % [layer.name, sqrt(worst) * 1000.0])


## Gives the parts of a hair file their materials, each part as a mesh of its own.
func _dress(from: Node, which := "") -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var own := _json(_staged("hair.json"))
	for mesh: MeshInstance3D in from.find_children("*", "MeshInstance3D", true, false):
		mesh.name = "Whole" # leaves the names of its parts free
		for i in mesh.mesh.get_surface_count():
			var part := mesh.mesh.surface_get_material(i).resource_name
			if part == "sheets" and FileAccess.file_exists(_staged("hair_sheets.res")):
				out.append_array(_strands(mesh))
				continue
			if FileAccess.file_exists(_staged(which + part + ".res")):
				out.append(_rope(mesh, part, which))
				continue
			var ropes: bool = part.begins_with("sheets") and mesh.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_CUSTOM1 != 0
			var kind := "hair_cap" if part == "scalp" else "hair_sheets" if part.begins_with("sheets") else "hair_cards"
			var settings := {"colour_picture": _picture(_staged("%s_colour.png" % part), _out, false)}
			if part != "scalp":
				settings["normal_picture"] = _picture(_staged("%s_normal.png" % part), _out, false)
			if kind == "hair_sheets":
				settings.merge(own.get("hair_look", {}))
				if own.has("hair") or own.has("tint"):
					settings["tint"] = _colour(own.get("hair", own.get("tint")))
			var shader := "hair_ropes" if ropes else kind
			if ropes:
				settings.merge(_solid_head())
			var m := _material(TOOLS + shader + ".gdshader", settings)
			if kind == "hair_sheets":
				m.next_pass = _material(TOOLS + shader + "_edge.gdshader", settings)
			var made := _part(mesh, i, mesh.mesh.surface_get_arrays(i), part, m, false, false)
			made.mesh.resource_name = "groom_" + part
			made.transform = mesh.transform
			made.skeleton = mesh.skeleton
			mesh.get_parent().add_child(made)
			out.append(made)
		mesh.free()
	return out


## The head as a volume, for twists and braids (reports/body_lab/cast/hair/m1_v2): each is kept out of it as a whole.
func _solid_head() -> Dictionary:
	if not FileAccess.file_exists(_staged("body_shape.json")):
		return {}
	var size := _json(_staged("body_shape.json"))
	var to := _out + "body_shape.res"
	DirAccess.copy_absolute(ProjectSettings.globalize_path(_staged("body_shape.res")), ProjectSettings.globalize_path(to))
	return {body_shape = load(to), body_on = 1.0, body_low = _v(size.low), body_high = _v(size.high), body_range = Vector2(size.deep, size.out)}


## Braids and twists, and the fuzz on them, of the second kind (reports/body_lab/cast/hair/w4_v2): the mesh is made ready beforehand,
## the pictures are the usual ones. The strand_look of hair.json may set any number of the shader's.
func _rope(like: MeshInstance3D, part: String, which: String) -> MeshInstance3D:
	var solid := part in ["sheets_rope", "sheets_twist"]
	var mesh := ResourceLoader.load(_staged(which + part + ".res"), "", ResourceLoader.CACHE_MODE_IGNORE)
	mesh.resource_name = "groom_" + which + part
	var own := _json(_staged("hair.json"))
	var settings := {cover_picture = _picture(_staged(part + "_colour.png"), _out, false),
			relief_picture = _picture(_staged(part + "_normal.png"), _out, false),
			lock_swing = 0.3, lock_open = 0.45, lock_body = 0.0, crown_lift = 0.0, weave = 0.0, body_soft = 0.002, body_layers = 0.0}
	if own.has("hair") or own.has("tint"):
		settings["tint"] = _colour(own.get("hair", own.get("tint")))
	var look: Dictionary = own.get("strand_look", {})
	for key: String in look:
		settings[key] = _colour(look[key]) if key == "tint" else _v(look[key]) if look[key] is Array else look[key]
	if FileAccess.file_exists(_staged("body_shape.json")):
		var size := _json(_staged("body_shape.json"))
		settings.merge({body_on = 1.0, body_low = _v(size.low), body_high = _v(size.high), body_range = Vector2(size.deep, size.out)})
		for file: String in ["body_shape", "body_goes"]:
			DirAccess.copy_absolute(ProjectSettings.globalize_path(_staged(file + ".res")), ProjectSettings.globalize_path(_out + file + ".res"))
			settings[file] = load(_out + file + ".res")
	var made := MeshInstance3D.new()
	made.name = part.to_pascal_case()
	made.mesh = _save(mesh, _out + which + part + ".res")
	var material := _material(TOOLS + ("hair_ropes_v2" if solid else "hair_fuzz_v2") + ".gdshader", settings)
	if not solid:
		material.next_pass = _material(TOOLS + "hair_fuzz_v2_edge.gdshader", settings)
		made.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	made.material_override = material
	made.transform = like.transform
	made.extra_cull_margin = 0.5
	if like.skin:
		made.skin = like.skin
		made.skeleton = like.skeleton
		made.set_meta(&"strands", true)
	like.get_parent().add_child(made)
	return made


## Loose hair of the second kind (reports/body_lab/cast/hair/w6_cards_v2): meshes made ready beforehand, because its shader needs
## more for each corner than a glTF file's reader hands on. The hair_look of hair.json belongs to the older shader and is not used;
## its strand_look is for this one: "tint", a plain picture colour, "skull" and "skull_size", the egg in the face, or any number.
func _strands(like: MeshInstance3D) -> Array[MeshInstance3D]:
	const NONE := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	const ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var ready := {}
	for file: String in ["hair_a", "hair_b", "hair_c", "hair_sheets", "hair_shadow", "hair_loose"]:
		var what := ResourceLoader.load(_staged(file + ".res"), "", ResourceLoader.CACHE_MODE_IGNORE)
		if what is Texture2D:
			_pictures[_out + file + ".res"] = what.get_image().get_data_size()
		else:
			what.resource_name = "groom_" + file # unit_outline.gd leaves "groom" out
		ready[file] = _save(what, _out + file + ".res")
	var pictures := {cover_picture = ready.hair_a, relief_picture = ready.hair_b, way_picture = ready.hair_c}
	var solid := {} # the volume of the skin and clothes the hair is kept out of
	if FileAccess.file_exists(_staged("body_shape.json")):
		var size := _json(_staged("body_shape.json"))
		solid = {body_on = 1.0, body_low = _v(size.low), body_high = _v(size.high), body_range = Vector2(size.deep, size.out)}
		for file: String in ["body_shape", "body_goes"]:
			# copied as it is: without a graphics card Godot saves a volume empty
			DirAccess.copy_absolute(ProjectSettings.globalize_path(_staged(file + ".res")), ProjectSettings.globalize_path(_out + file + ".res"))
			solid[file] = load(_out + file + ".res")
	pictures.merge(solid)
	var own: Dictionary = _json(_staged("hair.json")).get("strand_look", {})
	for key: String in own:
		pictures[key] = _colour(own[key]) if key == "tint" else _v(own[key]) if own[key] is Array else own[key]
	var shadow := {cover_picture = ready.hair_a}
	shadow.merge(solid)
	var out: Array[MeshInstance3D] = []
	# Name, mesh, shader, shadow, how far it is seen (0: from everywhere).
	for p: Array in [["Sheets", "hair_sheets", "hair_sheets_v2", NONE, 0.0], ["SheetsSoft", "hair_sheets", "hair_sheets_v2_edge", NONE, 0.0],
			["SheetsShadow", "hair_shadow", "hair_shadow_v2", ONLY, 0.0], ["SheetsLoose", "hair_loose", "hair_strands_v2", NONE, 5.2]]:
		var made := MeshInstance3D.new()
		made.name = p[0]
		made.mesh = ready[p[1]]
		made.skin = like.skin
		made.transform = like.transform
		made.skeleton = like.skeleton
		made.material_override = _material(TOOLS + p[2] + ".gdshader", shadow if p[3] == ONLY else pictures)
		made.cast_shadow = p[3]
		made.visibility_range_end = p[4]
		made.extra_cull_margin = 0.5
		made.set_meta(&"strands", true)
		like.get_parent().add_child(made)
		out.append(made)
	return out


## Every braid, or part of loose hair, is a chain of bones hanging from its first joint, which stays with the head. Worked
## out on the physics tick, so the swing is the same at any frame rate. As head_stage.gd `_swing`.
func _swing(bones: Skeleton3D) -> SpringBoneSimulator3D:
	bones.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	var springs := SpringBoneSimulator3D.new()
	springs.name = "HairSwing"
	bones.add_child(springs)
	var own := _json(_staged("hair_swing.json"))
	var softer := Curve.new() # holds its shape near the scalp, loose at the tip
	softer.add_point(Vector2(0.0, 1.0))
	softer.add_point(Vector2(1.0, own.get("tip_softness", 0.8)))
	var chains := []
	for bone in bones.get_bone_count():
		if bones.get_bone_name(bone).ends_with("_0"):
			chains.append(bone)
	springs.setting_count = chains.size()
	for i in chains.size():
		var tip: int = chains[i]
		while not bones.get_bone_children(tip).is_empty():
			tip = bones.get_bone_children(tip)[0]
		springs.set_root_bone(i, chains[i])
		springs.set_end_bone(i, tip)
		springs.set_radius(i, own["radius"][i] if own.has("radius") else BRAID_RADIUS)
		springs.set_stiffness(i, own.get("stiffness", 0.7))
		springs.set_stiffness_damping_curve(i, softer)
		springs.set_drag(i, own.get("drag", 0.38))
	return springs


## What the hair may not swing into: hair_balls.json, a list of [x, y, z, radius] in the head file's space, which turn with
## the head, or [x, y, z, radius, "LeftShoulder"] for one that follows that bone of the body. `made` is where each bone stood
## when the body was made, the pose the balls were placed in.
func _balls(springs: SpringBoneSimulator3D, bones: Skeleton3D, head: BoneAttachment3D, made: Dictionary) -> bool:
	var mounts := {}
	var list: Variant = JSON.parse_string(FileAccess.get_file_as_string(_staged("hair_balls.json")))
	for ball: Variant in list if list is Array else []:
		var on := "Head"
		if ball is Array and ball.size() == 5 and ball[4] is String:
			on = ball[4]
		elif not ball is Array or ball.size() != 4:
			push_error("Not a ball: %s in hair_balls.json" % [ball])
			return false
		if not made.has(on):
			push_error("No bone %s in the body, for a ball in hair_balls.json" % on)
			return false
		var shape := SpringBoneCollisionSphere3D.new()
		shape.name = "Ball%d" % springs.get_child_count()
		shape.radius = ball[3]
		shape.position = _v(ball)
		springs.add_child(shape)
		if on == "Head":
			continue
		if not mounts.has(on):
			var mount := BoneAttachment3D.new()
			mount.name = "HairBalls" + on
			bones.add_child(mount)
			mount.bone_name = on
			mounts[on] = mount
		var carry := RemoteTransform3D.new()
		carry.name = shape.name
		carry.update_rotation = false
		carry.update_scale = false
		mounts[on].add_child(carry)
		var skull: Node3D = head.get_node("Head")
		carry.position = (made[on] as Transform3D).affine_inverse() * (made.Head as Transform3D) * skull.transform * _v(ball)
		carry.remote_path = carry.get_path_to(shape)
	for on: String in mounts:
		print("  %d hair balls follow %s" % [mounts[on].get_child_count(), on])
	return true


# --- eyes


## The eyes of a face that was fitted to them, and the wet strips of its lids, both hung from the skull. `from_head` goes from the head
## node's space to that of the meshes.
func _wear_new_eyes(person: Person, bones: Skeleton3D, head: Node3D, from_head: Transform3D) -> Dictionary:
	var path := _face_home + "eyes.res"
	if not _opt.has("face"):
		_save(_new_eyes.unit(from_head.affine_inverse(), person.eye_settings, self), path)
	person.eyes = load(path)
	person.eye_settings = {} # those are for the eye from before
	person.plain_eye_material = null
	if not person.eyes:
		return {}
	var lids: MeshInstance3D = bones.get_node(^"Lids")
	bones.remove_child(lids)
	lids.skin = null
	lids.skeleton = NodePath()
	lids.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lids.transform = from_head.affine_inverse()
	head.add_child(lids)
	var eyes := {}
	for side in NewEyes.SIDES:
		eyes[side] = _new_eyes.eye(person.eyes, side, self)
		head.add_child(eyes[side])
	if not _opt.has("face"):
		_new_lids_on_bare_scalp()
	return eyes


## Hair puts a picture of the face without painted hair on it, kept with the hair. With the new lids' insides on it, it goes to
## bare_skin.res in the face's own folder, which vitruvian_body.gd takes first. (The hair's own file cannot be written here: a renderer that
## draws nothing gives its volumes back empty.)
func _new_lids_on_bare_scalp() -> void:
	var path := "res://assets/characters/hair/heads/%s.res" % _id
	var hair: Resource = load(path) if ResourceLoader.exists(path) else null
	if not hair or not hair.bare_skin:
		return
	var was := Image.load_from_file(_staged("skin0.png"))
	var now := Image.load_from_file(_new_eyes.folder + "skin.png")
	var image: Image = hair.bare_skin.get_image()
	image.decompress()
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGB8)
	was.convert(Image.FORMAT_RGB8)
	now.convert(Image.FORMAT_RGB8)
	for from: Image in [was, now]:
		if from.get_size() != image.get_size():
			from.resize(image.get_width(), image.get_height(), Image.INTERPOLATE_LANCZOS)
	var changed := 0
	for y in now.get_height():
		for x in now.get_width():
			if was.get_pixel(x, y) != now.get_pixel(x, y):
				image.set_pixel(x, y, now.get_pixel(x, y))
				changed += 1
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	_save(ImageTexture.create_from_image(image), _face_home + "bare_skin.res")
	print("  %d of %d x %d pixels of the face without painted hair are the new lids'" % [changed, image.get_width(), image.get_height()])


## The drawn ball takes its size and place from the eye shell in the head file, as head_stage.gd `_round_eye`.
func _eye(person: Person, shell: Array, back: Transform3D, side: String) -> MeshInstance3D:
	var points: PackedVector3Array = back * (shell[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var box := AABB(points[0], Vector3.ZERO)
	for point in points:
		box = box.expand(point)
	var radius := maxf(box.size.x, box.size.y) / 2.0
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 2.0
	ball.radial_segments = 128
	ball.rings = 96
	ball.resource_name = "eyeball"
	var eye := MeshInstance3D.new()
	eye.name = side + "Eye"
	eye.mesh = ball
	eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	eye.position = Vector3(box.get_center().x, box.get_center().y, box.end.z - radius)
	eye.rotation.x = PI / 2.0
	person.lid_shade[side] = _lid_shade(shell)

	var plain := []
	plain.resize(Mesh.ARRAY_MAX)
	for kind in [Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV]:
		plain[kind] = shell[kind]
	plain[Mesh.ARRAY_VERTEX] = points
	var normals := PackedVector3Array()
	for n in shell[Mesh.ARRAY_NORMAL] as PackedVector3Array:
		normals.append((back.basis * n).normalized())
	plain[Mesh.ARRAY_NORMAL] = normals
	var turned := SurfaceTool.new()
	turned.create_from_arrays(plain)
	turned.generate_tangents()
	var mesh := turned.commit()
	mesh.resource_name = "eyeball"
	person.plain_eyes[side] = mesh
	return eye


## The lid shading in the shell's vertex colours, redrawn as a picture. The shell is 65 spokes of 40 points reaching 0.58
## of a half turn from the iris. As head_stage.gd `_lid_shade`.
func _lid_shade(arrays: Array) -> Texture2D:
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	assert(colours.size() == 65 * 40 and uvs[39].is_equal_approx(Vector2(1.08, 0.5)))
	var image := Image.create_empty(128, 128, false, Image.FORMAT_RF)
	for y in 128:
		for x in 128:
			var from := (Vector2(x, y) + Vector2(0.5, 0.5)) / 128.0 - Vector2(0.5, 0.5)
			var spoke := fposmod(atan2(-from.y, from.x), TAU) / TAU * 64.0
			var step := minf(from.length() / 0.58 * 39.0, 38.999)
			var a := int(spoke) * 40 + int(step)
			var near := lerpf(colours[a].r, colours[a + 1].r, fmod(step, 1.0))
			var far := lerpf(colours[a + 40].r, colours[a + 41].r, fmod(step, 1.0))
			image.set_pixel(x, y, Color(lerpf(near, far, fmod(spoke, 1.0)), 0, 0))
	return ImageTexture.create_from_image(image)


## eye.json holds settings of the paid eye shader. Three of its entries are for others: "glow" for
## eye_glow.gd, "lids" for lid_rim.gdshader (_face_material) and "free_eye" for the eye drawn where the paid one is not
## installed.
func _eye_settings(person: Person) -> void:
	var own := _json(_staged("eye.json"))
	for setting: String in own:
		var value: Variant = own[setting]
		if value is Dictionary:
			continue
		if value is Array:
			value = _colour(value)
		elif value is String and value.begins_with("res://"):
			value = _save(load(value).duplicate(true), _shared + value.get_file().get_basename() + ".res")
		person.eye_settings[setting] = value
	person.eye_glow = own.get("glow", {})
	var pictures := "res://addons/human_shaders/Resources/Eye/"
	person.plain_eye_material = _material("res://addons/human_shaders/eye_shader.gdshader", {
		"sclera_albedo_texture": load(pictures + "eye_sclera_diff.png"), "iris_albedo_texture": load(pictures + "eye_iris_diff.png"),
		"sclera_normal_texture": load(pictures + "eye_sclera_nrm.png"), "iris_normal_texture": load(pictures + "eye_iris_nrm.png"),
		"texture_heightmap": load(pictures + "eye_iris_parallax.png"), "uv1_scale": Vector3.ONE, "uv1_offset": Vector3.ZERO})
	var free: Dictionary = own.get("free_eye", {})
	for setting: String in free:
		person.plain_eye_material.set_shader_parameter(setting, _colour(free[setting]) if free[setting] is Array else free[setting])


## Where a weapon that is not in the hand is carried, on the outside of the clothes. The game can find these itself
## (CharacterModel._onto_surface), but only on a mesh modelled in the skeleton's rest pose. These people were modelled with
## the arms lowered, and it would find the hanging hand instead of the hip.
func _sheaths(bones: Skeleton3D) -> void:
	var body := PackedVector3Array()
	for part in bones.get_children():
		if part is MeshInstance3D and part.skin:
			body.append_array(_at_rest(bones, part))
	for spec: SocketSpec in (load("res://data/sockets/humanoid.tres") as SocketProfile).sockets:
		if not spec.onto_surface:
			continue
		var placed := spec.place(bones)
		var wanted: Transform3D = placed.wanted
		var outward := wanted.basis.x
		var far := 0.0
		for v in body:
			var along := (v - wanted.origin).dot(outward)
			if along > far and along < SHEATH_FARTHEST and (v - wanted.origin - outward * along).length() < SHEATH_REACH:
				far = along
		wanted.origin += outward * far
		print("  %s: %.1f cm out from its bone" % [spec.socket, far * 100.0])
		var mount := BoneAttachment3D.new()
		mount.name = String(spec.socket).to_pascal_case()
		bones.add_child(mount)
		mount.bone_name = bones.get_bone_name(placed.bone)
		var socket := Node3D.new()
		socket.name = "Socket"
		socket.transform = bones.get_bone_global_rest(placed.bone).affine_inverse() * wanted
		mount.add_child(socket)


## A skinned mesh's points in the skeleton's rest pose, each carried by its heaviest bone.
func _at_rest(bones: Skeleton3D, part: MeshInstance3D) -> PackedVector3Array:
	var carry: Array[Transform3D] = []
	for i in part.skin.get_bind_count():
		var named := part.skin.get_bind_name(i)
		var bone := bones.find_bone(named) if named else part.skin.get_bind_bone(i)
		carry.append(bones.get_bone_global_rest(bone) * part.skin.get_bind_pose(i))
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var each := ids.size() / points.size()
	for i in points.size():
		var best := i * each
		for k in range(best + 1, (i + 1) * each):
			best = k if weights[k] > weights[best] else best
		points[i] = carry[ids[best]] * points[i]
	return points


# --- files


func _joints(person: Person, data: Dictionary) -> void:
	person.width = data.width
	for h: Dictionary in data.helpers:
		person.helpers.append({bone = h.bone, parent = h.parent, source = h.source, half = bool(h.half), swing = bool(h.swing),
				twist = float(h.twist), axis = _v(h.axis), head = _v(h.head), push = _v(h.push)})
	for f: Dictionary in data.fixes:
		person.fixes.append({source = f.source, axis = _v(f.axis), dirs = f.dirs.map(_v), inverse = f.inverse, shapes = f.shapes})
	var own := _json(_staged("soft.json")) # {"amount": 1.2, "Belly": 0.5}: this person against the rule, everywhere or in one area
	for s: Dictionary in data.get("soft", []):
		var much: float = float(own.get("amount", 1.0)) * float(own.get(String(s.area).trim_prefix("Left").trim_prefix("Right"), 1.0))
		person.soft.append({area = s.area, head = _v(s.head), follow = s.follow, amount = float(s.amount) * much})


func _material(shader: String, set_to: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	for key: String in set_to:
		m.set_shader_parameter(key, set_to[key])
	return m


func _white() -> Texture2D:
	var path := _shared + "white.res"
	if ResourceLoader.exists(path):
		return load(path)
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	image.fill(Color.WHITE)
	return _save(ImageTexture.create_from_image(image), path)


## One picture, compressed for the graphics card with its smaller copies: BC7, or BC1 at half the size for `plain` greys.
## A piece of clothing's picture is named by what is in it, so that people who wear the same thing load it once.
func _picture(from: String, into: String, colour: bool, cut := Rect2i(), plain := false, piece := "", most := 8192) -> Texture2D:
	var file := from.get_file().get_basename()
	if piece:
		file = "%s_%s_%s" % [piece, file, FileAccess.get_md5(from).left(8)]
	var path := into + file + ".res"
	var baked := ResourceLoader.exists(path) and (into == _shared or into != _out
			or _opt.has("keep") and FileAccess.get_modified_time(path) >= FileAccess.get_modified_time(from))
	if _pictures.has(path) or baked:
		var had: Texture2D = load(path)
		_pictures[path] = had.get_image().get_data_size()
		return had
	var image := Image.load_from_file(from)
	if not image:
		push_error("No picture " + from)
		return null
	if cut.has_area() and cut.size != image.get_size():
		image = image.get_region(cut)
	if image.get_width() > most:
		image.resize(most, most, Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	if image.get_format() < Image.FORMAT_RF: # the mouth's height picture stays as it is
		if plain:
			image.convert(Image.FORMAT_RGB8)
		image.compress(Image.COMPRESS_S3TC if plain else Image.COMPRESS_BPTC,
				Image.COMPRESS_SOURCE_SRGB if colour else Image.COMPRESS_SOURCE_GENERIC)
	_pictures[path] = image.get_data_size()
	return _save(ImageTexture.create_from_image(image), path)


func _save(what: Resource, path: String) -> Resource:
	var error := ResourceSaver.save(what, path, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Could not write %s: %s" % [path, error_string(error)])
		return null
	what.take_over_path(path)
	return what


func _write_model() -> void:
	var text := FileAccess.get_file_as_string(TOOLS + "bake_person_model.txt").replace("{ID}", _id)
	text = text.replace("{NAME}", "Vitruvian%sModel" % _id.to_pascal_case()).replace("{HEIGHT}", _opt.get("height", "1.7"))
	FileAccess.open("res://scenes/character_models/vitruvian_%s_model.tscn" % _id, FileAccess.WRITE).store_string(text)


func _write_definition() -> void:
	var face := _out + "portrait.res"
	var has_face := ResourceLoader.exists(face)
	var text := FileAccess.get_file_as_string(TOOLS + "bake_person_unit.txt").replace("{ID}", _id)
	text = text.replace("{NAME}", _opt.get("name", "Vitruvian " + _id.to_upper()))
	text = text.replace("{PORTRAIT_FILE}", "[ext_resource type=\"Texture2D\" path=\"%s\" id=\"4_portrait\"]\n" % face if has_face else "")
	text = text.replace("{PORTRAIT}", "portrait_texture = ExtResource(\"4_portrait\")\n" if has_face else "")
	FileAccess.open("res://data/units/npcs/vitruvian_%s.tres" % _id, FileAccess.WRITE).store_string(text)


func _report() -> void:
	var card := 0
	var shared := 0
	for path: String in _pictures:
		card += _pictures[path]
		shared += _pictures[path] if path.begins_with(_shared) else 0
	var disk := 0
	for file in DirAccess.get_files_at(_out):
		disk += FileAccess.open(_out + file, FileAccess.READ).get_length()
	print("baked %s: %.1f MB on disk; pictures on the graphics card %.1f MB, %.1f MB of it shared" % [_id, disk / 1048576.0,
			card / 1048576.0, shared / 1048576.0])


## `flags` as GLTFDocument takes them: 8 makes tangents.
func _glb(path: String, flags := 8) -> Node:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state, flags) != OK:
		push_error("Unreadable " + path)
		return null
	var scene := doc.generate_scene(state)
	for mesh in state.meshes:
		assert(not _read.has(mesh.mesh.resource_name))
		_read[mesh.mesh.resource_name] = mesh.mesh
	return scene


func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _adopt(node: Node, to: Node) -> void:
	_disown(node)
	node.get_parent().remove_child(node)
	to.add_child(node)


func _disown(node: Node) -> void:
	node.owner = null
	for child in node.get_children():
		_disown(child)


func _own(node: Node, top: Node) -> void:
	if node != top:
		node.owner = top
	for child in node.get_children():
		_own(child, top)


func _placed(b: Array, o: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]), Vector3(b[6], b[7], b[8])), Vector3(o[0], o[1], o[2]))


func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _colour(a: Array) -> Color:
	return Color(a[0], a[1], a[2])
