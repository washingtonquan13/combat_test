extends SkeletonModifier3D
## Everything a body-lab person does that a plain skinned mesh does not. Sits under the body's skeleton, one per body, and
## reads its numbers from a shared resource (vitruvian_person.gd).
##
## Joints: turns the helper bones (twist, half bend, elbow and knee points) and mixes the correction shapes of skin and
## clothes, after the animation and every other modifier have posed the 52 humanoid bones. Clips never need to know that
## these exist. Same maths as tools/body_lab/godot/body_helpers.gd.
## Softness: chest, belly, seat and thighs arrive a little late and settle, by the same rule on everybody (soft_body.gd).
## Clothes: wear() puts an ordinary garment on or takes it off. A garment is a mesh tagged with its slot; skin and cloth that
## garments hide are meshes of their own, tagged with the outfits they show under, so nothing hidden is drawn and no gap is left.
## Worn items: dress() puts them on over or in place of the ordinary garments, from files made for this person
## (tools/body_lab/godot/bake_outfit.gd), which are loaded only then.
## Eyes: Vitruvian's own on a face that was fitted to them (eye/worn_eyes.gd). On any other brobpy's paid eye where it is installed (it
## is not in git), otherwise the HumanShaders eye.

const Person := preload("res://systems/unit_system/vitruvian_person.gd")
const SoftBody := preload("res://systems/unit_system/soft_body.gd")
const PortraitLens := preload("res://systems/unit_system/portrait_lens.gd")
const WornEyes := preload("res://systems/unit_system/eye/worn_eyes.gd")
const HairBody := preload("res://systems/unit_system/hair_body.gd")
const HAIR_WIND := "res://systems/unit_system/hair_wind.gd"
const Beard := preload("res://systems/unit_system/beard.gd")
const Hair := preload("res://systems/unit_system/hair.gd")
## Where a beard sits on each person, by their folder's name (beard_face.gd). Who has none cannot wear one.
const BEARD_FACE := "res://assets/characters/beards/face_%s.res"
## A head as hair needs to know it. Who has none keeps the hair baked with the body.
const HAIR_HEAD := "res://assets/characters/hair/heads/%s.res"
## The face without painted hair, for one whose lids changed after its hair was made; otherwise it is kept with the head above.
const BARE_SKIN := "res://assets/characters/vitruvian/%s/bare_skin.res"
## The parts of the hair baked with a body.
const BAKED_HAIR: Array[StringName] = [&"Scalp", &"FarScalp", &"BabyHair"]
const SKIN := "res://tools/body_lab/godot/skin.gdshader"
## How far stubble goes from the colour of brows to that of the hair as it looks.
const STUBBLE_SHOWS := 0.65
const SKIN_COLOURS := "res://data/characters/skin/skin_colours.tres"
const EYE_GLOW := "res://systems/unit_system/eye_glow.gd"
const FIGHT_FACE := "res://systems/unit_system/fight_face.gd"
const ROUND_EYE := "res://addons/brobpy/combined/eye_human.tres"
## Turn of the iris and whites pictures, so that the two eyes are not copies.
const EYE_TURN := {"Left": 0.0, "Right": 0.37}
## What is in each slot when no item is: the ordinary clothes, and bare hands.
const ORDINARY: Dictionary[StringName, StringName] = {&"shirt": &"shirt", &"trousers": &"trousers", &"boots": &"boots", &"hands": &"hands"}
## Smallest change of a correction shape worth sending to the renderer.
const STEP := 0.002

@export var person: Person
## A MeshInstance3D, or for Vitruvian's own eye a node with its four pieces.
@export var eye_left: Node3D
@export var eye_right: Node3D
## How the hair's own springs were baked, if the hair moves; HairSprings swings it.
@export var hair_swing: SpringBoneSimulator3D
## How well the wind moves the hair: 1 for loose hair, less for heavy twists.
@export var hair_catches := 1.0
## The bit each garment slot has in an outfit's number, from reports/body_lab/clothes/seams.json.
@export var slots: Dictionary = {}

