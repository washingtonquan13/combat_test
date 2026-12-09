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
## inside an area). A body is rebuilt the way a saved one is (Corpse).

enum Kind { PROP, CORPSE }

const ITEM_ID: StringName = &"carried"
## A man-sized body, in cells; other sizes scale by SizeModifier.
const CORPSE_CELLS: Vector2i = Vector2i(2, 3)
## No bigger than the bag is wide.
const MAX_CELLS: Vector2i = Vector2i(10, 12)

## It left the bag for the world.
signal put_back

var kind: Kind = Kind.PROP
var label: String = ""
var cells: Vector2i = Vector2i(2, 2)
var weight_lb: float = 0.0
## Its box on the ground, for the ghost shown while placing it.
var extent: Vector3 = Vector3.ONE
## PROP: {"scene": path, "state": MovableProp.save_state()}.
## CORPSE: Corpse's own record.
var record: Dictionary = {}
var contents: ItemContainer = null


## `thing` as something to carry, or null when it can't be. Changes
## nothing but a container's first-open loot roll, made now so what it
## holds is settled before it leaves the area.
static func of(thing: Node) -> Carried:
	if thing is MovableProp:
		return _of_prop(thing)
	if thing is Corpse:
		return _of_corpse(thing)
	return null


static func _of_prop(prop: MovableProp) -> Carried:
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
	carried.record = {"scene": prop.scene_file_path, "state": prop.save_state()}
	if stash:
		carried._take_contents(stash)
	return carried


static func _of_corpse(corpse: Corpse) -> Carried:
	if not corpse.has_body() or corpse.in_flight or corpse.is_queued_for_deletion():
		return null
	var carried := Carried.new()
	carried.kind = Kind.CORPSE
	carried.label = "Body of %s" % corpse.display_name if corpse.display_name != "" else "Body"
	var scale: float = SizeModifier.scale_for(corpse.size_modifier)
	carried.cells = Vector2i(roundi(CORPSE_CELLS.x * scale), roundi(CORPSE_CELLS.y * scale)) \
			.clamp(Vector2i.ONE, MAX_CELLS)
	carried.weight_lb = corpse.weight_lb
	carried.extent = Vector3(SizeModifier.length_for(corpse.size_modifier), 0.3, 0.6 * scale)
	carried.record = corpse.carry_record()
	var stash := StashComponent.find_on(corpse)
	if stash:
		carried._take_contents(stash)
	return carried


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


## Puts it back in `world`, resting on `at`. The prop or the corpse.
func put_down(world: Node, at: Vector3) -> Node3D:
	var made: Node3D = _put_prop(world, at) if kind == Kind.PROP else _put_corpse(world, at)
	if made:
		put_back.emit()
	return made


## Puts it down a step in front of `unit`, clear of their body.
func put_down_by(unit: Unit) -> Node3D:
	var out: float = unit.radius + maxf(extent.x, extent.z) * 0.5 + 0.2
	var at: Vector3 = unit.global_position + Vector3(sin(unit.rotation.y), 0.0, cos(unit.rotation.y)) * out
	at.y = GroundItem.floor_under(unit, at)
	return put_down(WorldManager.world_of(unit), at)


func _put_prop(world: Node, at: Vector3) -> MovableProp:
	var prop: MovableProp = _make_prop()
	if prop == null:
		return null
	# Near where it will rest before it enters the tree, so place_at
	# re-bakes the grid there and nowhere else.
	prop.position = (world as Node3D).to_local(at) if world is Node3D else at
	world.add_child(prop, true)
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
	prop.persistent_id = &""
	prop.placed = true
	prop.weight_lb = weight_lb
	prop.bag_size = cells
	prop.load_state(state)
	var stash := StashComponent.find_on(prop)
	if stash:
		stash.display_name = label
	return prop


func _put_corpse(world: Node, at: Vector3) -> Corpse:
	var entry: Dictionary = record.duplicate()
	var lying: Transform3D = entry.get("at", Transform3D.IDENTITY)
	lying.origin = (world as Node3D).to_local(at) if world is Node3D else at
	entry["at"] = lying
	if contents:
		entry["stash"] = _contents_state()
	var corpse: Corpse = Corpse.from_record(world, entry)
	# Limp again, so it settles on the ground that is here.
	corpse.fall_again()
	return corpse


func _contents_state() -> Dictionary:
	var state: Dictionary = contents.save_state()
	state["rolled"] = true
	return state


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
## meshes, or a box the size of the body.
func make_visual() -> Node3D:
	var root := Node3D.new()
	var prop: MovableProp = _make_prop() if kind == Kind.PROP else null
	if prop:
		for mesh: MeshInstance3D in prop.find_children("*", "MeshInstance3D", true, false):
			var twin := MeshInstance3D.new()
			twin.mesh = mesh.mesh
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
	if entry.get("contents") is Dictionary:
		var size: Vector2i = entry["contents_size"] if entry.get("contents_size") is Vector2i else Vector2i(6, 6)
		carried.contents = ItemContainer.new(size.x, size.y)
		carried.contents.load_state(entry["contents"])
	return carried
