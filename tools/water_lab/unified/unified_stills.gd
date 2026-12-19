extends Node
## LAB ONLY: the water spells' VFX over the REAL Water surface they leave,
## laid the way the game lays it (SurfaceManager.spawn with the abilities'
## front timing), from the gameplay 3/4 camera. One world, two cameras:
##   orb   Water Orb cast at Lab.TARGET; at its hit the ability's Water
##         (water_orb.tres: radius 3, front_seconds 0.45).
##   hydro Hydrosphere at H: its puddle (PUDDLE_R), a water pulse at
##         PULSE_T with water_pulse.tres's Water (radius 5, front 0.85,
##         delay 0.3), then frost at FROST_T (frost_wave.tres through
##         SurfaceManager.touch, as AbilityRunner.run_at does) freezing it.
## Stills <ms>_orb.png and <ms>_hydro.png at TIMES. Use render.sh
## (--no-frost-vfx: the frost through SurfaceManager only, no wave).
## The floor, the pillar and a low wall in the pulse's reach are solid, so
## the nav grid (where the water lies) stops at them; the ground VFX follow
## that outline (GroundOutline). --no-clip: the VFX at their radius, as
## before the outline clip. --top: both cameras look straight down.

const BoltLab := preload("res://tools/water_lab/water_bolt/water_bolt_lab.gd")
const OrbLab := preload("res://tools/water_lab/water_orb/water_orb_lab.gd")
const WaterOrb := preload("res://scenes/vfx/water_orb/water_orb.gd")
const Hydro := preload("res://scenes/vfx/hydrosphere/hydrosphere.gd")
const WATER := preload("res://data/surfaces/water.tres")
const ORB_ABILITY := preload("res://data/abilities/water_orb.tres")
const PULSE := preload("res://data/abilities/hydrosphere/water_pulse.tres")
const FROST := preload("res://data/abilities/hydrosphere/frost_wave.tres")
const FPS := 30
const H := Vector3(-7.0, 0.0, 0.0)
const PULSE_T := 2.2
const FROST_T := 5.5
const TIMES := [1.4, 1.5, 1.6, 1.733, 1.9, 2.1, 2.2, 2.367, 2.5, 2.633, 2.8,
		3.0, 3.3, 4.0, 5.0, 5.6, 5.8, 6.3, 7.5]


func _ready() -> void:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://water_unified"
	DirAccess.make_dir_recursive_absolute(out)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	var stage := Node3D.new()
	vp.add_child(stage)
	# Surfaces land in this stage (no world is loaded: spawn_parent()).
	WorldManager.register_scene_root(stage)
	BoltLab.build_world(stage)
	var ocam := BoltLab.make_camera(stage)
	ocam.current = true
	# --top: both views straight down, so a clip at an obstacle reads.
	var top := OS.get_cmdline_user_args().has("--top")
	if top:
		ocam.look_at_from_position(OrbLab.TARGET + Vector3(0, 12, 0.01), OrbLab.TARGET)
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	var hcam := Camera3D.new()
	hcam.fov = 40.0
	vp2.add_child(hcam)
	hcam.look_at_from_position(H + Vector3(-0.5, 9.0, 9.0), H + Vector3(0, 0.8, 0))
	if top:
		hcam.look_at_from_position(H + Vector3(0, 14, 0.01), H)
	hcam.current = true
	_solid(stage, Vector3(0, -0.5, 0), Vector3(40, 1, 40), false)
	_solid(stage, BoltLab.PILLAR_POS, BoltLab.PILLAR_SIZE, false)
	_solid(stage, H + Vector3(2.5, 0.6, 0.0), Vector3(0.4, 1.2, 12.0), true)
	NavigationGrid.register_world(stage)
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()
	for i in 6:
		await get_tree().process_frame
	var no_clip := OS.get_cmdline_user_args().has("--no-clip")
	var orb_r: float = (ORB_ABILITY.targeting as AreaTargeting).radius
	var pulse_r: float = (PULSE.targeting as AreaTargeting).radius
	var orb_fx := _effect(ORB_ABILITY)
	var pulse_fx := _effect(PULSE)
	WaterOrb.cast(stage, OrbLab.TARGET, OrbLab.WALL_POINT, OrbLab.WALL_NORMAL, orb_r)
	var hydro: Node3D = Hydro.summon(stage, H)
	SurfaceManager.spawn(WATER, H, Hydro.PUDDLE_R, null, 0.8, 0.1)
	print("WATER UNIFIED: under the globe: %s" % SurfaceManager.surface_at(H, null))
	var frost_vfx := not OS.get_cmdline_user_args().has("--no-frost-vfx")
	var events := [
		[WaterOrb.hit_time(), func() -> void:
			SurfaceManager.spawn(orb_fx.surface, OrbLab.TARGET, orb_r, null, orb_fx.front_seconds, orb_fx.front_delay)],
		[PULSE_T, func() -> void:
			hydro.hit_water(Vector3(1, 0, 0), pulse_r)
			SurfaceManager.spawn(pulse_fx.surface, H, pulse_r, null, pulse_fx.front_seconds, pulse_fx.front_delay)],
		[FROST_T, func() -> void:
			if frost_vfx:
				hydro.hit_frost(Vector3(1, 0, 0), (FROST.targeting as AreaTargeting).radius)
			SurfaceManager.touch(Surface.Element.COLD, FROST, null, H, stage)],
	]
	var n := int(ceil(float(TIMES.back()) * FPS)) + 1
	for f in n:
		await RenderingServer.frame_post_draw
		if no_clip:
			_unclip(stage)
		var t := float(f) / FPS
		for e: Array in events:
			if e[0] >= 0.0 and t + 0.5 / FPS >= e[0]:
				e[0] = -1.0
				(e[1] as Callable).call()
				print("WATER UNIFIED: event at %.3f" % t)
		for s: float in TIMES:
			if absf(t - s) < 0.5 / FPS:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_orb.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_hydro.png" % [out, tag])
	for c in stage.get_children():
		if c is DecalSurface:
			print("WATER UNIFIED: left %s at %s, %d cells" % [c.name, c.global_position, c._live.size()])
	print("WATER UNIFIED: done")
	get_tree().quit()


func _effect(ability: Ability) -> SpawnSurfaceEffect:
	for e in ability.effects:
		if e is SpawnSurfaceEffect:
			return e
	push_error("no SpawnSurfaceEffect on %s" % ability.resource_path)
	return null


## A static box; shown draws it (the pillar has its own mesh).
func _solid(stage: Node3D, at: Vector3, size: Vector3, shown: bool) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = at
	stage.add_child(body)
	if shown:
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mesh.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.5, 0.46, 0.4)
		mesh.material_override = m
		body.add_child(mesh)


## --no-clip: every GroundOutline let go, its materials back at full radius.
func _unclip(root: Node) -> void:
	for c in root.get_children():
		if c is GroundOutline:
			for m: ShaderMaterial in c.materials:
				m.set_shader_parameter("ground_clip", 0.0)
			c.queue_free()
		else:
			_unclip(c)


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
