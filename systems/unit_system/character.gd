class_name Character
extends Node
## The rules side of a unit: who someone is on paper, apart from the body
## that stands in a world. A container of the same components a Unit
## always had (UnitStats, StatusManager, UnitAdvantages, UnitSkills, UnitEquipment,
## UnitAlignment, CharacterCombatMath and the alignment totals so far; the
## others move here one at a time) and
## the wiring between them, nothing else: no rules live in this file.
##
## A Unit owns one, as a child named "Character", and forwards its own
## public methods here, so nothing outside Unit changes. The point of the
## split is that a Character also exists WITHOUT a body: a party member
## travelling the overworld, whose group spawns no Units (see
## WorldManager.spawns_party()), is still a whole character the sheet can
## read and edit.
##
## Must work outside the scene tree: Unit's definition setter writes stats
## while the scene is still instantiating, before any child of it is
## ready. So no @onready and no get_tree() here, and every component is
## built on first use.
##
## Signals carry no body. Unit relays each one with itself prepended (see
## Unit._bind_character), so listeners of the Unit signals are unchanged.

signal stat_changed(id: StringName)
signal pool_changed(id: StringName, current: int, maximum: int)
## One of the ability lists was assigned (abilities, natural_attacks,
## custom_slots). Unit coalesces it into its deferred loadout_changed.
signal loadout_changed
## Something equipped or unequipped, or an equipped item changed — see
## UnitEquipment. Unit relays it as its own equipment_changed.
signal equipment_changed
## A toggle switched or its level changed: see CharacterCombatMath.
## Unit relays it as its own toggles_changed.
signal toggles_changed

## The Unit this Character is bound to, set and cleared only by
## Unit._bind_character/_unbind_character; null while the character has
## no body.
## StatusManager hands it to status hooks and skips them without one.
var body: Unit

## What the last body knew about itself that a record carries and the
## sheet doesn't: id, move_speed, selected_color, hover_color, is_leader.
## Written by Unit.release_character and PartyManager.adopt_record, read
## back by Unit.adopt_character. Plain data, so a member travelling the
## overworld keeps them without a body to hold them. Not a persistent_id
## property on purpose: AreaState treats any node with one as an entity.
var body_state: Dictionary = {}

var _stats: UnitStats
var _statuses: StatusManager
var _advantages: UnitAdvantages
var _skills: UnitSkills
var _equipment: UnitEquipment
var _alignment: UnitAlignment
var _combat_math: CharacterCombatMath

## The two alignment axes' running totals — see Unit.alignment, which
## forwards here, and UnitAlignment for what they mean.
var alignment: int = 0
var tendency: int = 0

## Who this is to the player and to the world — see Unit.display_name,
## Unit.faction and Unit.portrait_texture, which forward here.
var display_name: String = ""
var faction: StringName = &"player"
var portrait_texture: Texture2D
## The body chosen for this one in character creation. Null for everyone
## else: they wear their definition's (worn_look).
var look: CharacterPreset = null
## The beard or stubble chosen with it; null is shaven.
var facial_hair: BeardStyle = null
## The hairstyle chosen with it; null is the body's own.
var hair: HairStyle = null
## Multiplies the colour of the skin; white is the body's own.
var skin_tone: Color = Color.WHITE
## Hair, beard and eye colours chosen with it; null is the body's own.
var colours: LookColours = null

## What this character can do — see the Unit exports of the same names,
## which forward here, for how each is written (assign, never in place).
var abilities: Array[Ability] = []:
	set(value):
		abilities = value
		loadout_changed.emit()
var natural_attacks: Array[AttackRow] = []:
	set(value):
		natural_attacks = value
		loadout_changed.emit()
var custom_slots: Array[Ability] = [null, null, null, null, null, null]:
	set(value):
		custom_slots = value
		loadout_changed.emit()
## Item types pinned to this character's hotbar, in pin order: each shows
## as a slot that uses one from the party bag (DockSlot.pinned_item).
## Keyed by definition, not instance, so a pin outlives its last copy and
## lights up again when another is picked up. Written by pin_item and
## unpin_item, never in place.
var pinned_items: Array[ItemDefinition] = []:
	set(value):
		pinned_items = value
		loadout_changed.emit()

## Anatomy and Injury Tolerance — see Unit.injury_profile().
var body_plan: BodyPlan
var injury_preset: InjuryPreset
var missing_locations: Array[HitLocation] = []
var injury_divisor: float = 1.0

## Which weapon set is in hand (0 set I, 1 set II) — see
## Unit.set_active_weapon_set, which writes it and draws the weapons.
var active_weapon_set: int = 0

## The UnitDefinition this character was built from. Unit.definition
## forwards here; its setter still does the cascade.
var definition: UnitDefinition
## Set by apply_definition, cleared once its skills are handed out. See
## _apply_definition_skills.
var _definition_skills_pending: bool = false


## The name to show: the authored one, else the body's node name, the
## same fallback Unit.get_display_name has.
func get_display_name() -> String:
	if display_name != "":
		return display_name
	return String(body.name) if body else "Unnamed"


