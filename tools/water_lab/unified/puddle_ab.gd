extends Node
## LAB ONLY: the real Water surface against the old VFX puddle, in the
## old Hydrosphere lab's world and from its two cameras (game on top,
## close below), so f####.png lines up with reports/hydrosphere/v_dismiss.
## A Hydrosphere at Lab.G with its real puddle (as HydrosphereConstruct
## lays it), dismissed at DISMISS_T; its splash lays the wider one
## (PUDDLE_R * SPLASH_GROW, front 0.6). Frames every STEP seconds from
## FIRST to LENGTH. Use render.sh <out> --puddle [--electrified] [--no-globe].
## --freeze: no globe; the Water puddle (PUDDLE_R * SPLASH_GROW) laid, then
## frost_wave.tres's cold through SurfaceManager.touch at FREEZE_T turns it
## to Ice; frames f<ms>.png at FREEZE_SHOTS (seconds after FREEZE_T).

const Lab := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd")
const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
const WATER := preload("res://data/surfaces/water.tres")
const ELECTRIFIED := preload("res://data/surfaces/electrified_water.tres")
const FPS := 30
const DISMISS_T := 3.0
const FIRST := 1.0
const STEP := 0.25
const LENGTH := 9.0
const FROST := preload("res://data/abilities/hydrosphere/frost_wave.tres")
const FREEZE_T := 2.0
const FREEZE_SHOTS := [-0.1, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 1.1, 1.5, 2.5]


