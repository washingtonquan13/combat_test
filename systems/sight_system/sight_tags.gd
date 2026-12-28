class_name SightTags
extends RefCounted
## Two groups a level designer puts on props to say what sight does there,
## when the colliders alone would say it wrong.
##
## - SEE_THROUGH ("sight_see_through"), on a collider or any node above it:
##   the collider does not block sight. Bars, a grate, a glass wall. It
##   still blocks shots and movement.
## - BLOCKS ("sight_blocks"), on any Node3D: its drawn box blocks sight even
##   with no collider, or one below eye height. A curtain, a hedge, thick
##   smoke that is set dressing. Shots still pass.
##
## Sight only: targeting keeps its own rule (BG3 likewise keeps "can see
## through" apart from "can shoot through"). Both SightMask's floor grid
## and LineOfSight.can_see answer to these, so the floor and the units
## never disagree about a tagged prop.

const SEE_THROUGH := &"sight_see_through"
## Render layer 14: meshes the vision cones' eye cameras leave out
## (VisionCones), so a see-through prop casts no cone shadow either. No
## other camera or light culls it (they keep every layer), so the meshes
## still show; a camera that keeps only layer 1 would miss them.
const EYES_SKIP_LAYER: int = 1 << 13
const BLOCKS := &"sight_blocks"
## A blocker is at least this tall from its bottom, so a hedge tagged as
## blocking hides a man behind it, as the designer meant.
const MIN_BLOCK_HEIGHT := 2.5


## Tags prop see-through for sight everywhere: detection and the party's
## sight grid look past its colliders, and its meshes move to
## EYES_SKIP_LAYER so the cone pictures look past it too. Shots and
## movement are untouched. A mesh added to the prop later is not moved.
static func mark_see_through(prop: Node) -> void:
	prop.add_to_group(SEE_THROUGH)
	for node in prop.find_children("*", "VisualInstance3D", true, false):
		if (node as VisualInstance3D).layers != 0: # 0: never drawn (ExitOpening)
			(node as VisualInstance3D).layers = EYES_SKIP_LAYER


## Whether node, or a node it hangs under, is tagged see-through.
static func is_see_through(node: Node) -> bool:
	while node != null:
		if node.is_in_group(SEE_THROUGH):
			return true
		node = node.get_parent()
	return false


## The boxes of every BLOCKS node in world, in world space. What has
## fallen into a pit hides nothing out here.
static func blocker_boxes(tree: SceneTree, world: World3D) -> Array[AABB]:
	var boxes: Array[AABB] = []
	for node in tree.get_nodes_in_group(BLOCKS):
		var spatial := node as Node3D
		if spatial == null or not spatial.is_inside_tree() or spatial.get_world_3d() != world or Space.of(spatial) != Space.WORLD:
			continue
		var box := _drawn_box(spatial)
		if box.size == Vector3.ZERO:
			continue
		box.size.y = maxf(box.size.y, MIN_BLOCK_HEIGHT)
		boxes.append(box)
	return boxes


## Whether the segment from -> to passes through any box.
static func crosses(boxes: Array[AABB], from: Vector3, to: Vector3) -> bool:
	for box in boxes:
		if box.intersects_segment(from, to) != null:
			return true
	return false


static func _drawn_box(node: Node3D) -> AABB:
	var out := AABB()
	var found := false
	var parts: Array = [node]
	parts.append_array(node.find_children("*", "VisualInstance3D", true, false))
	for part in parts:
		var visual := part as VisualInstance3D
		if visual == null:
			continue
		var box: AABB = visual.global_transform * visual.get_aabb()
		out = box if not found else out.merge(box)
		found = true
	return out
