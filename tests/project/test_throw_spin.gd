extends AiTestCase
## A thrown item turns in the air as its ThrowSpin says: an axe end over
## end, a javelin with its point along the arc; and it still lies where
## it was aimed.

const AXE: ItemDefinition = preload("res://data/items/throwing_axe.tres")
const JAVELIN: ItemDefinition = preload("res://data/items/javelin.tres")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	var world: Node = ada.get_parent()
	var spot := Vector3(10, 0, 0)

	var axe: GroundItem = GroundItem.spawn(ItemInstance.new(AXE), world, Vector3.ZERO)
	axe.hold_for_throw(spot)
	axe.thrown_from(Vector3(0, 1.4, 0))
	var seen: Array[Vector3] = []
	for i in 12:
		await get_tree().physics_frame
		seen.append(axe._visual.global_basis.y.normalized())
	var turned: float = 0.0
	for i in range(1, seen.size()):
		turned += seen[i - 1].angle_to(seen[i])
	check("the axe turns over in the air", turned > PI * 0.5, str(rad_to_deg(turned)))
	await _landed(axe)
	check("and lies where it was aimed", axe.global_position.distance_to(spot) < 0.1, str(axe.global_position))

	var javelin: GroundItem = GroundItem.spawn(ItemInstance.new(JAVELIN), world, Vector3.ZERO)
	javelin.hold_for_throw(Vector3(0, 0, 12))
	javelin.thrown_from(Vector3(0, 1.4, 0))
	var was: Vector3 = javelin.global_position
	var along: Array[float] = []
	for i in 10:
		await get_tree().physics_frame
		var travel: Vector3 = javelin.global_position - was
		was = javelin.global_position
		if travel.length() > 0.001:
			along.append(javelin._visual.global_basis.y.normalized().dot(travel.normalized()))
	check("the javelin flies point first", not along.is_empty() and along.min() > 0.9, str(along))
	await _landed(javelin)
	axe.queue_free()
	javelin.queue_free()


func _landed(item: GroundItem) -> void:
	for i in 300:
		if not item.in_flight:
			return
		await get_tree().physics_frame
