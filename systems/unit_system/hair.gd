extends Node3D
## The hair on one head: a HairStyle's cut (hair_cut.gd) moved by its fit
## (hair_fit.gd) onto a person (hair_head.gd). Hangs from the head, as beard.gd.
## Springs swing its few bones, guide hairs follow those (hair_guides.gd), and
## the hairs follow the guides in their shader.

const HARD := preload("res://tools/body_lab/hair/hair_cards.gdshader")
const SOFT := preload("res://tools/body_lab/hair/hair_cards_soft.gdshader")
const PICTURED := preload("res://tools/body_lab/hair/hair_pictured.gdshader")
const LOCKS := preload("res://tools/body_lab/hair/hair_locks.gdshader")
const TIPS := preload("res://tools/body_lab/hair/hair_locks_tips.gdshader")
const PICTURED_SOFT := preload("res://tools/body_lab/hair/hair_pictured_soft.gdshader")
const HairBody := preload("res://systems/unit_system/hair_body.gd")
const Guides := preload("res://systems/unit_system/hair_guides.gd")
const Wind := "res://systems/unit_system/hair_wind.gd"
## Blown hair may leave the box it rests in.
const REACH := 0.15
## The shadow's hairs are few, so they are this much wider.
const SHADOW_WIDTH := 12.0
const LOOSE := {pressed = 0.85, most_a_metre = 13.0, lock_swing = 0.28, lock_body = 0.01, crown_lift = 0.008}
const CORDS := {pressed = 0.0, most_a_metre = 0.0, lock_swing = 0.3, lock_open = 0.45, lock_body = 0.0, crown_lift = 0.0,
		round_it = 0.0, body_soft = 0.002, body_layers = 0.0}

var springs: HairSprings
var _guides: SubViewport
var _wind: Node
var _drawn: Array[ShaderMaterial] = []
var _cut: Resource
var _head: Resource


## Call once this node hangs from the head of `body`.
func setup(cut: Resource, fit: Resource, head: Resource, body: Skeleton3D) -> void:
	name = "Hair"
	_cut = cut
	_head = head
	for casts: bool in [false, true]:
		var part := MeshInstance3D.new()
		part.name = "Shadow" if casts else "Hairs"
		part.mesh = cut.shadow if casts else cut.hairs
		part.custom_aabb = AABB(cut.low, cut.high - cut.low).grow(REACH)
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if casts \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var groups: Array[Dictionary] = cut.shadow_groups if casts else cut.groups
		for i in groups.size():
			var material := _material(cut, fit, head, groups[i], casts)
			part.set_surface_override_material(i, material)
			_drawn.append(material)
		add_child(part)
	_move(cut, fit, head, body, _drawn)
	wear_colour(null)


## Null is the person's own.
func wear_colour(colour: HairColour) -> void:
	var from: Resource = colour if colour else _head
	for material in _drawn:
		material.set_shader_parameter(&"tint", from.tint)
		material.set_shader_parameter(&"other", from.other)
		material.set_shader_parameter(&"shine", _cut.shine * from.shine)
		material.set_shader_parameter(&"glow", _cut.glow * from.glow)


func _material(cut: Resource, fit: Resource, head: Resource, group: Dictionary, casts: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var settings := {fit = fit.goes, fit_low = fit.low, fit_high = fit.high, fit_on = 1.0,
			roughness = cut.roughness, scatter = cut.scatter, shadow_strength = cut.shadow_strength}
	if group.has("pictures"):
		material.shader = TIPS if group.get("tips", false) else PICTURED_SOFT if group.soft else LOCKS if group.get("locks", false) else PICTURED
		settings.merge({way_picture = cut.pictures[group.pictures], look_picture = cut.pictures[group.pictures + 1], fades = group.fades, spread = group.get("spread", 0.11),
				shadow_round = group.get("shadow_round", 0.0), shadow_out = group.get("shadow_out", 0.02)})
	else:
		material.shader = SOFT if group.soft else HARD
		settings.merge({cards = cut.cards, low = cut.low, high = cut.high, rows = group.rows, hairs_at = group.hairs_at,
				points_at = group.points_at})
	if group.soft:
		settings.lone = group.get("lone", cut.lone)
		material.render_priority = 2 # over the brows and lashes, which are see-through as well
	if casts:
		settings.merge({least_pixels = 0.0, width = SHADOW_WIDTH}, true)
	for setting: String in settings:
		material.set_shader_parameter(setting, settings[setting])
	return material


func _move(cut: Resource, fit: Resource, head: Resource, body: Skeleton3D, drawn: Array[ShaderMaterial]) -> void:
	var bones := Skeleton3D.new()
	bones.name = "HairBones"
	for i in cut.bone_names.size():
		bones.add_bone(cut.bone_names[i])
		var parent: int = cut.bone_parents[i]
		if parent >= 0:
			bones.set_bone_parent(i, parent)
		bones.set_bone_rest(i, Transform3D(Basis.IDENTITY, fit.joints[i] - (fit.joints[parent] if parent >= 0 else Vector3.ZERO)))
	bones.reset_bone_poses()
	add_child(bones)
	var plan := HairBody.springs(bones, cut.swing, {room = fit.room})
	HairBody.capsules(plan, {capsules = head.capsules, stands = head.stands}, body)
	springs = HairBody.take_over(plan, body)
	plan.free()
	springs.set_meta(&"momentum", cut.swing.get("momentum", 0.0))
	springs.hang(9.8 / Engine.physics_ticks_per_second)
	var ways: Dictionary = CORDS if cut.cords else LOOSE
	_guides = Guides.new()
	_guides.name = "Guides"
	add_child(_guides)
	_guides.setup(springs, {rest = fit.guides_rest, which = cut.guides_which, weight = cut.guides_weight}, drawn)
	var settings := ways.duplicate()
	settings.merge({body_shape = head.body_shape, body_goes = head.body_goes, body_low = head.body_low, body_high = head.body_high,
			body_range = head.body_range, body_on = 1.0, skull = head.skull, skull_size = head.skull_size})
	for setting: String in settings:
		_guides.material.set_shader_parameter(setting, settings[setting])
	# By path at run time: the baker loads the body's script without the game's autoloads, which the wind reads.
	_wind = load(Wind).new()
	_wind.name = "HairWind"
	_wind.springs = springs
	_wind.body = body
	_wind.pressed = ways.pressed
	_wind.most_a_metre = ways.most_a_metre
	_wind.guide(_guides.material, get_node(^"Hairs"))
	add_child(_wind)


func shave() -> void:
	get_parent().remove_child(self)
	queue_free()