## The outfit's number: the bits of the slots that are worn.
var worn := 0

## What dress() put on: the file it came from -> its nodes, and the body's own parts it stands in for.
var _items := {}
## People somebody was already warned about.
static var _told := {}
## Null on a face that was not fitted to Vitruvian's eyes.
var _eyes: WornEyes
var _beard: Node3D
var _beard_style: BeardStyle
var _hair: Node3D
var _hair_wind: Node
var _bald := false
## Multiplies the colour of all skin.
var _skin_tone := Color.WHITE
## Null, or any part of it, is this person's own.
var _colours: LookColours
var _helpers: Array[Dictionary] = []
var _fixes: Array[Dictionary] = []
var _soft := SoftBody.new()


func _ready() -> void:
	_read_joints()
	if person.eyes:
		_eyes = WornEyes.new()
		_eyes.setup(person.eyes, eye_left, eye_right, get_parent().get_node(^"Skin0"), eye_left.get_parent().get_node(^"Lids"))
		add_child(_eyes)
	_colour_eyes()
	if person.eye_glow and (_eyes or ResourceLoader.exists(ROUND_EYE)): # the HumanShaders eye gives off no light
		_light_eyes()
	if person.fight_expression:
		_wear_fight_face()
	var lens := PortraitLens.new()
	lens.body = get_skeleton()
	lens.eye_left = eye_left
	lens.eye_right = eye_right
	add_child(lens)
	if hair_swing:
		var groomed: bool = hair_swing.get_meta(&"groomed", false)
		var springs := HairBody.take_over(hair_swing, get_skeleton())
		springs.set_groomed(groomed)
		# The springs add their gravity once a tick, so it is metres a second for one tick.
		springs.hang(0.0 if groomed else 9.8 / Engine.physics_ticks_per_second)
		# By path at run time: the baker loads this script without the game's autoloads, which the wind reads.
		var wind: Node = load(HAIR_WIND).new()
		wind.springs = springs
		wind.body = get_skeleton()
		wind.catches = hair_catches
		add_child(wind)
		_hair_wind = wind
	for slot: String in slots:
		worn |= int(slots[slot])
	get_skeleton().child_entered_tree.connect(_stay_last)
	_stay_last(null)


## Puts the garment in a slot on, or takes it off.
func wear(slot: StringName, on: bool) -> void:
	if not slots.has(String(slot)):
		push_error("No garment slot " + slot)
		return
	var bit := int(slots[String(slot)])
	worn = worn | bit if on else worn & ~bit
	_show()


func can_grow_beard() -> bool:
	return ResourceLoader.exists(BEARD_FACE % _who())


## Whose face this is, by the name of their folder.
func _who() -> String:
	return person.face if person.face else _whose_body()


## The folder this body itself is in: the same face in another body type has one of its own.
func _whose_body() -> String:
	return person.resource_path.get_base_dir().get_file()


## Hair lies on the face's head but keeps out of the body, so each body type may have files of its own.
func _hair_head() -> String:
	var own := HAIR_HEAD % _whose_body()
	return own if ResourceLoader.exists(own) else HAIR_HEAD % _who()


func _hair_fit(style: HairStyle) -> String:
	var own := style.fit_path(_whose_body())
	return own if ResourceLoader.exists(own) else style.fit_path(_who())


## Gives this body a beard or stubble in place of what it had; null shaves it. Best done before the body enters the
## world, so that everything that looks at its materials sees the ones it keeps.
func grow_beard(style: BeardStyle) -> void:
	if _beard:
		_beard.get_parent().remove_child(_beard)
		_beard.queue_free()
		_beard = null
	if style and not (style.is_available() and can_grow_beard()):
		push_warning("%s cannot grow '%s'." % [person.resource_path, style.resource_path])
		style = null
	_beard_style = style
	var on := _dress_skin()
	if style and style.hairs and on:
		_beard = Beard.new()
		_beard.setup(load(style.hairs), load(BEARD_FACE % _who()), on)
		get_parent().get_node(^"HeadMount/Head").add_child(_beard)
		_beard.wear_colour(_beard_colour(), load(BEARD_FACE % _who()))