func stats() -> UnitStats:
	if _stats == null:
		_stats = UnitStats.new(self)
		_stats.stat_changed.connect(stat_changed.emit)
		_stats.pool_changed.connect(pool_changed.emit)
	return _stats


func statuses() -> StatusManager:
	if _statuses == null:
		_statuses = StatusManager.new(self)
	return _statuses


func advantages() -> UnitAdvantages:
	if _advantages == null:
		_advantages = UnitAdvantages.new(self, statuses(), self)
	return _advantages


## The "Skills" node exists from construction (not authored in unit.tscn
## any more), so a skill can be parented under it before anything else
## is built, and a Character with no body has one too.
func _init() -> void:
	var home := Node.new()
	home.name = "Skills"
	add_child(home)


## The trained skills, as SkillInstance children of the "Skills" node.
func skills() -> UnitSkills:
	if _skills == null:
		_skills = UnitSkills.new(get_node("Skills"))
	return _skills


## What is equipped in which EquipSlot. Needs no body.
func equipment() -> UnitEquipment:
	if _equipment == null:
		_equipment = UnitEquipment.new(self)
	return _equipment


## Categorises and shifts alignment/tendency. Needs no body.
func alignment_rules() -> UnitAlignment:
	if _alignment == null:
		_alignment = UnitAlignment.new(self)
	return _alignment


## The sheet side of combat: damage, attacks, toggles, defenses. Needs no
## body.
func combat_math() -> CharacterCombatMath:
	if _combat_math == null:
		_combat_math = CharacterCombatMath.new(self)
	return _combat_math


## Appends to a fresh copy, never in place — see Unit.abilities.
func add_ability(ability: Ability) -> void:
	var next: Array[Ability] = abilities.duplicate()
	next.append(ability)
	abilities = next


## Removes the first occurrence, from a fresh copy, switching a toggle
## off first. Returns whether it was there.
func remove_ability(ability: Ability) -> bool:
	if not abilities.has(ability):
		return false
	if ability.is_toggle:
		combat_math().set_toggled(ability, false)
	var next: Array[Ability] = abilities.duplicate()
	next.erase(ability)
	abilities = next
	return true


## Whose body this character wears: the one chosen for them, else their
## definition's. Null when neither names one.
func worn_look() -> CharacterPreset:
	if look:
		return look
	return definition.look if definition else null


## Everything make_body() loads, for whoever wants it loaded on another
## thread first.
func body_files() -> PackedStringArray:
	var worn: CharacterPreset = worn_look()
	if worn == null:
		return [definition.model_scene.resource_path] if definition and definition.model_scene else []
	worn = worn.chosen_for(_body_seed())
	var files: PackedStringArray = [worn.body_scene]
	var cut: HairStyle = hair if hair else worn.hair
	if cut and not cut.is_shaved():
		files.append(cut.cut_path())
	if facial_hair:
		files.append_array([facial_hair.stubble, facial_hair.hairs])
	return Array(files).filter(func(file: String) -> bool: return file != "" and ResourceLoader.exists(file))


## Another body like the one this character wears in the world, undressed
## (UnitWearables.dress, BodyWeapons). Null for one whose body is authored
## in its unit's own scene, and for files that are missing.
func make_body() -> CharacterModel:
	var worn: CharacterPreset = worn_look()
	var made: CharacterModel = worn.make_body(_body_seed(), facial_hair, hair, skin_tone, colours) if worn else null
	if made == null and definition and definition.model_scene:
		made = definition.model_scene.instantiate() as CharacterModel
	return made


## What picks one body out of a crowd's look: the living body's own answer,
## else the id it left behind.
func _body_seed() -> String:
	return body.look_seed() if body else String(body_state.get("id", ""))


## The character half of Unit.definition's cascade: everything a
## UnitDefinition says about who someone is on paper. Unit's setter calls
## this, then writes the body half (AI, senses, movement, colours).
## Advantages come off first, for a unit changing species, and go on
## after the ability list they add to. Stats are last so pools fill to a
## maximum that counts them.
func apply_definition(value: UnitDefinition) -> void:
	definition = value
	display_name = value.display_name
	portrait_texture = value.portrait_texture
	faction = value.faction
	advantages().clear()
	abilities = value.abilities
	advantages().add_all(value.advantages)
	stats().reset(value.stats)
	natural_attacks = value.natural_attacks
	body_plan = value.body_plan
	injury_preset = value.injury_preset
	missing_locations = value.missing_locations
	injury_divisor = value.injury_divisor
	alignment = value.alignment
	tendency = value.tendency
	_definition_skills_pending = true
	if is_inside_tree():
		_apply_definition_skills()


## The definition's skills wait until this character is in the tree. A
## scene authors SkillInstance children after the definition setter has
## already run, and those authored ones win, as do a restored record's.
## Only onto a character with none: a
## species change keeps what was trained.
func _ready() -> void:
	_apply_definition_skills()


