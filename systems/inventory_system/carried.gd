class_name Carried
extends RefCounted
## A crate, barrel or body carried in a bag: everything needed to put the
## same thing back in the world. It rides on an ItemInstance
## (ItemInstance.carried) of the one shared "carried" item, which takes its
## name and its size in cells from here.
##
## What it holds is `contents`, a grid of its own while it is carried
## (CarriedPanel shows it); null for a thing that holds nothing. Carried
## things weigh nothing in the bag and anyone can pick one up.
##
## A prop is rebuilt from its own scene, so only a MovableProp that is the
## root of a scene can be carried (`of` answers null for one authored
## inside an area). What its area changed on that one copy (a scale, a
## material, a node added under it) is read from the area's scene at
## pick-up and put back on the new one (tweaks_of). A body is rebuilt the
## way a saved one is (Corpse).

enum Kind { PROP, CORPSE }

const ITEM_ID: StringName = &"carried"
## A man-sized body, in cells, lying across: wider than tall. Other sizes
## scale by SizeModifier.
const CORPSE_CELLS: Vector2i = Vector2i(3, 2)
## No bigger than the bag is wide.
const MAX_CELLS: Vector2i = Vector2i(10, 12)

## It left the bag for the world.
signal put_back

var kind: Kind = Kind.PROP
var label: String = ""
var cells: Vector2i = Vector2i(2, 2)
## Its own weight, lb, empty: the crate without its load, the body
## without what is on it. weight() is the whole of it.
var weight_lb: float = 0.0
## Its box on the ground, for the ghost shown while placing it.
var extent: Vector3 = Vector3.ONE
## PROP: {"scene": path, "state": MovableProp.save_state(), "tweaks": tweaks_of()}.
## CORPSE: Corpse's own record.
var record: Dictionary = {}
var contents: ItemContainer = null


## What it weighs now, lb: itself and what it holds.
func weight() -> float:
	return weight_lb + (contents.weight() if contents else 0.0)


## `thing` as something to carry, or null when it can't be. Changes
## nothing but a container's first-open loot roll, made now so what it
## holds is settled before it leaves the area.
static func of(thing: Node) -> Carried:
	return Liftable.carried(thing)


static func of_prop(prop: MovableProp) -> Carried:
	if prop.scene_file_path == "":
		return null
	var carried := Carried.new()
	carried.kind = Kind.PROP
	carried.label = String(prop.name)
	carried.cells = prop.bag_size.clamp(Vector2i.ONE, MAX_CELLS)
	carried.weight_lb = prop.weight_lb
	carried.extent = prop.grid_aabb().size if prop.is_inside_tree() else Vector3.ONE
	var stash := StashComponent.find_on(prop)
	if stash:
		stash.roll_loot()
		carried.label = stash.display_name
	carried.record = {"scene": prop.scene_file_path, "state": prop.save_state(), "tweaks": tweaks_of(prop)}
	if stash:
		carried._take_contents(stash)
	return carried


static func of_corpse(corpse: Corpse) -> Carried:
	if not corpse.has_body() or corpse.in_flight or corpse.is_queued_for_deletion():
		return null
	var carried := Carried.new()
	carried.kind = Kind.CORPSE
	carried.label = "Body of %s" % corpse.display_name if corpse.display_name != "" else "Body"
	var scale: float = SizeModifier.scale_for(corpse.size_modifier)
	carried.cells = Vector2i(roundi(CORPSE_CELLS.x * scale), roundi(CORPSE_CELLS.y * scale)) \
			.clamp(Vector2i.ONE, MAX_CELLS)
	carried.weight_lb = corpse.body_weight_lb
	carried.extent = Vector3(SizeModifier.length_for(corpse.size_modifier), 0.3, 0.6 * scale)
	carried.record = corpse.carry_record()
	var stash := StashComponent.find_on(corpse)
	if stash:
		carried._take_contents(stash)
	return carried


## Set by the prop's own state, not by a tweak.
const UNTWEAKED: Array[StringName] = [&"transform", &"persistent_id"]

