extends SceneTree
## Puts tone_map.py's pictures into data/characters/skin/skin_colours.tres, keeping the choices there.
## godot --headless --path . -s res://tools/body_lab/skin/bake_tone.gd -- OUT_DIR
const TO := "res://data/characters/skin/"

func _init() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	var colours: SkinColours = load(TO + "skin_colours.tres") if ResourceLoader.exists(TO + "skin_colours.tres") else SkinColours.new()
	for part: String in ["face", "arms"]:
		var image := Image.load_from_file(from.path_join(part + ".png"))
		image.generate_mipmaps()
		var texture := ImageTexture.create_from_image(image)
		ResourceSaver.save(texture, TO + part + ".res", ResourceSaver.FLAG_COMPRESS)
		texture.take_over_path(TO + part + ".res")
		colours.set(part, texture)
	var measured: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(from.path_join("people.json")))
	colours.span = measured.span
	colours.own.clear()
	for who: String in measured.own:
		var c: Array = measured.own[who]
		colours.own[who] = Color(c[0], c[1], c[2])
	print("SAVED ", ResourceSaver.save(colours, TO + "skin_colours.tres"), " ", colours.own.size(), " span ", colours.span)
	quit()
