class_name InteractableHighlight
extends Node3D
## BG3's Show Item Labels: while the player holds Highlight interactables
## (Left Alt by default, shared with Box select: holding it highlights,
## Alt+drag still box-selects), everything nearby the active unit could
## act on now gets a yellow screen-space outline (UnitOutline.mark) and its
## name in a small label above it. Owner: the interaction system
## (docs/systems/interaction.md).
##
## What shows: members of GROUP (InteractableProp and its subclasses,
## Corpse, LootPile; never units) in this node's world that
## - are shown and not concealed by a Hidden the party hasn't found
##   (BG3: undetected things never show under Alt),
## - are within RANGE of the active unit and inside the camera's view,
## - have nothing solid between the camera and them, and
## - offer the active unit at least one interaction now
##   (get_interactions: an emptied corpse, a looted pile, a locked-away
##   lever offer none, so they don't light).
## Rechecked every RESCAN seconds while held; labels follow every frame.
##
## Shows in exploration and in a fight (BG3 allows both), not in dialogue,
## a cutscene or any screen. A mesh someone else outlines already (a find's
## blue/orange flash, Hidden) keeps that colour; this only takes off the
## outlines it put on, and only while they still show its colour.
##
## Sits under Indicators in MainRoot.tscn, so WorldManager carries it into
## whichever world the player is looking at.
##
## A thing someone outside the party owns (Owned.forbidden) lights red
## instead, outline and label both (BG3): taking it is a crime.
##
## The labels are clickable (BG3): left-click one to interact with its
## thing as a left-click on the thing would, right-click for its menu
## (_on_label_input, ClickRouter.click_label). A hovered label turns white.

const GROUP := &"interactables"
const COLOR := Color(1.0, 0.82, 0.3)
const RANGE := 20.0
const RESCAN := 0.2
const LABEL_GAP := 6.0
const ABOVE := 0.15
const LABEL_COLOR := Color(1.0, 0.93, 0.75)
const LABEL_HOVER := Color(1.0, 1.0, 1.0)
## Someone else's (Owned.forbidden).
const OWNED_COLOR := Color(0.95, 0.22, 0.18)
const OWNED_LABEL_COLOR := Color(1.0, 0.62, 0.58)

## The interactables lit now.
var shown: Array[Node3D] = []

## instance_id -> MeshInstance3D this node outlined.
var _lit: Dictionary = {}
## Node3D -> Label.
var _labels: Dictionary = {}
var _overlay: CanvasLayer
var _since: float = INF


func _ready() -> void:
	_overlay = CanvasLayer.new()
	_overlay.name = "Labels"
	_overlay.layer = 5
	add_child(_overlay)


func _exit_tree() -> void:
	clear()


func _process(delta: float) -> void:
	var mode := GameMode.current_mode()
	var wanted: bool = Input.is_action_pressed(&"highlight_interactables") \
			and (mode == GameMode.Mode.EXPLORATION or mode == GameMode.Mode.COMBAT)
	if not wanted:
		if not shown.is_empty() or not _lit.is_empty():
			clear()
		_since = INF
		return
	_since += delta
	if _since >= RESCAN:
		_since = 0.0
		show_now()
	_place_labels()


## Lights what the active unit could act on now (see the header).
func show_now() -> void:
	var camera := get_viewport().get_camera_3d()
	var actor := ClickRouter.active_unit()
	var nodes: Array[Node3D] = []
	if camera and actor:
		nodes = candidates(camera, actor)
	_show(nodes)


## Takes every outline and label this node put up down.
func clear() -> void:
	var none: Array[Node3D] = []
	_show(none)


## What would light for `actor` seen through `camera` (see the header).
func candidates(camera: Camera3D, actor: Unit) -> Array[Node3D]:
	var result: Array[Node3D] = []
	var world := get_world_3d()
	for member in get_tree().get_nodes_in_group(GROUP):
		var node := member as Node3D
		if node == null or not node.is_visible_in_tree() or node.get_world_3d() != world:
			continue
		if Hidden.conceals(node):
			continue
		var box := _bounds(node)
		if box.size == Vector3.ZERO:
			continue
		var center := box.get_center()
		if center.distance_to(actor.global_position) > RANGE:
			continue
		if not camera.is_position_in_frustum(center):
			continue
		if not _seen(world, camera.global_position, center, node):
			continue
		if node.call(&"get_interactions", actor).is_empty():
			continue
		result.append(node)
	return result


## The name a label shows for `node`.
static func label_of(node: Node) -> String:
	if node.has_method(&"get_display_name"):
		return node.call(&"get_display_name")
	var exit := AreaExit.find_on(node)
	if exit and exit.destination_name() != "":
		return exit.destination_name()
	var stash := StashComponent.find_on(node)
	if stash and stash.display_name != "":
		return stash.display_name
	if node is Corpse and (node as Corpse).display_name != "":
		return (node as Corpse).display_name
	var words: String = String(node.name).capitalize()
	return words.rstrip("0123456789 ")


