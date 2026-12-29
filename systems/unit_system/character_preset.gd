class_name CharacterPreset
extends Resource
## Who a human is (UnitDefinition.look): one body, or one drawn from
## several. The unit system owns it (docs/systems/unit.md).
##
## Everything is named by PATH, not by reference, so a definition with a
## preset loads without its bodies, and still loads when their files are
## not there: make_body() then returns null and the unit wears its
## model_scene.

## A CharacterModel scene (scenes/character_models/vitruvian_*_model.tscn).
## With any_of set, only what the editor previews.
@export_file("*.tscn") var body_scene: String = ""
## For a crowd: the people this one may turn out to be. Who is drawn
## depends on the unit alone (Unit.look_seed), so it is the same person
## after every load.
@export var any_of: Array[CharacterPreset] = []
## The body's own portrait. A unit drawn from any_of shows it, so that face
## and portrait agree; otherwise the definition's portrait stands.
@export_file("*.res", "*.png", "*.jpg") var portrait: String = ""
## The hair this one wears unless another is chosen. Empty keeps what is
## baked with the body.
@export var hair: HairStyle = null
## This person's body type: &"slim", &"regular" or &"athletic". Empty for a
## body that comes in no other.
@export var physique: StringName = &""
## The presets of the same person in the other body types, by path. Each is a
## body of its own, so whoever wears one saves and leaves a corpse like
## anybody else.
@export var other_physiques: Dictionary[StringName, String] = {}
## Changing this deals everybody a new body. This deal was picked because it
## stands no twins together in the quarry's camp and bandit band.
const DRAW := "323:"
@export_group("Character Creator bodies")
## A CC hairstyle's FBX, its JSON beside it under the same name. Empty is
## bald.
@export_file("*.fbx") var hair_scene: String = ""
## Multiplies CC's skin maps.
@export var skin_tint: Color = Color.WHITE
## Multiplies CC's iris.
@export var iris_tint: Color = Color.WHITE
## The hair's colour; alpha 0 keeps the hairstyle's own.
@export var hair_color: Color = Color(0, 0, 0, 0)


## Whether every file this preset needs is in the project.
func is_available() -> bool:
	if body_scene == "" or not ResourceLoader.exists(body_scene):
		return false
	for path in [body_scene, hair_scene]:
		if path == "":
			continue
		if not ResourceLoader.exists(path):
			return false
		for dependency in ResourceLoader.get_dependencies(path):
			# "uid://...::Type::res://path", "res://path::Type" or a path.
			for part in dependency.split("::"):
				if part.begins_with("res://") and not ResourceLoader.exists(part):
					return false
	return hair_scene == "" or FileAccess.file_exists(hair_json())


func hair_json() -> String:
	return hair_scene.get_basename() + ".json"


## The same person in body type `wanted`; themselves where they have no such
## body, or its files are missing.
func in_physique(wanted: StringName) -> CharacterPreset:
	if wanted == physique or not has_physique(wanted):
		return self
	return load(other_physiques[wanted]) as CharacterPreset


func has_physique(wanted: StringName) -> bool:
	if wanted == physique:
		return true
	var path: String = other_physiques.get(wanted, "")
	return path != "" and ResourceLoader.exists(path) and (load(path) as CharacterPreset).is_available()


## The preset `who` wears: this one, or one of any_of.
func chosen_for(who: String) -> CharacterPreset:
	if any_of.is_empty():
		return self
	return any_of[(DRAW + who).md5_text().left(8).hex_to_int() % any_of.size()]


## The body, dressed by this preset, or null when its files are missing.
## `who` picks among any_of. `facial_hair` goes on it, if the face can grow it, and
## `other_hair` in place of its own. `skin_tone` multiplies the colour of its skin,
## and `colours` are for its hair, brows, beard and eyes.
func make_body(who: String = "", facial_hair: BeardStyle = null, other_hair: HairStyle = null, skin_tone: Color = Color.WHITE, colours: LookColours = null) -> CharacterModel:
	if not any_of.is_empty():
		return chosen_for(who).make_body("", facial_hair, other_hair, skin_tone, colours)
	if not is_available():
		push_warning("CharacterPreset '%s': its files are missing; wearing the definition's model_scene." % resource_path)
		return null
	var model := (load(body_scene) as PackedScene).instantiate() as CharacterModel
	if model == null:
		return null
	for child in model.get_children():
		if child is CCLook:
			(child as CCLook).preset = self
	if facial_hair:
		give_beard(model, facial_hair)
	if other_hair or hair:
		give_hair(model, other_hair if other_hair else hair)
	if skin_tone != Color.WHITE:
		give_tone(model, skin_tone)
	if colours:
		give_colours(model, colours)
	return model


## Other colours on a body made by a preset; null is its own. Bodies that have no way to change them stay as they are.
static func give_colours(model: CharacterModel, colours: LookColours) -> void:
	for part in model.find_children("*", "SkeletonModifier3D", true, false):
		if part.has_method(&"wear_colours"):
			part.wear_colours(colours)


## Lighter or darker skin on a body made by a preset; white is its own. Bodies that have no way to change it stay as they are.
static func give_tone(model: CharacterModel, tone: Color) -> void:
	for part in model.find_children("*", "SkeletonModifier3D", true, false):
		if part.has_method(&"tone_skin"):
			part.tone_skin(tone)


## Beard or stubble on a body made by a preset; null shaves it. Bodies that cannot grow any stay as they are.
static func give_beard(model: CharacterModel, facial_hair: BeardStyle) -> void:
	for part in model.find_children("*", "SkeletonModifier3D", true, false):
		if part.has_method(&"grow_beard"):
			part.grow_beard(facial_hair)


## A hairstyle on a body made by a preset. Bodies it was not fitted to keep the hair they have.
static func give_hair(model: CharacterModel, style: HairStyle) -> void:
	for part in model.find_children("*", "SkeletonModifier3D", true, false):
		if part.has_method(&"wear_hair") and part.can_wear_hair(style):
			part.wear_hair(style)
