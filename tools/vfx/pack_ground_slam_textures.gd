extends SceneTree
## Packs make_ground_slam_textures.py's raw arrays into textures with
## mipmaps: -- RAWDIR


func _init() -> void:
	var from: String = OS.get_cmdline_user_args()[0]
	const TO := "res://assets/vfx/ground_slam/"
	DirAccess.make_dir_recursive_absolute(TO)
	for one: Array in [["plates", 1024, Image.FORMAT_RH], ["gravel", 512, Image.FORMAT_RH],
			["rock", 1024, Image.FORMAT_RGBA8], ["puff", 1024, Image.FORMAT_RGBA8]]:
		var bytes := FileAccess.get_file_as_bytes(from.path_join(one[0] + ".raw"))
		var image := Image.create_from_data(one[1], one[1], false, one[2], bytes)
		image.generate_mipmaps()
		if one[2] == Image.FORMAT_RGBA8:
			image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_GENERIC)
		var texture := ImageTexture.create_from_image(image)
		print(one[0], " ", image.get_format(), " ", error_string(ResourceSaver.save(texture, TO + one[0] + ".res", ResourceSaver.FLAG_COMPRESS)))
	quit()
