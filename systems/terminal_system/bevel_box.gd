@tool
class_name BevelBox
extends StyleBox
## A late-90s bevelled box for the PersonalComputer desktop's Theme: a
## fill with a two-tone edge, light on the top and left and dark on the
## bottom and right (raised), or the other way about (sunken). StyleBoxFlat
## gives one border colour only, so it can't draw the two tones.

@export var fill: Color = Color(0.76, 0.75, 0.72)
## Draw no fill: the edge only.
@export var hollow: bool = false
@export var sunken: bool = false
## A second, inner ring (the deep edge of a window frame or a text well).
@export var double: bool = false
## A one-pixel dark ring outside the bevel: the default button, the one
## Enter presses.
@export var framed: bool = false
@export var light: Color = Color(1.0, 1.0, 1.0)
@export var shade: Color = Color(0.5, 0.49, 0.47)
@export var dark: Color = Color(0.1, 0.1, 0.1)
## Where the inner ring is lit: a shade lighter than the fill.
@export var highlight: Color = Color(0.86, 0.85, 0.83)


func _init() -> void:
	content_margin_left = 3
	content_margin_top = 3
	content_margin_right = 3
	content_margin_bottom = 3


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if framed:
		_ring(to_canvas_item, rect, dark, dark)
		rect = rect.grow(-1.0)
	if not hollow:
		RenderingServer.canvas_item_add_rect(to_canvas_item, rect, fill)
	var inner := rect.grow(-1.0)
	if sunken:
		_ring(to_canvas_item, rect, shade, light)
		if double:
			_ring(to_canvas_item, inner, dark, highlight)
	elif double:
		_ring(to_canvas_item, rect, highlight, dark)
		_ring(to_canvas_item, inner, light, shade)
	else:
		_ring(to_canvas_item, rect, light, dark)
		# A soft shade just inside the dark edge.
		RenderingServer.canvas_item_add_rect(to_canvas_item, Rect2(inner.position.x, inner.end.y - 1.0, inner.size.x, 1.0), shade)
		RenderingServer.canvas_item_add_rect(to_canvas_item, Rect2(inner.end.x - 1.0, inner.position.y, 1.0, inner.size.y), shade)


## A one-pixel ring: lit on top and left, dim on bottom and right.
static func _ring(ci: RID, r: Rect2, lit: Color, dim: Color) -> void:
	RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x, r.position.y, r.size.x, 1.0), lit)
	RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x, r.position.y, 1.0, r.size.y), lit)
	RenderingServer.canvas_item_add_rect(ci, Rect2(r.position.x, r.end.y - 1.0, r.size.x, 1.0), dim)
	RenderingServer.canvas_item_add_rect(ci, Rect2(r.end.x - 1.0, r.position.y, 1.0, r.size.y), dim)
