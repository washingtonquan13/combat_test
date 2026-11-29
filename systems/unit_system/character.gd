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
## Unit._bind_character; null while the character has no body.
## StatusManager hands it to status hooks and skips them without one.
## Transitional while toggles still live on Unit: UnitAdvantages' ability
## grants are handed the body, so it is built only once one is set.
var body: Unit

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
		_advantages = UnitAdvantages.new(body, statuses(), self)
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