func can_wear_hair(style: HairStyle) -> bool:
	return ResourceLoader.exists(_hair_head()) and style.fits(_who())


## Puts a hairstyle on in place of the hair this body has, the one baked with it included, which does not come back.
func wear_hair(style: HairStyle) -> void:
	if not can_wear_hair(style):
		push_warning("%s cannot wear '%s'." % [person.resource_path, style.resource_path])
		return
	var mount := get_parent().get_node(^"HeadMount/Head")
	if not _bald:
		_shave_baked(mount)
	if _hair:
		_hair.shave()
		_hair = null
	_dress_skin()
	if not style.is_shaved():
		_hair = Hair.new()
		mount.add_child(_hair)
		_hair.setup(load(style.cut_path()), load(_hair_fit(style)), load(_hair_head()), get_parent()) # get_skeleton() has none before the body is in the world
		if _colours:
			_hair.wear_colour(_colours.hair)


## Colours for hair, brows, beard and eyes; null is this person's own. The hair baked with a body keeps its colour.
func wear_colours(colours: LookColours) -> void:
	_colours = colours
	if _hair:
		_hair.wear_colour(colours.hair if colours else null)
	if _beard:
		_beard.wear_colour(_beard_colour(), load(BEARD_FACE % _who()))
	var brow_colour: HairColour = colours.for_brows() if colours else null
	for part: NodePath in [^"Brows", ^"BrowShade"]:
		var brows := get_parent().get_node_or_null(part) as MeshInstance3D
		if brows:
			var material: ShaderMaterial = null
			if brow_colour:
				material = brows.mesh.surface_get_material(0).duplicate()
				material.set_shader_parameter(&"colour", brow_colour.brows)
				material.set_shader_parameter(&"light_colour", brow_colour.brows_light)
			brows.set_surface_override_material(0, material)
	_dress_skin()
	if is_node_ready() and not person.eye_glow:
		_colour_eyes()


func _beard_colour() -> HairColour:
	return _colours.for_beard() if _colours else null


## Gives all skin, face and body alike, the colour `tone`, keeping what is this skin's own (SkinColours); white is the
## skin as scanned.
func tone_skin(tone: Color) -> void:
	_skin_tone = tone
	_dress_skin()
	for child in get_parent().get_children():
		var part := child as MeshInstance3D
		if not part or not part.mesh:
			continue
		for i in part.mesh.get_surface_count():
			var bare := part.mesh.surface_get_material(i) as ShaderMaterial
			# The face is _dress_skin()'s.
			if bare and bare.shader and bare.shader.resource_path == SKIN and bare.get_shader_parameter(&"texture_wrinkles") == null:
				part.set_surface_override_material(i, _toned(bare.duplicate(), false) if tone != Color.WHITE else null)


func _toned(skin: ShaderMaterial, is_face: bool) -> ShaderMaterial:
	if _skin_tone != Color.WHITE:
		(load(SKIN_COLOURS) as SkinColours).recolour(skin, _who(), _skin_tone, is_face)
	return skin


func _shave_baked(mount: Node) -> void:
	_bald = true
	if hair_swing:
		hair_swing.active = false
	hair_swing = null
	if _hair_wind:
		_hair_wind.free()
	var parts: Array[Node] = []
	for child in get_parent().get_children():
		if child.name in BAKED_HAIR or String(child.name).begins_with("HairOff"):
			parts.append(child)
	parts.append(mount.get_node_or_null(^"Hair")) # last, as the others still place its capsules
	for part: Node in parts:
		if part:
			part.get_parent().remove_child(part)
			part.queue_free()


