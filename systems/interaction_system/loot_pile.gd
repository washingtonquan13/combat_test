class_name LootPile
extends Node3D
## What a broken container leaves: its StashComponent, now on the floor
## where it stood, lootable the way a corpse is (Corpse's pick area on
## Corpse.PICK_LAYER, found by GroundClickTarget._pick_under_mouse). Gone
## once emptied. Spawned, so the area keeps its piles as one list, the way
## it keeps dropped items and corpses (records / restore, STATE_ID).

const LOOT: InteractionOption = preload("res://data/interactions/loot.tres")
const PICK_SIZE: Vector3 = Vector3(0.7, 0.35, 0.7)
const STASH_SCENE: PackedScene = preload("res://systems/inventory_system/stash_component.tscn")
## The AreaState entity id an area's loot piles are stored under.
const STATE_ID: StringName = &"loot_piles"
const STATE_KEY: String = "piles"

var interactions: Array[InteractionOption] = [LOOT]

var _pick: Area3D
var _from_name: String = ""


func _init() -> void:
	add_to_group(InteractableHighlight.GROUP)


## Moves stash here and names it for what it came out of.
func take(stash: StashComponent, from_name: String) -> void:
	_from_name = from_name
	stash.display_name = "%s (broken)" % from_name
	if stash.get_parent():
		stash.reparent(self, false)
	else:
		add_child(stash)
	var area := Area3D.new()
	area.name = "Pick"
	area.collision_layer = Corpse.PICK_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = false
	area.input_ray_pickable = false
	var shape := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = PICK_SIZE
	shape.shape = cube
	shape.position = Vector3(0, PICK_SIZE.y * 0.5, 0)
	area.add_child(shape)
	add_child(area)
	_pick = area
	StashManager.stash_closed.connect(_on_stash_closed)


## Every pile in world as a list a save can hold.
static func records(world: Node) -> Array:
	var list: Array = []
	_collect(world, world, list)
	return list


static func _collect(node: Node, world: Node, list: Array) -> void:
	for child in node.get_children():
		var pile := child as LootPile
		if pile == null:
			_collect(child, world, list)
			continue
		var stash := StashComponent.find_on(pile)
		if stash == null or pile.is_queued_for_deletion():
			continue
		var at: Transform3D = Pit.out_of(pile, pile.global_transform) if pile.is_inside_tree() else pile.transform
		if pile.is_inside_tree() and world is Node3D:
			at = (world as Node3D).global_transform.affine_inverse() * at
		list.append({"at": at, "from": pile._from_name, "stash": stash.save_state()})


## Puts records() back into a world just built.
static func restore(world: Node, list: Array) -> void:
	for entry in list:
		if not (entry is Dictionary) or not (entry.get("at") is Transform3D) or not (entry.get("stash") is Dictionary):
			continue
		var pile := LootPile.new()
		pile.name = "LootPile"
		pile.transform = entry["at"]
		world.add_child(pile)
		var stash: StashComponent = STASH_SCENE.instantiate()
		stash.name = "Stash"
		stash.load_state(entry["stash"])
		pile.take(stash, String(entry.get("from", "")))


## Same shape as InteractableProp.get_interactions.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = []
	for option in interactions:
		if option.is_available(actor, self):
			result.append(option)
	return result


func _on_stash_closed() -> void:
	var stash := StashComponent.find_on(self)
	if stash and not stash.inventory.get_container().items().is_empty():
		return
	StashManager.stash_closed.disconnect(_on_stash_closed)
	queue_free()
