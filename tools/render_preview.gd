## Shows an off-screen render live in the tool's own window. The render tools
## draw into a SubViewport and save that, so without this the window is only
## Godot's empty grey background. Call once, after the SubViewport is in the
## tree:
##
##   const RenderPreview := preload("res://tools/render_preview.gd")
##   RenderPreview.attach(sv)
##
## It only displays the finished picture: the SubViewport's size, its saved
## image and its own GPU measure are untouched.
extends RefCounted

const WINDOW := Vector2i(1280, 720)


static func attach(sv: SubViewport) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var root := sv.get_tree().root
	root.size = WINDOW
	var layer := CanvasLayer.new()
	layer.name = "RenderPreview"
	layer.layer = 128
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(back)
	var pic := TextureRect.new()
	pic.texture = sv.get_texture()
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(pic)
	root.add_child(layer)
