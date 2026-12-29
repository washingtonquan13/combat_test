extends AiTestCase
## The party you start the game with can actually be seen.
##
## Written because it was NOT true and nothing noticed. `unit.tscn` used to
## carry a body of its own; once every unit started getting its body from
## `UnitDefinition.model_scene`, the four companions hand-placed in
## test_arena.tscn — which set their stats inline and name no definition at
## all — began spawning with no mesh, no skeleton and no animation player.
##
## The whole suite stayed green. A bodiless unit walks, fights, takes
## damage and dies exactly like any other; the only thing wrong with it is
## that you cannot see it, and nothing was asking.
##
## So this asserts through the SCENE TREE — a real MeshInstance3D that is
## really visible — rather than through anything a manager reports. This
## project has shipped a 32/32 green UI suite over invisible panels before.
##
## The goblins are the control. They are authored in the same scene with
## real definitions, so they must pass even on the day the companions fail;
## if they ever fail together, the harness is broken rather than the party.

const HOME := &"test_arena"

var _host: Control
var _saved_host: Control = null
var _saved_attention: Array[Node] = []
var _snapshot: Dictionary = {}


## Not the look player_character.tres names.
const CHOSEN_LOOK := "res://data/characters/vitruvian_m2.tres"
## Not that face's own, so all that is worn below is worn on another body type.
const CHOSEN_PHYSIQUE := &"athletic"
const CHOSEN_BEARD := "res://data/characters/beards/beard_wavy.tres"
const CHOSEN_HAIR := "res://data/characters/hair/shaved.tres"
const CHOSEN_TONE := Color8(180, 160, 150)

func run() -> void:
	if not _install_synthetic_host():
		check("SETUP: synthetic world host installed", false)
		_restore()
		return

	_snapshot_globals()

	# THE STARTING party, which means the bootstrap path — and reaching it
	# requires an empty slate. test_arena only builds the party from
	# data/companions when both the roster and the live members are empty;
	# otherwise the party already exists and it leaves it alone. Earlier
	# suites leave records behind, so without this the suite quietly
	# measures somebody else's party instead of the one the game starts
	# with.
	PartyManager.clear_members()
	PartyManager.load_state({})
	PartyManager.inventory.load_state({})

	WorldManager.load_area(HOME)
	await get_tree().process_frame

	var area: AreaDefinition = WorldManager.current_area()
	if area == null or area.id != HOME:
		check("SETUP: the starting area loaded", false,
			"looking at %s" % ("nothing" if area == null else String(area.id)))
		_restore()
		return

	var party: Array[Unit] = []
	for member in PartyManager.members:
		if is_instance_valid(member):
			party.append(member)

	check("SETUP: the starting party exists",
		party.size() == 1, "%d member(s)" % party.size())

	# The control. Authored in the same scene, but through definitions.
	var enemy: Unit = _find_by_id(&"test_arena_hobgoblin")
	check("CONTROL: an authored enemy has a visible body",
		enemy != null and _visible_mesh_under(enemy) != null,
		"the hobgoblin has no body either — the harness is wrong, not the party")

	var faceless: Array[String] = []
	for member in party:
		if _visible_mesh_under(member) == null:
			faceless.append(member.get_display_name())

	check("every starting party member has a body you can see",
		faceless.is_empty(),
		"invisible: %s — they name no UnitDefinition, so nothing gave them one" % ", ".join(faceless))

	# Separately, because a body arriving with no animation library is a
	# different failure from no body at all, and reads very differently in
	# the game: one is an invisible unit, the other is a T-posed one.
	var mute: Array[String] = []
	for member in party:
		var body := member.get_node_or_null("CharacterModel") as CharacterModel
		var player: AnimationPlayer = body.resolve_animation_player() if body else null
		if player == null or player.get_animation_list().is_empty():
			mute.append(member.get_display_name())

	check("and an animation library to move it with",
		mute.is_empty(), "no clips: %s" % ", ".join(mute))

	_the_companions_kept_who_they_are(party)
	_every_face_comes_in_every_body_type()
	await _a_created_character_has_a_body()
	_restore()


