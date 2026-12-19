extends SceneTree
## An arrival as the player sees it: the whole game, the journey through
## WorldManager and its fade to black. Prints every frame's brightness from the
## moment the area is in, and saves the first ones as a strip. Run:
##   godot.console.exe --audio-driver Dummy --path . --resolution 960x540 \
##       --position 1960,40 -s res://tools/sky/arrival_in_game.gd \
##       -- <out.png> [--hour 14] [--from overworld] [--to goblin_quarry] [--frames 90] \
##       [--again]
## --again records the second visit (the area is already in memory).
## Saves nothing to the game's own saves. Owner doc: docs/systems/sky.md.

const STRIP := 40
const CELL := Vector2i(240, 135)


func _initialize() -> void:
	_run.call_deferred()


func _arg(key: String, other: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else other


func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var manager := root.get_node(^"WorldManager")
	var fade := root.get_node(^"ScreenFade")
	root.add_child((load("res://MainRoot.tscn") as PackedScene).instantiate())
	for i in 5:
		await process_frame
	root.get_node(^"GameClock").seconds = float(_arg("--hour", "14")) / 24.0 * 4320.0
	root.get_node(^"UIStack").close_all()
	var from := _arg("--from", "overworld")
	if from != "none":
		manager.load_area(StringName(from))
		for i in 60:
			await process_frame
	var to := StringName(_arg("--to", "goblin_quarry"))
	await _travel(manager, to)
	if OS.get_cmdline_user_args().has("--again"):
		for i in 60:
			await process_frame
		await _travel(manager, StringName(from))
		for i in 60:
			await process_frame
		await _travel(manager, to)
	var sheet := Image.create(CELL.x * 8, CELL.y * (STRIP / 8), false, Image.FORMAT_RGB8)
	var start := Time.get_ticks_msec()
	for i in int(_arg("--frames", "90")):
		await RenderingServer.frame_post_draw
		var view: SubViewport = manager.focused_viewport()
		var world := _small(view.get_texture().get_image())
		var screen := _small(root.get_texture().get_image())
		if i < STRIP:
			sheet.blit_rect(world, Rect2i(Vector2i.ZERO, CELL), Vector2i(i % 8 * CELL.x, i / 8 * CELL.y))
		print("frame %d  %4d ms  world %.3f  screen %.3f  black %.2f" % [i,
				Time.get_ticks_msec() - start, _mean(world), _mean(screen),
				fade.get_node(^"Black").modulate.a])
	sheet.save_png(out)
	quit()


func _travel(manager: Node, to: StringName) -> void:
	manager.travel_area(to)
	while manager.current_area() == null or manager.current_area().id != to:
		await process_frame


func _small(img: Image) -> Image:
	img.convert(Image.FORMAT_RGB8)
	img.resize(CELL.x, CELL.y, Image.INTERPOLATE_BILINEAR)
	return img


func _mean(img: Image) -> float:
	var sum := 0.0
	for y in range(2, CELL.y, 5):
		for x in range(2, CELL.x, 5):
			sum += img.get_pixel(x, y).get_luminance()
	return sum / (27.0 * 48.0)
