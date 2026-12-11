extends SceneTree
func _init() -> void:
	for p in ["res://world/sky/noise/cloud_shape_128.png", "res://world/sky/noise/cloud_detail_32.png"]:
		var t = load(p)
		if t == null:
			print("FAIL ", p); continue
		print(p, " class=", t.get_class(), " is_Texture3D=", t is Texture3D, " size=", t.get_width(), "x", t.get_height(), "x", t.get_depth(), " mipmaps=", t.has_mipmaps(), " format=", t.get_format())
	quit()
