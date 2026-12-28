class_name ExitHover
extends Node3D
## BG3's area transitions: with the mouse on a way out of the area, its
## opening is outlined in white, the place it leads to is named beside the
## cursor, and again at the top of the screen. Owner: the interaction
## system (docs/systems/interaction.md).
##
## Only exploring, and only for what offers a trip (ExitOpening.leads_away).
## What the mouse is on is the router's answer (ClickRouter.hovered_thing),
## so what lights is what a click would take. Sits under Indicators in
## MainRoot.tscn, so WorldManager carries it into the world on screen.

const COLOR := Color(1.0, 1.0, 1.0)
const CURSOR_OFFSET := Vector2(24, -10)
const TITLE_TOP := 40.0

## The way out lit now, or null.
var shown: Node3D = null

var _lit: Array[MeshInstance3D] = []
var _tag: Label
var _title: Label


func _ready() -> void:
	var overlay := CanvasLayer.new()
	overlay.name = "ExitNames"
	overlay.layer = 5
	add_child(overlay)
	_tag = InteractableHighlight.new_tag()
	overlay.add_child(_tag)
	_title = Label.new()
	_title.visible = false
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override(&"font_size", 24)
	_title.add_theme_color_override(&"font_color", InteractableHighlight.LABEL_COLOR)
	var line := StyleBoxFlat.new()
	line.draw_center = false
	line.border_width_bottom = 1
	line.border_color = Color(InteractableHighlight.LABEL_COLOR, 0.6)
	line.content_margin_left = 40.0
	line.content_margin_right = 40.0
	line.content_margin_bottom = 4.0
	_title.add_theme_stylebox_override(&"normal", line)
	_title.add_theme_constant_override(&"outline_size", 6)
	_title.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	overlay.add_child(_title)


func _exit_tree() -> void:
	show_exit(null)


func _process(_delta: float) -> void:
	var target: Node3D = null
	var router := get_tree().get_first_node_in_group(&"click_router") as ClickRouter
	if router and GameMode.current_mode() == GameMode.Mode.EXPLORATION:
		var thing := router.hovered_thing() as Node3D
		if thing and ExitOpening.leads_away(thing, ClickRouter.active_unit()):
			target = thing
	# Untyped: the one lit may have been freed with its world.
	var last = shown
	if not is_instance_valid(last) or last != target:
		show_exit(target)
	if target:
		_tag.position = get_viewport().get_mouse_position() + CURSOR_OFFSET


## Lights `target` and names it; null takes it all down.
func show_exit(target: Node3D) -> void:
	for i in _lit.size():
		var mesh = _lit[i]
		if is_instance_valid(mesh) and mesh.get_instance_shader_parameter(UnitOutline.PARAMETER) == COLOR:
			UnitOutline.unmark(mesh)
	_lit.clear()
	shown = target
	_tag.visible = target != null
	_title.visible = target != null
	if target == null:
		return
	for mesh in InteractableHighlight._meshes(target):
		# Lit already by Alt: it keeps that colour.
		if not UnitOutline.is_marked(mesh) and UnitOutline.mark(mesh, COLOR, true):
			_lit.append(mesh)
	_tag.text = InteractableHighlight.label_of(target)
	_title.text = _tag.text
	_tag.reset_size()
	_title.reset_size()
	_title.position = Vector2((get_viewport().get_visible_rect().size.x - _title.size.x) * 0.5, TITLE_TOP)
