class_name GroundItem
extends Node3D
## One item lying in the world: what Drop (the item menu) and the place
## box (PlaceBox, ItemPlacer) leave, and what "Pick up" takes back into
## the party bag. Holds one ItemInstance, a whole stack included.
##
## Clicked the way a corpse is (a pick area on Corpse.PICK_LAYER, found by
## GroundClickTarget._corpse_under_mouse); a left click picks it up
## (click_interaction, IdleIntent), and it is lit and named under
## highlight_interactables. Not solid: nothing walks into it and the grid
## never sees it.
##
## Saved with its area, though it is spawned: WorldManager keeps every
## area's ground items as one list (records / restore) under STATE_ID.

const PICK_UP: InteractionOption = preload("res://data/interactions/pick_up.tres")
## The AreaState entity id an area's ground items are stored under.
const STATE_ID: StringName = &"ground_items"
const PICK_SIZE: Vector3 = Vector3(0.5, 0.3, 0.5)
## How far from a member's body an item can be placed, metres.
const PLACE_REACH: float = 3.0
## Items dropped at the same feet land around them, not in one heap.
const FEET_RING: float = 0.45
const SACK_COLOR: Color = Color(0.55, 0.43, 0.28)

var instance: ItemInstance
var interactions: Array[InteractionOption] = [PICK_UP]


func _init() -> void:
	add_to_group(InteractableHighlight.GROUP)


## Puts `item` on the ground of `world` at `at` (world space).
static func spawn(item: ItemInstance, world: Node, at: Vector3, yaw: float = 0.0) -> GroundItem:
	var ground := GroundItem.new()
	ground.name = "GroundItem"
	ground.instance = item
	ground.position = at
	ground.rotation.y = yaw
	ground.add_child(make_visual(item))
	ground._add_pick_area()
	world.add_child(ground, true)
	return ground


## Drops `item` by `unit`'s feet. Each one lands a step further round
## them than the last.
static func drop_at_feet(item: ItemInstance, unit: Unit) -> GroundItem:
	var world: Node = WorldManager.world_of(unit)
	var already: int = 0
	for child in world.get_children():
		if child is GroundItem and child.global_position.distance_to(unit.global_position) < FEET_RING * 2.0:
			already += 1
	var angle: float = already * 2.4
	var out: float = unit.radius + FEET_RING
	var at: Vector3 = unit.global_position + Vector3(cos(angle), 0.0, sin(angle)) * out
	at.y = floor_under(unit, at)
	return spawn(item, world, at, angle)


## The floor's height under `point`, near `unit`'s own level; the unit's
## own height when nothing is found there.
static func floor_under(unit: Unit, point: Vector3) -> float:
	var space: PhysicsDirectSpaceState3D = unit.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP, point + Vector3.DOWN * 2.0, 1)
	var hit: Dictionary = ray_past_units(space, query)
	return hit.position.y if not hit.is_empty() else unit.global_position.y


## The first hit of `query` that is not a unit: units share the ground's
## physics layer.
static func ray_past_units(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D) -> Dictionary:
	var exclude: Array[RID] = []
	for i in 8:
		query.exclude = exclude
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty() or not hit.collider is Unit:
			return hit
		exclude.append(hit.rid)
	return {}


## What `item` looks like lying down: a weapon's own model on its side,
## a sack for anything else.
static func make_visual(item: ItemInstance) -> Node3D:
	var gear: GearItem = item.gear_data
	if gear and gear.weapon_data and gear.weapon_data.model_scene:
		var model: Node3D = gear.weapon_data.model_scene.instantiate()
		model.rotation.z = PI * 0.5
		model.position.y = 0.04
		return model
	var sack := MeshInstance3D.new()
	sack.name = "Sack"
	var ball := SphereMesh.new()
	ball.radius = 0.14
	ball.height = 0.2
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = SACK_COLOR
	cloth.roughness = 1.0
	ball.material = cloth
	sack.mesh = ball
	sack.position.y = 0.1
	return sack


func get_display_name() -> String:
	if instance == null:
		return "Item"
	var label: String = instance.display_name()
	return "%s x%d" % [label, instance.count] if instance.count > 1 else label


## Same shape as InteractableProp.get_interactions.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = []
	for option in interactions:
		if option.is_available(actor, self):
			result.append(option)
	return result


## What a left click on this does (IdleIntent): pick it up.
func click_interaction(actor: Unit) -> InteractionOption:
	return PICK_UP if PICK_UP.is_available(actor, self) else null


## Every ground item directly under `world`, as plain data.
static func records(world: Node) -> Array:
	var list: Array = []
	for child in world.get_children():
		if child is GroundItem and child.instance and not child.is_queued_for_deletion():
			var p: Vector3 = child.position
			list.append({"item": child.instance.to_dict(), "at": [p.x, p.y, p.z], "yaw": child.rotation.y})
	return list


## Puts records() back into a world just built.
static func restore(world: Node, list: Array) -> void:
	for entry in list:
		var item := ItemInstance.from_dict(entry.get("item"))
		var at: Array = entry.get("at", [])
		if item == null or at.size() != 3:
			continue
		spawn(item, world, Vector3(at[0], at[1], at[2]), float(entry.get("yaw", 0.0)))


func _add_pick_area() -> void:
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