## The authored wizard stands in when chargen never ran, and keeps who she
## was authored as; she starts with only the common actions and the shelter clothes.
func _the_companions_kept_who_they_are(party: Array[Unit]) -> void:
	var wizard: Unit = _member_named(party, "Tiefling Wizard")
	if wizard == null:
		check("SETUP: the wizard stands in for the missing chargen character", false)
		return

	check("the wizard is still as chaotic as she was authored",
		wizard.alignment == -100 and wizard.tendency == 100,
		"alignment %d, tendency %d" % [wizard.alignment, wizard.tendency])
	var names: Array = wizard.abilities.map(func(a: Ability) -> String: return a.resource_path.get_file())
	check("and knows only the common actions",
		names == ["basic_attack_melee.tres", "jump.tres", "shove.tres", "hide.tres"], str(names))
	var clothes: ItemInstance = wizard.get_equipped_item(EquipSlot.Slot.CHEST_ARMOR)
	check("and wears the shelter clothes and nothing else",
		clothes != null and clothes.definition.resource_path.ends_with("navy_bomber.tres")
		and wizard.get_equipped_item(EquipSlot.Slot.SET_1_MAIN_HAND) == null)
	check("and the bag starts empty", PartyManager.inventory.items().is_empty(),
		str(PartyManager.inventory.items().size()))


func _every_face_comes_in_every_body_type() -> void:
	var screen: Node = load("res://systems/character_creation_system/character_creation.tscn").instantiate()
	var faults: Array[String] = []
	for look: CharacterPreset in screen.male_looks + screen.female_looks:
		for physique: StringName in [&"slim", &"regular", &"athletic"]:
			var worn := look.in_physique(physique)
			if worn.physique != physique or worn.portrait != look.portrait or worn.hair != look.hair or worn.in_physique(look.physique) != look:
				faults.append("%s %s" % [look.resource_path.get_file(), physique])
	screen.free()
	check("every face comes in every body type, and back", faults.is_empty(), ", ".join(faults))


## The character chargen makes, which is nobody's authored content.
##
## It reported as invisible: character_creation built a PartyMemberData and
## never gave it a definition, so PartyManager.spawn_member had no body to
## adopt. Every other unit in the game gets its body from a definition, and
## a player character is not an exception to that — it is the case where
## the definition is CHOSEN rather than authored. The look picked in chargen
## goes over the definition's, and a save keeps it.
func _a_created_character_has_a_body() -> void:
	WorldManager.discard_worlds()
	PartyManager.clear_members()
	PartyManager.load_state({})
	PartyManager.inventory.load_state({})

	var record := PartyMemberData.new()
	record.is_leader = true
	record.display_name = "Created Character"
	record.faction = Unit.PLAYER_FACTION
	record.definition = load("res://data/units/companions/player_character.tres")
	record.look = (load(CHOSEN_LOOK) as CharacterPreset).in_physique(CHOSEN_PHYSIQUE)
	check("SETUP: the face comes in the body type chosen", record.look.physique == CHOSEN_PHYSIQUE, record.look.resource_path)
	record.facial_hair = load(CHOSEN_BEARD)
	record.hair = load(CHOSEN_HAIR)
	record.skin_tone = CHOSEN_TONE
	record.colours = LookColours.new()
	record.colours.hair = load("res://data/characters/colours/hair/blond.tres")
	record.colours.brows = load("res://data/characters/colours/hair/black.tres")
	record.colours.eyes = load("res://data/characters/colours/eyes/green.tres")
	record.portrait_texture = PartyMemberData.picture_of(Image.create(8, 10, false, Image.FORMAT_RGB8))
	PartyManager.pending_leader = record

	WorldManager.load_area(HOME)
	await get_tree().process_frame

	var made: Unit = _member_named(_live_party(), "Created Character")
	check("the character chargen made is really in the party",
		made != null, "the leader chargen produced never arrived")
	if made == null:
		return

	check("and has a body you can see",
		_visible_mesh_under(made) != null,
		"invisible — a created character gets no body from anywhere else")
	check("and it is the body that was chosen, not the definition's",
		made.get_node("CharacterModel").scene_file_path == record.look.body_scene,
		made.get_node("CharacterModel").scene_file_path)
	var written: PartyMemberData = PartyManager._load_one(PartyManager._save_one(made.character.to_record()))
	check("and a save keeps the choice", written.look == record.look and written.facial_hair == record.facial_hair,
		"%s, %s" % [written.look, written.facial_hair])
	check("hair and skin tone too", written.hair == record.hair and written.skin_tone.is_equal_approx(record.skin_tone),
		"%s, %s" % [written.hair, written.skin_tone])
	check("and the colours", written.colours and written.colours.hair == record.colours.hair and written.colours.beard == null
			and written.colours.brows == record.colours.brows
			and written.colours.eyes == record.colours.eyes, str(LookColours.to_save(written.colours)))
	check("and the picture taken of them, though it is no file",
		written.portrait_texture != null and written.portrait_texture.get_size() == Vector2(8, 10), str(written.portrait_texture))
	check("and the brows have their own colour",
		(made.find_child("Brows", true, false) as MeshInstance3D).get_active_material(0).get_shader_parameter(&"colour") == record.colours.brows.brows)
	var recoloured := {}
	for part: MeshInstance3D in made.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count() if part.mesh else 0:
			var skin := part.get_active_material(i) as ShaderMaterial
			if skin and skin.shader and skin.shader.resource_path == "res://tools/body_lab/godot/skin.gdshader":
				recoloured[skin.get_shader_parameter(&"tone_shift")] = true
	check("and face and body took the same new skin colour",
		recoloured.size() == 1 and recoloured.keys()[0] is Vector3 and recoloured.keys()[0] != Vector3.ZERO, str(recoloured.keys()))
	check("and the beard is on the face", made.find_child("Beard", true, false) != null)
	check("and an animation library, like everyone else",
		made.get_node_or_null("CharacterModel") != null
			and not (made.get_node("CharacterModel") as CharacterModel)
				.resolve_animation_player().get_animation_list().is_empty(),
		"no clips")