## The face's skin with its tone, with stubble, and without painted hair, as it is now worn. Returns the face.
func _dress_skin() -> MeshInstance3D:
	var style := _beard_style
	var face: Resource = load(BEARD_FACE % _who()) if style else null
	var bare_skin: Texture2D = null
	if _bald:
		bare_skin = load(BARE_SKIN % _who()) if ResourceLoader.exists(BARE_SKIN % _who()) else load(_hair_head()).bare_skin
	var found: MeshInstance3D
	for child in get_parent().get_children():
		var part := child as MeshInstance3D
		if not part or part.find_blend_shape_by_name("jawOpen") < 0:
			continue
		for i in part.mesh.get_surface_count():
			var bare := part.mesh.surface_get_material(i) as ShaderMaterial
			if not bare or bare.get_shader_parameter(&"texture_wrinkles") == null:
				continue
			# Everybody with this face shares the skin, so a bearded one has a copy.
			var skin: ShaderMaterial = null
			if style or bare_skin or _skin_tone != Color.WHITE:
				skin = _toned(bare.duplicate(), true)
			if bare_skin:
				skin.set_shader_parameter(&"texture_albedo", bare_skin)
			if style:
				skin.set_shader_parameter(&"texture_stubble", load(style.stubble))
				skin.set_shader_parameter(&"stubble_amount", 1.0)
				skin.set_shader_parameter(&"stubble_bed", style.bed)
				var colour := _beard_colour()
				var roots := [face.stubble_tint, face.stubble_other]
				if colour:
					# Under a beard the skin is dark. Stubble alone has to show its colour by itself.
					roots = [colour.brows, colour.brows_light] if style.hairs \
							else [colour.brows.lerp(colour.swatch, STUBBLE_SHOWS), colour.brows_light.lerp(colour.swatch, STUBBLE_SHOWS)]
				skin.set_shader_parameter(&"stubble_colour", roots[0])
				skin.set_shader_parameter(&"stubble_other", roots[1])
				skin.set_shader_parameter(&"stubble_shade", face.stubble_shade)
			part.set_surface_override_material(i, skin)
			if not found:
				found = part
	return found


## Puts `items` on in place of whatever items were on before, and returns the nodes that are new. An item takes its slot from
## the ordinary garment. Its files are FOLDER/PERSON/PIECE.scn, and PIECE_with_OTHER.scn for what looks different beside one
## other piece, ordinary ones included: coat_with_gauntlets, gauntlets_with_shirt. An item not made for this person shows nothing.
func dress(items: Array[Wearable]) -> Array[Node]:
	var who := _whose_body()
	var filled := ORDINARY.duplicate()
	_soft.give = 1.0
	var made: Array[Wearable] = []
	for item in items:
		if not item.piece:
			continue
		var made_for := ResourceLoader.list_directory(item.folder.path_join(who))
		if Array(made_for).any(func(file: String) -> bool: return file.begins_with(item.piece)):
			made.append(item)
			_soft.give = minf(_soft.give, item.give)
			filled[item.slot] = item.piece
		elif not _told.has(who):
			_told[who] = true
			push_warning("%s is not made for %s, who keeps the ordinary clothes on." % [item.piece, who])
	var wanted: Array[String] = []
	for item in made:
		var at := item.folder.path_join(who).path_join(item.piece)
		wanted.append(at + ".scn")
		for slot in filled:
			wanted.append("%s_with_%s.scn" % [at, filled[slot]])
	wanted = wanted.filter(func(path: String) -> bool: return ResourceLoader.exists(path))
	if wanted.is_empty() and _items.is_empty():
		return []
	for path: String in _items.keys():
		if path not in wanted:
			for node: Node in _items[path].nodes:
				get_skeleton().remove_child(node)
				node.queue_free()
			_items.erase(path)
	var added: Array[Node] = []
	for path in wanted:
		if _items.has(path):
			continue
		var scene: Node = (load(path) as PackedScene).instantiate()
		var nodes := scene.get_children()
		for node in nodes:
			node.owner = null
			scene.remove_child(node)
			get_skeleton().add_child(node)
		_items[path] = {nodes = nodes, instead_of = scene.get_meta(&"instead_of")}
		added.append_array(nodes)
		scene.free()
	_read_joints()
	_show()
	return added


