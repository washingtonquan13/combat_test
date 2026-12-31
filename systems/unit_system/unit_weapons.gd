class_name UnitWeapons
extends Node
## Shows every equipped weapon on the body - the held and carried
## counterpart of UnitAnimator, wired the same way and deciding nothing.
##
## Which set is drawn, and whether anything is, is the Unit's to say
## (Unit.active_weapon_set, Unit.weapons_sheathed, both announced by
## Unit.loadout_changed); this only renders it. The active set's
## WeaponData.model_scene goes on the body's grip for each hand
## (CharacterModel.main_hand_grip / off_hand_grip); everything else
## equipped - the other set, and the active one too while sheathed - is
## carried on the body's sheath sockets (CharacterModel.sheath_socket):
## across the back or on a hip, by WeaponData.resolved_sheath(). A body
## without grips - a demon whose claws are its body - holds and carries
## nothing, and a weapon without a model shows nothing. A conjured weapon
## (ItemDefinition.conjured) is only ever shown in the hand.

## What's in the hands changed, and with it maybe the stance.
signal stance_changed(stance: StringName)

@export var unit: Unit

## The active set's index in EquipSlot.WEAPON_SETS - mirrors
## Unit.active_weapon_set.
var drawn: int = 0
## The models on the body. Made here, not in _ready: the animator may ask
## for the stance first.
var _weapons := BodyWeapons.new(func(model: Node) -> void: unit.light_as_body(model))
## What the last refresh showed, to skip rebuilding when nothing visible
## changed (loadout_changed also fires for abilities).
var _shown: Array = []


func _ready() -> void:
	if not unit:
		unit = get_parent() as Unit
	unit.loadout_changed.connect(_on_loadout_changed)
	# Deferred: equipment restored from a save or authored on the unit
	# lands after the unit's own _ready, without a signal.
	refresh.call_deferred()


## The model in a hand slot, or null.
func held_model(slot: EquipSlot.Slot) -> Node3D:
	var model: Node3D = _weapons.held.get(slot)
	return model if is_instance_valid(model) else null


## The model carried on the body for a hand slot's weapon, or null.
func carried_model(slot: EquipSlot.Slot) -> Node3D:
	var model: Node3D = _weapons.carried.get(slot)
	return model if is_instance_valid(model) else null


## The stance motion of what's in the hands (WeaponData.stance_motion):
## a shield's if the off hand holds one, else the main hand's, else the
## off hand's (every other stance is authored for the main hand, so a
## sword with a pistol beside it stands as the sword). Only what is
## actually held counts - sheathed, or a body without grips, stands as it
## always does. The animator turns the key into this body's clip.
func stance() -> StringName:
	return _weapons.stance()


## Rebuilds what's in the hands and on the body from the Unit's state.
func refresh() -> void:
	if not is_instance_valid(unit) or unit.is_released():
		return
	drawn = unit.active_weapon_set
	var body := unit.get_node_or_null("CharacterModel") as CharacterModel
	var shown: Array = [body, unit.weapons_sheathed, drawn]
	for slot in BodyWeapons.SLOTS:
		var item: ItemInstance = unit.get_equipped_item(slot)
		var gear := item.definition as GearItem if item else null
		shown.append(gear.weapon_data if gear else null)
	if shown == _shown and _weapons.all_alive():
		return
	_shown = shown
	_weapons.put_on(body, unit.character.equipment(), drawn, unit.weapons_sheathed)
	stance_changed.emit(stance())


func _on_loadout_changed(_unit: Unit) -> void:
	refresh()