## What the scene `prop` was placed in changed on this copy of it, as a
## list a save can hold: one entry per node, parents first, as
## {"node": path from the prop, "type" or "scene": for a node added under
## it, "groups": [...], "props": {name: value}}. A resource is kept by its
## path; one with no path of its own is left out. A prop out of a bag
## answers the list it came with.
static func tweaks_of(prop: MovableProp) -> Array:
	var owner: Node = prop.owner
	if owner == null or owner == prop or owner.scene_file_path == "":
		return prop.tweaks.duplicate(true)
	var placed_in := load(owner.scene_file_path) as PackedScene
	if placed_in == null:
		return []
	var state: SceneState = placed_in.get_state()
	var at: String = String(owner.get_path_to(prop))
	var list: Array = []
	for i in state.get_node_count():
		var where: String = String(state.get_node_path(i)).trim_prefix("./")
		if where != at and not where.begins_with(at + "/"):
			continue
		var entry := {"node": "." if where == at else where.substr(at.length() + 1), "props": {}}
		if where != at:
			var made_from: PackedScene = state.get_node_instance(i)
			if made_from:
				entry["scene"] = made_from.resource_path
			elif state.get_node_type(i) != &"":
				entry["type"] = String(state.get_node_type(i))
			if not state.get_node_groups(i).is_empty():
				entry["groups"] = Array(state.get_node_groups(i))
		for p in state.get_node_property_count(i):
			var property: StringName = state.get_node_property_name(i, p)
			if where == at and UNTWEAKED.has(property):
				continue
			var value: Variant = state.get_node_property_value(i, p)
			if value is Resource:
				if (value as Resource).resource_path == "":
					continue
				value = {"_resource": (value as Resource).resource_path}
			elif value is Object:
				continue
			entry["props"][String(property)] = value
		if not entry["props"].is_empty() or entry.has("scene") or entry.has("type"):
			list.append(entry)
	return list


## Puts tweaks_of's list onto `prop`, a fresh copy of its scene.
static func _tweak(prop: MovableProp, list: Array) -> void:
	for entry in list:
		if not (entry is Dictionary):
			continue
		var path := NodePath(String(entry.get("node", ".")))
		var node: Node = prop.get_node_or_null(path)
		if node == null:
			node = _added(entry)
			var under: Node = prop.get_node_or_null(_parent_of(path))
			if node == null or under == null:
				if node:
					node.free()
				continue
			node.name = path.get_name(path.get_name_count() - 1)
			under.add_child(node)
			for group in entry.get("groups", []):
				node.add_to_group(group)
		var props: Dictionary = entry.get("props", {})
		for property in props:
			var value: Variant = props[property]
			if value is Dictionary and value.has("_resource"):
				if not ResourceLoader.exists(value["_resource"]):
					continue
				value = load(value["_resource"])
			node.set(property, value)
	prop.tweaks = list.duplicate(true)


static func _added(entry: Dictionary) -> Node:
	var scene_path: String = String(entry.get("scene", ""))
	if scene_path != "":
		var scene := load(scene_path) as PackedScene if ResourceLoader.exists(scene_path) else null
		return scene.instantiate() if scene else null
	var type: String = String(entry.get("type", ""))
	return ClassDB.instantiate(type) as Node if ClassDB.can_instantiate(type) else null


static func _parent_of(path: NodePath) -> NodePath:
	var names: PackedStringArray = []
	for i in path.get_name_count() - 1:
		names.append(path.get_name(i))
	return NodePath("/".join(names)) if not names.is_empty() else NodePath(".")


## The stash's items, moved into a grid of this thing's own.
func _take_contents(stash: StashComponent) -> void:
	var held: ItemContainer = stash._get_inventory().get_container()
	contents = ItemContainer.new(held.width, held.height)
	contents.load_state(held.save_state())


## A new item holding this, ready for a bag.
func as_item() -> ItemInstance:
	var item := ItemInstance.new(ItemDatabase.find(ITEM_ID))
	item.carried = self
	return item