func _apply_definition_skills() -> void:
	if not _definition_skills_pending or definition == null:
		return
	_definition_skills_pending = false
	if not skills().get_skills().is_empty():
		return
	for record in definition.skills:
		if record == null or record.skill == null:
			continue
		var instance := SkillInstance.new()
		instance.skill_data = record.skill
		instance.levels_purchased = record.levels_purchased
		get_node("Skills").add_child(instance)


## The name a conversation's cast and a .dlg's [present ...] call this
## character by: the definition's id, else its file's basename, else the
## display name. Body-free, so a companion is the same token whether it
## is standing in an area or travelling on the map.
func token() -> String:
	if definition:
		if definition.id != "":
			return definition.id
		if definition.resource_path != "":
			return definition.resource_path.get_file().get_basename()
	return get_display_name()


## Pins an item type to the hotbar (see pinned_items). Only a usable one
## (ItemDefinition.use); pinning it twice does nothing.
func pin_item(item: ItemDefinition) -> void:
	if item == null or item.use == null or item in pinned_items:
		return
	var next: Array[ItemDefinition] = pinned_items.duplicate()
	next.append(item)
	pinned_items = next


func unpin_item(item: ItemDefinition) -> void:
	if not item in pinned_items:
		return
	var next: Array[ItemDefinition] = pinned_items.duplicate()
	next.erase(item)
	pinned_items = next


# --- Records ---------------------------------------------------------
# PartyMemberData stays the save format; these are its two edges on the
# rules side. The body's own fields (id, move speed, colours, leader)
# are the caller's: see PartyManager.record_of and adopt_record.

## Everything about this character a UnitDefinition can't give back.
## Equipment is copied: the record is a snapshot, not the live items.
func to_record() -> PartyMemberData:
	var data := PartyMemberData.new()
	data.definition = definition
	data.display_name = display_name
	data.portrait_texture = portrait_texture
	data.look = look
	data.facial_hair = facial_hair
	data.hair = hair
	data.skin_tone = skin_tone
	data.colours = colours
	data.faction = faction
	data.stats = stats().to_dict()
	data.advantages = advantages().to_dict()
	data.alignment = alignment
	data.tendency = tendency
	data.abilities = abilities.duplicate()
	data.custom_slots = custom_slots.duplicate()
	data.pinned_items = pinned_items.duplicate()
	data.active_weapon_set = active_weapon_set
	for skill_instance in skills().get_skills():
		var record := PartySkillRecord.new()
		record.skill = skill_instance.skill_data
		record.levels_purchased = skill_instance.levels_purchased
		data.skills.append(record)
	for slot in equipment().equipped_slots():
		var item: ItemInstance = equipment().get_item(slot)
		# A conjured weapon is never saved: the spell holding it ends on
		# load and gives back what was stowed (EndConjuredWeaponBehavior).
		if item and item.gear_data and not item.definition.conjured:
			data.equipment[slot] = item.copy()
	return data


## A whole character from a record, for one with no body: the
## definition's cascade first, then the record on top of it.
func from_record(record: PartyMemberData) -> void:
	if record.definition:
		apply_definition(record.definition)
	apply_record(record)


## The record on top of whatever the definition cascade already set, so
## anything individually progressed (HP after damage, a trained skill)
## wins over the species baseline. Equipment is copied in.
func apply_record(record: PartyMemberData) -> void:
	display_name = record.display_name
	portrait_texture = record.portrait_texture
	look = record.look
	facial_hair = record.facial_hair
	hair = record.hair
	skin_tone = record.skin_tone
	colours = record.colours
	faction = record.faction
	alignment = record.alignment
	tendency = record.tendency
	# Before the ability list: the record's list already holds what these
	# grant, and it has the last word. Empty on a record from before
	# advantages saved, which keeps the definition's.
	if not record.advantages.is_empty():
		advantages().from_dict(record.advantages)
	abilities = record.abilities.duplicate()
	custom_slots = record.custom_slots.duplicate()
	pinned_items = record.pinned_items.duplicate()
	active_weapon_set = clampi(record.active_weapon_set, 0, EquipSlot.WEAPON_SETS.size() - 1)
	# The record's skills replace the definition's, never add to them.
	var home: Node = get_node("Skills")
	for old in home.get_children():
		home.remove_child(old)
		old.queue_free()
	for skill_record in record.skills:
		var instance := SkillInstance.new()
		instance.skill_data = skill_record.skill
		instance.levels_purchased = skill_record.levels_purchased
		get_node("Skills").add_child(instance)
	var loadout := {}
	for slot in record.equipment:
		loadout[slot] = record.equipment[slot].copy()
	equipment().equip_all(loadout)
	# Last, so a pool is capped by a maximum that counts gear and
	# advantages. One dict, every stat.
	stats().from_dict(record.stats)
	# The loadout went in quietly; say so once, now the stats it is read
	# against are in too.
	if not loadout.is_empty():
		equipment_changed.emit()