func _show(nodes: Array[Node3D]) -> void:
	var wanted: Dictionary = {}
	var colors: Dictionary = {}
	for node in nodes:
		var color := OWNED_COLOR if Owned.forbidden(node) else COLOR
		for mesh in _meshes(node):
			wanted[mesh.get_instance_id()] = mesh
			colors[mesh.get_instance_id()] = color
	for id in _lit.keys():
		if wanted.has(id):
			continue
		# Untyped on purpose: a lit mesh may have been freed since (an item
		# picked up while lit), and a freed object can't go in a typed var.
		var lit = _lit[id]
		_lit.erase(id)
		if not is_instance_valid(lit):
			continue
		var mesh: MeshInstance3D = lit
		if mesh.get_instance_shader_parameter(UnitOutline.PARAMETER) in [COLOR, OWNED_COLOR]:
			UnitOutline.unmark(mesh)
	for id in wanted:
		if _lit.has(id):
			continue
		var mesh: MeshInstance3D = wanted[id]
		if UnitOutline.is_marked(mesh):
			continue
		if UnitOutline.mark(mesh, colors[id], UnitOutline.covers_whole(mesh)):
			_lit[id] = mesh
	for node in _labels.keys():
		if not is_instance_valid(node) or not nodes.has(node):
			var label = _labels[node]
			if is_instance_valid(label):
				label.queue_free()
			_labels.erase(node)
	for node in nodes:
		if not _labels.has(node):
			_labels[node] = _new_label(label_of(node), node)
	shown = nodes


func _new_label(text: String, node: Node3D) -> Label:
	var label := new_tag()
	label.text = text
	# PASS, not STOP: a click the router turns down (something armed, a
	# screen up) goes on to the world under the label as if it weren't there.
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	var color := OWNED_LABEL_COLOR if Owned.forbidden(node) else LABEL_COLOR
	label.add_theme_color_override(&"font_color", color)
	label.gui_input.connect(_on_label_input.bind(label, node))
	label.mouse_entered.connect(label.add_theme_color_override.bind(&"font_color", LABEL_HOVER))
	label.mouse_exited.connect(label.add_theme_color_override.bind(&"font_color", color))
	_overlay.add_child(label)
	return label


## A name on a small dark plate, hidden and deaf to the mouse (ExitHover's
## beside the cursor is one too).
static func new_tag() -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override(&"font_size", 14)
	label.add_theme_color_override(&"font_color", LABEL_COLOR)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.04, 0.03, 0.75)
	box.set_content_margin_all(3.0)
	box.content_margin_left = 6.0
	box.content_margin_right = 6.0
	box.set_corner_radius_all(3)
	label.add_theme_stylebox_override(&"normal", box)
	label.visible = false
	return label


## A click on a label is a click on its thing (ClickRouter.click_label):
## left interacts, right opens its menu. Taken on press; the release that
## follows is taken too so it never reaches the world as a stray click.
func _on_label_input(event: InputEvent, label: Label, node: Node3D) -> void:
	var button := event as InputEventMouseButton
	if button == null or not is_instance_valid(node):
		return
	if button.button_index != MOUSE_BUTTON_LEFT and button.button_index != MOUSE_BUTTON_RIGHT:
		return
	if not button.pressed:
		if label.has_meta(&"took_press"):
			label.remove_meta(&"took_press")
			label.accept_event()
		return
	var router := get_tree().get_first_node_in_group(&"click_router") as ClickRouter
	if router and router.click_label(node, button.button_index == MOUSE_BUTTON_RIGHT):
		label.set_meta(&"took_press", true)
		label.accept_event()


## Puts each label over its item, nearest the bottom of the screen first,
## each pushed up past any it would overlap (as overhead lines are).
func _place_labels() -> void:
	var camera := get_viewport().get_camera_3d()
	var placed: Array[Rect2] = []
	var order: Array = []
	for node in _labels.keys():
		var held = _labels[node]
		if not is_instance_valid(node) or not is_instance_valid(held) or camera == null:
			if is_instance_valid(held):
				held.visible = false
			continue
		var label: Label = held
		var box := _bounds(node)
		var top := box.get_center() + Vector3.UP * (box.size.y * 0.5 + ABOVE)
		if camera.is_position_behind(top):
			label.visible = false
			continue
		var at := camera.unproject_position(top)
		var size := label.get_combined_minimum_size()
		order.append([Rect2(at.x - size.x * 0.5, at.y - size.y, size.x, size.y), label])
	order.sort_custom(func(a, b): return a[0].end.y > b[0].end.y)
	for entry in order:
		var rect: Rect2 = entry[0]
		var moved := true
		while moved:
			moved = false
			for other in placed:
				if rect.intersects(other):
					rect.position.y = other.position.y - rect.size.y - LABEL_GAP * 0.5
					moved = true
		placed.append(rect)
		var label: Label = entry[1]
		label.position = rect.position
		label.size = rect.size
		label.visible = true


## What stands for `node` on the screen: a way out's opening, else every
## mesh it shows.
static func _meshes(node: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	var opening := ExitOpening.find_on(node)
	if opening:
		result.append(opening)
		return result
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.is_visible_in_tree() and mesh.mesh != null:
			result.append(mesh)
	return result


static func _bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh in _meshes(node):
		var piece: AABB = mesh.global_transform * mesh.get_aabb()
		box = piece if first else box.merge(piece)
		first = false
	return box


## Nothing solid between `from` and `to` but `node`'s own bodies and units.
static func _seen(world: World3D, from: Vector3, to: Vector3, node: Node) -> bool:
	var exclude: Array[RID] = []
	for i in 8:
		var hit := Space.ray(world, from, Space.WORLD, to, Space.of(node), 1, exclude)
		if hit.is_empty():
			return true
		var collider := hit.collider as Node
		if collider == node or (collider and node.is_ancestor_of(collider)):
			return true
		if collider is Unit:
			exclude.append(hit.rid)
			continue
		return false
	return true