func _ready() -> void:
	var pos := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = pos[0] if pos.size() > 0 else "user://puddle_ab"
	DirAccess.make_dir_recursive_absolute(out)
	var size := Vector2i(1280, 720)
	var vp := _viewport(size)
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	WorldManager.register_scene_root(stage)
	Lab.build_world(stage)
	Lab.make_game_camera(stage).current = true
	var vp2 := _viewport(size)
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	Lab.make_close_camera(vp2).current = true
	for i in 6:
		await get_tree().process_frame
	# Spills read the nav grid: rebake it over the lab floor just built.
	# The lab's ground is a bare mesh; give it a collider so the nav grid
	# (where spills lie) has a floor.
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	floor_shape.shape = box
	floor_shape.position = Vector3(0, -0.5, 0)
	floor_body.add_child(floor_shape)
	stage.add_child(floor_body)
	NavigationGrid.register_world(stage)
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()
	if OS.get_cmdline_user_args().has("--freeze"):
		await _freeze(out, size, vp, vp2, stage)
		return
	if OS.get_cmdline_user_args().has("--direct"):
		await _direct(out, size, vp, vp2, stage)
		return
	var look: Surface = ELECTRIFIED if OS.get_cmdline_user_args().has("--electrified") else WATER
	var h: Node3D = Hydro.summon(stage, Lab.G)
	SurfaceManager.spawn(look, Lab.G, Hydro.PUDDLE_R, null, 0.8, 0.1)
	h.splashed.connect(func() -> void:
		SurfaceManager.spawn(look, Lab.G, Hydro.PUDDLE_R * Hydro.SPLASH_GROW, null, 0.6)
		print("PUDDLE AB: splash"))
	var dismissed := false
	var n := int(round(LENGTH * FPS))
	for f in n:
		await RenderingServer.frame_post_draw
		var t := float(f) / FPS
		if not dismissed and t >= DISMISS_T:
			dismissed = true
			if OS.get_cmdline_user_args().has("--no-globe"):   # surfaces alone
				h.queue_free()
				SurfaceManager.spawn(look, Lab.G, Hydro.PUDDLE_R * Hydro.SPLASH_GROW, null, 0.6)
			else:
				h.dismiss()
		if t + 0.5 / FPS < FIRST or fmod(t - FIRST + 0.5 / FPS, STEP) > 1.0 / FPS:
			continue
		var a := vp.get_texture().get_image()
		var b := vp2.get_texture().get_image()
		var img := Image.create(size.x, size.y * 2, false, a.get_format())
		img.blit_rect(a, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
		img.blit_rect(b, Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
		img.save_png("%s/p%04d.png" % [out, int(round(t * 1000))])
	print("PUDDLE AB: done")
	get_tree().quit()


func _freeze(out: String, size: Vector2i, vp: SubViewport, vp2: SubViewport, stage: Node3D) -> void:
	# The bare floor first (ground.png), for outline masks by difference.
	await RenderingServer.frame_post_draw
	var ga := vp.get_texture().get_image()
	var gimg := Image.create(size.x, size.y * 2, false, ga.get_format())
	gimg.blit_rect(ga, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	gimg.blit_rect(vp2.get_texture().get_image(), Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
	gimg.save_png("%s/ground.png" % out)
	SurfaceManager.spawn(WATER, Lab.G, Hydro.PUDDLE_R * Hydro.SPLASH_GROW, null, 0.6)
	var frozen := false
	var last: float = FREEZE_T + float(FREEZE_SHOTS.back())
	for f in int(ceil(last * FPS)) + 1:
		await RenderingServer.frame_post_draw
		var t := float(f) / FPS
		if not frozen and t + 0.5 / FPS >= FREEZE_T:
			frozen = true
			SurfaceManager.touch(Surface.Element.COLD, FROST, null, Lab.G, stage)
			print("PUDDLE AB: frost at %.3f, now %s" % [t, SurfaceManager.surface_at(Lab.G, null)])
		for s: float in FREEZE_SHOTS:
			if absf(t - FREEZE_T - s) < 0.5 / FPS:
				var a := vp.get_texture().get_image()
				var b := vp2.get_texture().get_image()
				var img := Image.create(size.x, size.y * 2, false, a.get_format())
				img.blit_rect(a, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
				img.blit_rect(b, Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
				img.save_png("%s/f%05d.png" % [out, int(round((s + 1.0) * 1000))])
	_cells(stage, "ice")
	print("PUDDLE AB: done")
	get_tree().quit()


## --direct [--big]: the Water and Ice films alone, no SurfaceManager (a
## disc of cells round Lab.G laid straight on water.tscn / ice.tscn),
## so the films can be judged while the spill code changes. The water
## spreads, then at FREEZE_T recedes as the Ice spreads over the same
## cells. --big: a 5 m disc (the Hydrosphere pulse's radius). Frames as
## --freeze, plus ground.png (the bare floor).
func _direct(out: String, size: Vector2i, vp: SubViewport, vp2: SubViewport, stage: Node3D) -> void:
	var r: float = 5.0 if OS.get_cmdline_user_args().has("--big") else Hydro.PUDDLE_R * Hydro.SPLASH_GROW
	await RenderingServer.frame_post_draw
	_save_pair(vp, vp2, size, "%s/ground.png" % out)
	var water_cells: Array[SurfaceCell] = []
	var ice_cells: Array[SurfaceCell] = []
	var n := int(ceil(r / SurfaceGrid.CELL)) + 1
	var at := Vector2i(floori(Lab.G.x / SurfaceGrid.CELL), floori(Lab.G.z / SurfaceGrid.CELL))
	for y in range(-n, n + 1):
		for x in range(-n, n + 1):
			var key := at + Vector2i(x, y)
			var c := SurfaceGrid.centre_of(key, 0.0)
			if Vector2(c.x - Lab.G.x, c.z - Lab.G.z).length() <= r:
				water_cells.append(SurfaceCell.new(WATER, key, 0.0, -1))
				ice_cells.append(SurfaceCell.new(WATER, key, 0.0, -1))
	var water: DecalSurface = load("res://systems/surface_system/water.tscn").instantiate()
	stage.add_child(water)
	water.show_cells(water_cells, water_cells, Lab.G, r, 0.6)
	var ice: DecalSurface = null
	var last: float = FREEZE_T + float(FREEZE_SHOTS.back())
	for f in int(ceil(last * FPS)) + 1:
		await RenderingServer.frame_post_draw
		var t := float(f) / FPS
		if ice == null and t + 0.5 / FPS >= FREEZE_T:
			ice = load("res://systems/surface_system/ice.tscn").instantiate()
			stage.add_child(ice)
			ice.show_cells(ice_cells, ice_cells, Lab.G, r, 0.6)
			water.recede_cells(water_cells)
			print("PUDDLE AB: direct freeze at %.3f, %d cells, r %.2f" % [t, ice_cells.size(), r])
		for s: float in FREEZE_SHOTS:
			if absf(t - FREEZE_T - s) < 0.5 / FPS:
				_save_pair(vp, vp2, size, "%s/f%05d.png" % [out, int(round((s + 1.0) * 1000))])
	# Settled: one more full redraw of the ice, to tell a stale picture
	# from the film's own shape (redrawn.png).
	ice._dirty = true
	for i in 8:
		await RenderingServer.frame_post_draw
	_save_pair(vp, vp2, size, "%s/redrawn.png" % out)
	print("PUDDLE AB: done")
	get_tree().quit()


func _save_pair(vp: SubViewport, vp2: SubViewport, size: Vector2i, path: String) -> void:
	var a := vp.get_texture().get_image()
	var img := Image.create(size.x, size.y * 2, false, a.get_format())
	img.blit_rect(a, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	img.blit_rect(vp2.get_texture().get_image(), Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y))
	img.save_png(path)


## The patches' cells, for the outline check: count, cell bounds, and the
## patch radius the films are fed.
func _cells(stage: Node3D, tag: String) -> void:
	for c in stage.get_children():
		if c is DecalSurface:
			var lo := Vector2i(1 << 30, 1 << 30)
			var hi := -lo
			for k: Vector2i in c._live:
				lo = lo.min(k)
				hi = hi.max(k)
			print("PUDDLE AB: %s %s %d cells, %s..%s" % [tag, c.name, c._live.size(), lo, hi])


func _viewport(size: Vector2i) -> SubViewport:
	var vp := SubViewport.new()
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