func _live_party() -> Array[Unit]:
	var live: Array[Unit] = []
	for member in PartyManager.members:
		if is_instance_valid(member):
			live.append(member)
	return live


func _member_named(party: Array[Unit], display: String) -> Unit:
	for member in party:
		if member.get_display_name() == display:
			return member
	return null


func _find_by_id(id: StringName) -> Unit:
	for node in get_tree().get_nodes_in_group("units"):
		if node is Unit and (node as Unit).persistent_id == id:
			return node
	return null


## A MeshInstance3D that is actually rendering, found anywhere under the
## unit. Deliberately not "does it have a CharacterModel" — a model node
## that failed to bring a mesh would pass that and still be invisible.
func _visible_mesh_under(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null \
			and (node as MeshInstance3D).is_visible_in_tree():
		return node
	for child in node.get_children():
		var found: MeshInstance3D = _visible_mesh_under(child)
		if found:
			return found
	return null


func _install_synthetic_host() -> bool:
	_saved_host = WorldManager._world_host
	_saved_attention = WorldManager._attention_nodes.duplicate()
	_host = Control.new()
	_root.add_child(_host)
	WorldManager.register_world_host(_host)
	var none: Array[Node] = []
	WorldManager.register_attention_nodes(none)
	return WorldManager.can_travel()


func _snapshot_globals() -> void:
	_snapshot = {
		"flags": FlagManager.save_state(),
		"party": PartyManager.save_state(),
		"bag": PartyManager.inventory.save_state(),
	}


func _restore() -> void:
	WorldManager.discard_worlds()
	if not _snapshot.is_empty():
		FlagManager.load_state(_snapshot["flags"])
		PartyManager.load_state(_snapshot["party"])
		PartyManager.inventory.load_state(_snapshot["bag"])
	while PartyManager.groups.size() > 1:
		PartyManager.groups[0].absorb(PartyManager.groups[1])
		PartyManager.groups.remove_at(1)
	if not PartyManager.groups.is_empty():
		PartyManager.active_group = PartyManager.groups[0]
	WorldManager._world_host = _saved_host
	WorldManager._attention_nodes = _saved_attention
	if is_instance_valid(_host):
		_host.queue_free()