## The body's own parts: those that show with these ordinary garments on, less those an item stands in for.
func _show() -> void:
	var gone := {}
	for path: String in _items:
		for part: String in _items[path].instead_of:
			gone[part] = true
	for child in get_skeleton().get_children():
		var part := child as MeshInstance3D
		if not part or part.has_meta(&"item"):
			continue
		var on := true
		if part.has_meta(&"slot"):
			on = worn & int(slots[part.get_meta(&"slot")]) != 0
		elif part.has_meta(&"shows"):
			on = int(part.get_meta(&"shows")) >> worn & 1 != 0
		part.visible = on and not gone.has(String(part.name).get_slice("Under", 0))


## Modifiers run in the order of the skeleton's children, and the unit adds its own (gaze, foot lock, flinch) later. A skirt
## needs the legs as they end up, too.
func _stay_last(new: Node) -> void:
	if new is SkeletonModifier3D or not new:
		_go_last.call_deferred()


func _go_last() -> void:
	for child in get_skeleton().get_children():
		if child is SkirtSwing:
			get_skeleton().move_child(child, -1)
	get_skeleton().move_child(self, -1)


func _read_joints() -> void:
	var skeleton := get_skeleton()
	var meshes: Array[MeshInstance3D] = []
	var skin: Skin
	for child in skeleton.get_children():
		var part := child as MeshInstance3D
		if part and part.mesh is ArrayMesh and part.skin:
			meshes.append(part)
			skin = skin if skin else part.skin
	var bind := {}
	for i in skin.get_bind_count():
		var bone_name := skin.get_bind_name(i)
		var bone := skeleton.find_bone(bone_name) if bone_name else skin.get_bind_bone(i)
		bind[bone] = skin.get_bind_pose(i)
	_soft.setup(skeleton, person.soft, bind)
	_helpers.clear()
	_fixes.clear()
	for h in person.helpers:
		var bone := skeleton.find_bone(h.bone)
		var source := skeleton.find_bone(h.source)
		var parent := skeleton.find_bone(h.parent)
		var above := skeleton.get_bone_parent(source)
		_helpers.append({bone = bone, parent = parent, source = source, above = above,
				over = skeleton.get_bone_parent(bone),
				unbind = (bind[bone] as Transform3D).affine_inverse(), parent_bind = bind[parent],
				source_bind = bind[source], above_bind = bind[above],
				half = h.half, swing = h.swing, twist = h.twist, axis = h.axis, head = h.head, push = h.push})
	for f in person.fixes:
		var source := skeleton.find_bone(f.source)
		var above := skeleton.get_bone_parent(source)
		var worn: Array = [] # for each shape, the meshes that have it, as [mesh, index]
		for shape: String in f.shapes:
			var on: Array = []
			for part in meshes:
				var at := part.find_blend_shape_by_name(shape)
				if at >= 0:
					on.append([part, at])
			worn.append(on)
		var last := PackedFloat64Array()
		last.resize(worn.size())
		last.fill(-1.0)
		_fixes.append({source = source, above = above, source_bind = bind[source], above_bind = bind[above],
				axis = f.axis, dirs = f.dirs, inverse = f.inverse, worn = worn, last = last})


func _process_modification() -> void:
	var skeleton := get_skeleton()
	for h in _helpers:
		# Turns are measured from the pose the body was made in, seen from the parent.
		var parent: Transform3D = skeleton.get_bone_global_pose(h.parent) * (h.parent_bind as Transform3D)
		var turn := _turn(skeleton, h)
		var twist := _twist(turn, h.axis)
		var r: Basis
		var push := Vector3.ZERO
		if h.half:
			var q := (turn * Basis(h.axis, -twist)).orthonormalized().get_rotation_quaternion()
			if q.w < 0.0:
				q = -q
			r = Basis(Quaternion.IDENTITY.slerp(q, 0.5))
			push = h.push * sin(minf(q.get_angle(), deg_to_rad(150.0)) / 2.0)
		elif h.swing:
			r = turn * Basis(h.axis, -twist * (1.0 - h.twist))
		else:
			r = Basis(h.axis, twist * h.twist)
		var head: Vector3 = h.head
		var moved := parent * Transform3D(r, head + r * (push - head))
		skeleton.set_bone_pose(h.bone, skeleton.get_bone_global_pose(h.over).affine_inverse() * moved * (h.unbind as Transform3D))
	_soft.pose(skeleton)
	for f in _fixes:
		var amounts := _shape_amounts(f, _turn(skeleton, f) * (f.axis as Vector3))
		var last: PackedFloat64Array = f.last
		for i in amounts.size():
			if absf(amounts[i] - last[i]) < STEP:
				continue
			last[i] = amounts[i]
			for on: Array in f.worn[i]:
				(on[0] as MeshInstance3D).set_blend_shape_value(on[1], amounts[i])
		f.last = last