## Takes `thing` (what `of` was given) out of its world. An authored prop
## is marked removed, so it is not back after a reload.
static func lift(thing: Node3D) -> void:
	var prop := thing as MovableProp
	if prop == null:
		thing.queue_free()
		return
	var area: AreaDefinition = WorldManager.area_of(prop)
	if area == null:
		area = WorldManager.current_area()
	if prop.persistent_id != &"" and area:
		AreaState.mark_removed(area.id, prop.persistent_id)
	var box: AABB = prop.grid_aabb()
	var root: Node = prop._world_root()
	# Out of the tree first, so the re-bake no longer sees it.
	prop.get_parent().remove_child(prop)
	if root != prop:
		NavigationGrid.invalidate_region(root, box)
	prop.queue_free()


## Puts it back in `world`, resting on `at`, in `space` (Space). The prop or
## the corpse.
func put_down(world: Node, at: Vector3, space := Space.WORLD) -> Node3D:
	var made: Node3D = _put_prop(world, at, space) if kind == Kind.PROP else _put_corpse(world, at, space)
	if made:
		put_back.emit()
	return made


## Puts it down a step in front of `unit`, clear of their body.
func put_down_by(unit: Unit) -> Node3D:
	return put_down_toward(unit, unit.global_position + Vector3(sin(unit.rotation.y), 0.0, cos(unit.rotation.y)))


## Puts it down a step from `unit` toward `point`, clear of their body (a
## throw's: it leaves from in front of the thrower, not from under them).
func put_down_toward(unit: Unit, point: Vector3) -> Node3D:
	var dir := Vector3(point.x - unit.global_position.x, 0.0, point.z - unit.global_position.z)
	if dir.length() < 0.01:
		dir = Vector3(sin(unit.rotation.y), 0.0, cos(unit.rotation.y))
	var out: float = unit.radius + maxf(extent.x, extent.z) * 0.5 + 0.2
	var at: Vector3 = unit.global_position + dir.normalized() * out
	var hole := Space.pit(Space.of(unit))
	if hole != null:
		at = hole.keep_in(at)
	var space: int = GroundItem.space_under(unit, at)
	at.y = GroundItem.floor_under(unit, at)
	return put_down(WorldManager.world_of(unit), at, space)


func _put_prop(world: Node, at: Vector3, space: int) -> MovableProp:
	var prop: MovableProp = _make_prop()
	if prop == null:
		return null
	# Near where it will rest before it enters the tree, so place_at
	# re-bakes the grid there and nowhere else.
	prop.position = (world as Node3D).to_local(at) if world is Node3D else at
	world.add_child(prop, true)
	Space.enter(prop, space)
	prop.place_at(at)
	return prop


## The prop as it was, not yet in a world. It is no longer the one its
## area authored: it saves with the area's placed props (MovableProp.records).
func _make_prop() -> MovableProp:
	var path: String = String(record.get("scene", ""))
	var scene: PackedScene = load(path) as PackedScene if ResourceLoader.exists(path) else null
	var made: Node = scene.instantiate() if scene else null
	var prop := made as MovableProp
	if prop == null:
		if made:
			made.free()
		return null
	var state: Dictionary = (record.get("state", {}) as Dictionary).duplicate()
	if contents:
		state["stash"] = _contents_state()
	_tweak(prop, record.get("tweaks", []))
	prop.persistent_id = &""
	prop.placed = true
	prop.weight_lb = weight_lb
	prop.bag_size = cells
	prop.load_state(state)
	var stash := StashComponent.find_on(prop)
	if stash:
		stash.display_name = label
	return prop


func _put_corpse(world: Node, at: Vector3, space: int) -> Corpse:
	var entry: Dictionary = record.duplicate()
	var lying: Transform3D = entry.get("at", Transform3D.IDENTITY)
	lying.origin = (world as Node3D).to_local(at) if world is Node3D else at
	entry["at"] = lying
	if contents:
		entry["stash"] = _contents_state()
	var corpse: Corpse = Corpse.from_record(world, entry)
	Space.enter(corpse, space)
	# Limp again, so it settles on the ground that is here.
	corpse.fall_again()
	return corpse


func _contents_state() -> Dictionary:
	var state: Dictionary = contents.save_state()
	state["rolled"] = true
	return state


