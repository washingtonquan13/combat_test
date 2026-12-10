extends AiTestCase
## A locked chest carried in the bag opens by the rule it has in the world
## (Lock.open_for): not without its key, and with it, for good.

const CHEST: PackedScene = preload("res://systems/lock_system/locked_chest.tscn")
const KEY: ItemDefinition = preload("res://data/items/iron_sword.tres")


func wants_world() -> bool:
	return true


func run() -> void:
	var world: Node = _spawn_parent()
	var bag: ItemContainer = PartyManager.inventory
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3(4, 0, 4))
	# An area's chest, its lock keyed there: the key is the area's change.
	var path := "user://keyed_chest_area.tscn"
	var area := Node3D.new()
	var authored: MovableProp = CHEST.instantiate()
	authored.name = "Chest"
	area.add_child(authored)
	authored.owner = area
	Lock.find_on(authored).key_item = KEY
	area.set_editable_instance(authored, true)
	var packed := PackedScene.new()
	packed.pack(area)
	ResourceSaver.save(packed, path)
	area.free()
	var live: Node3D = (load(path) as PackedScene).instantiate()
	world.add_child(live)
	var chest: MovableProp = live.get_node("Chest")
	check("SETUP: the area's chest is locked and keyed", Lock.find_on(chest).locked and Lock.find_on(chest).key_item == KEY)
	var carried: Carried = Carried.of(chest)
	Carried.lift(chest)
	for item in bag.items():
		if item.definition == KEY:
			bag.remove(item)
	check("carried, it does not open without the key", carried != null and not carried.open_lock(ada) and carried.is_locked())
	var key := ItemInstance.new(KEY)
	bag.add(key)
	check("the key in the bag opens it", carried != null and carried.open_lock(ada) and not carried.is_locked())
	var put: MovableProp = carried.put_down(world, ada.global_position + Vector3(1.5, 0, 0)) as MovableProp if carried else null
	check("and it is still unlocked when put down", put != null and not Lock.find_on(put).locked)
	bag.remove(key)
	if put:
		put.free()
	live.free()
	DirAccess.remove_absolute(path)
