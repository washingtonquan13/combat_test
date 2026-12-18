class_name ItemDefinition
extends Resource
## Mechanical-agnostic definition of one kind of item — what every Item
## instance's `definition` can point at, gear or not. GearItem (see that
## file) extends this to add the mechanical fields (slot_type,
## stat_modifiers, weapon_data) that only equipment needs; a consumable
## or currency item uses this base directly.
##
## `id` is the stable identity AreaState/save data serializes an Item
## instance BY — never a resource path (renaming/reorganizing a .tres
## would silently break saved references) and never a node identity
## (this is authored data, shared across every Item instance pointing at
## it). Resolved back to a real definition via ItemDatabase.find().
##
## Item (inventory_system/item.gd) stays the UI/grid presentation —
## icon, stacking, drag-and-drop; this is the DATA a given Item
## instance's `definition` points at, same "data resource separate from
## the presentation node" split GearItem's own header already
## describes.

@export var id: StringName = &""
@export var item_name: String = "Unnamed Item"
## What one is worth in gold, before a merchant's rate (see Shop). 0: it
## can't be sold.
@export var value: int = 0
@export var icon: Texture2D
@export var width: int = 1
@export var height: int = 1
@export var maximum_stack_count: int = 99
## What one weighs, in pounds, as GURPS lists it. 0: not set, and the
## copy weighs ItemInstance.DEFAULT_WEIGHT. Ask a copy's weight through
## ItemInstance.weight(), which also answers for a carried crate or body.
## Only what is worn or wielded counts toward encumbrance (UnitEquipment);
## the shared bag weighs nothing.
@export var weight: float = 0.0
## What using one does (a potion drunk, a scroll read): an ability the
## user casts, one copy spent each time it actually goes off (ItemUse).
## Empty: the item can't be used on its own.
@export var use: Ability
## Thrown (ThrowAbility), it breaks where it lands and this goes off
## there, cast by the thrower: an authored Ability with an AreaTargeting
## (its radius is how far the break reaches; its range is ignored, the
## throw's is used). Nothing is left lying there. A potion. Empty: the
## item lands whole. Never derived from `use`: what a potion does drunk
## and what it does broken are two abilities.
@export var shatter: Ability
## What reading one shows: a book or a note (ReadableDefinition). Gives
## the item a READ in the bag's right-click menu (ContextMenu) and a Read
## where it lies on the ground (ReadInteraction). Reading opens the reader
## (ReadableView) and is free: never through `use`, it costs no action
## and spends no copy. Empty: nothing to read.
@export var readable: ReadableDefinition
## How it turns in the air when thrown (GroundItem.fly_to): an axe end
## over end, a javelin point first. Empty: a slow tumble
## (ThrowSpin.default_spin).
@export var throw_spin: ThrowSpin
## Made by a spell and held up by it (ConjureWeaponEffect: the Water
## Blade): it exists only in the hand that conjured it. It can't be
## dragged, dropped, thrown, sold, traded, put in any grid
## (ItemContainer.place) or used on, has no right-click verbs (Item), is
## never carried on the body when sheathed (UnitWeapons) and is never
## saved (Character.to_record). The spell ending takes it away. Keep its
## definition out of data/items/, which loot and ItemDatabase read.
@export var conjured: bool = false


## Crafting items (a rune, a socket tool) are dragged onto another item
## to use them: whether this one can be used on target, and using it.
## One is spent per use (see Item._drop_data). A plain item can't.
func can_apply_to(_target: ItemInstance) -> bool:
	return false


func apply_to(_target: ItemInstance) -> void:
	pass