## How much of each correction shape, by how near the limb points to the direction that shape was made for. All zero in
## the rest pose.
func _shape_amounts(f: Dictionary, direction: Vector3) -> PackedFloat64Array:
	var near := PackedFloat64Array()
	for d: Vector3 in f.dirs:
		near.append(exp(-pow(direction.angle_to(d) / person.width, 2.0)))
	var out := PackedFloat64Array()
	for i in range(1, near.size()):
		var sum := 0.0
		for k in near.size():
			sum += near[k] * f.inverse[k][i]
		out.append(clampf(sum, 0.0, 1.1))
	return out


func _turn(skeleton: Skeleton3D, d: Dictionary) -> Basis:
	var above := (skeleton.get_bone_global_pose(d.above) * (d.above_bind as Transform3D)).basis.orthonormalized()
	var own := (skeleton.get_bone_global_pose(d.source) * (d.source_bind as Transform3D)).basis.orthonormalized()
	return above.transposed() * own


## The part of a turn that goes round `axis`.
static func _twist(turn: Basis, axis: Vector3) -> float:
	var q := turn.orthonormalized().get_rotation_quaternion()
	return wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(axis), q.w), -PI, PI)


func _light_eyes() -> void:
	var glow: Node = load(EYE_GLOW).new()
	glow.setup(person.eye_glow, glowing_eyes())
	add_child(glow)


func _wear_fight_face() -> void:
	var fight: Node = load(FIGHT_FACE).new()
	fight.expression = person.fight_expression
	add_child(fight)


## What eye_glow.gd sets its glow on.
func glowing_eyes() -> Array[ShaderMaterial]:
	if _eyes:
		return _eyes.glowing()
	return [eye_left.material_override, eye_right.material_override]


func _colour_eyes() -> void:
	if _eyes:
		_eyes.wear_colour(_colours.eyes if _colours and not person.eye_glow else null)
	else:
		_put_in_eye(eye_left, "Left")
		_put_in_eye(eye_right, "Right")


func _put_in_eye(eye: MeshInstance3D, side: String) -> void:
	var colour: EyeColour = _colours.eyes if _colours and not person.eye_glow else null
	if not ResourceLoader.exists(ROUND_EYE):
		eye.mesh = person.plain_eyes[side]
		eye.transform = Transform3D.IDENTITY # this one is already in its place on the head
		eye.material_override = person.plain_eye_material
		if colour:
			eye.material_override = person.plain_eye_material.duplicate()
			eye.material_override.set_shader_parameter(&"iris_albedo", colour.swatch)
		return
	var m: ShaderMaterial = load(ROUND_EYE).duplicate()
	m.set_shader_parameter("lid_shade", person.lid_shade[side])
	for setting: String in person.eye_settings:
		m.set_shader_parameter(setting, person.eye_settings[setting])
	if colour:
		m.set_shader_parameter(&"iris_ramp", colour.iris)
		m.set_shader_parameter(&"iris_boost", colour.boost)
	eye.material_override = m
	eye.set_instance_shader_parameter("iris_angular_offset", EYE_TURN[side])
	eye.set_instance_shader_parameter("sclera_angular_offset", EYE_TURN[side])
	eye.set_instance_shader_parameter("whites_mirror", 1.0 if side == "Left" else -1.0)