## Still locked (a chest picked up without opening it): its Lock's state
## travels in the prop's saved state (MovableProp.save_state).
func is_locked() -> bool:
	var state: Variant = record.get("state")
	var lock: Variant = state.get("lock") if state is Dictionary else null
	return lock is Dictionary and bool(lock.get("locked", false))


## "Open" on a carried chest, by the rule a chest in the world has
## (Lock.open_for, on the prop's own Lock): true when it is open now. A
## lock the key opened stays open when the chest is put down.
func open_lock(actor: Unit) -> bool:
	if not is_locked():
		return true
	var prop: MovableProp = _make_prop()
	var lock: Lock = Lock.find_on(prop) if prop else null
	var opened: bool = lock != null and lock.open_for(actor)
	if opened:
		(record["state"] as Dictionary)["lock"] = lock.save_state()
	if prop:
		prop.free()
	return opened


## Whether `other` is this, or is somewhere inside it.
func holds(other: Carried) -> bool:
	if other == self:
		return true
	if contents:
		for item in contents.items():
			if item.carried and item.carried.holds(other):
				return true
	return false


## Its shape for the ground, with nothing that collides: the prop's own
## meshes, or the body lying as it will (a box its size if it can't be made).
func make_visual() -> Node3D:
	var lying: Node3D = Corpse.make_visual(record) if kind == Kind.CORPSE else null
	if lying:
		return lying
	var root := Node3D.new()
	var prop: MovableProp = _make_prop() if kind == Kind.PROP else null
	if prop:
		for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
			var twin := MeshInstance3D.new()
			twin.mesh = mesh.mesh
			for surface in mesh.get_surface_override_material_count():
				twin.set_surface_override_material(surface, mesh.get_surface_override_material(surface))
			twin.transform = _transform_within(mesh, prop)
			root.add_child(twin)
		var lift_by: float = -prop._local_bottom() * prop.basis.get_scale().y
		root.transform = Transform3D(prop.basis, Vector3(0, lift_by, 0))
		prop.free()
	if root.get_child_count() == 0:
		var box := MeshInstance3D.new()
		var shape := BoxMesh.new()
		shape.size = extent
		box.mesh = shape
		box.position.y = extent.y * 0.5
		root.add_child(box)
	return root


static func _transform_within(node: Node3D, root: Node) -> Transform3D:
	var t: Transform3D = node.transform
	var up: Node = node.get_parent()
	while up != null and up != root:
		if up is Node3D:
			t = (up as Node3D).transform * t
		up = up.get_parent()
	return t


## --- Save/load ---

func to_dict() -> Dictionary:
	var entry := {
		"kind": kind,
		"label": label,
		"cells": cells,
		"weight": weight_lb,
		"extent": extent,
		"record": record.duplicate(true),
	}
	if contents:
		entry["contents"] = contents.save_state()
		entry["contents_size"] = Vector2i(contents.width, contents.height)
	return entry


static func from_dict(entry: Variant) -> Carried:
	if not (entry is Dictionary):
		return null
	var carried := Carried.new()
	carried.kind = int(entry.get("kind", Kind.PROP)) as Kind
	carried.label = String(entry.get("label", ""))
	if entry.get("cells") is Vector2i:
		carried.cells = entry["cells"]
	carried.weight_lb = float(entry.get("weight", 0.0))
	if entry.get("extent") is Vector3:
		carried.extent = entry["extent"]
	if entry.get("record") is Dictionary:
		carried.record = (entry["record"] as Dictionary).duplicate(true)
	if carried.kind == Kind.CORPSE and carried.record.has("weight"):
		# The body alone: saves from before weight() held the whole of it.
		carried.weight_lb = float(carried.record["weight"])
	if entry.get("contents") is Dictionary:
		var size: Vector2i = entry["contents_size"] if entry.get("contents_size") is Vector2i else Vector2i(6, 6)
		carried.contents = ItemContainer.new(size.x, size.y)
		carried.contents.load_state(entry["contents"])
	elif carried.kind == Kind.CORPSE:
		# Saved before every body could be opened.
		carried.contents = ItemContainer.new(6, 6)
	return carried
