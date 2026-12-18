extends Node3D
## LAB ONLY: the Hydrosphere construct on a loop over the stone floor (same
## floor, pillar and caster stand-in as the water bolt/orb labs, glow on as in
## the game's combat environment). Open hydrosphere_lab.tscn.
## TIMELINE: summon 0, frost hit 2.0, lightning 4.0, water 6.0, all three at
## 8.0, dismiss 10.5; loops every CYCLE_LEN.

const Hydro := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere.gd")
const STONE := preload("res://tools/water_lab/hydrosphere/construct/hc_stone.gdshader")
const G := Vector3(5.5, 0.0, 0.0)          # construct's ground point
const PILLAR_POS := Vector3(9.5, 1.5, 0.0)
const PILLAR_SIZE := Vector3(1.0, 3.0, 1.0)
const CYCLE_LEN := 16.0
## [time, event]; hits come from different sides
const EVENTS := [
	[0.0, "summon"],
	[2.0, "frost"],
	[4.0, "lightning"],
	[6.0, "water"],
	[8.0, "triple"],
	[8.15, "triple_lightning"],
	[8.3, "triple_water"],
	[10.5, "dismiss"],
]

## 0 = lumpy wobbling water, 1 = a smooth perfect sphere. Live in the inspector.
@export_range(0.0, 1.0, 0.01) var perfectness := 0.0

var _t := 0.0
var _dir: Director


func _ready() -> void:
	build_world(self)
	make_game_camera(self).current = true
	_dir = Director.new()
	add_child(_dir)


func _process(delta: float) -> void:
	_t += delta
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		_dir.queue_free()
		_dir = Director.new()
		add_child(_dir)
	_dir.perfectness = perfectness
	if is_instance_valid(_dir.h):
		_dir.h.perfectness = perfectness


## Fires EVENTS on accumulated delta. Add it under the stage.
class Director extends Node:
	const H := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere.gd")
	var t := 0.0
	var next := 0
	var h: Node3D
	var perfectness := Director.cmdline_perfectness()

	## --perfect=0.7 on the command line (stills/video runs)
	static func cmdline_perfectness() -> float:
		for a: String in OS.get_cmdline_user_args():
			if a.begins_with("--perfect="):
				return clampf(a.trim_prefix("--perfect=").to_float(), 0.0, 1.0)
		return 0.0

	func _ready() -> void:
		_fire()

	func _process(delta: float) -> void:
		t += delta
		_fire()

	func _fire() -> void:
		var ev: Array = preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd").EVENTS
		while next < ev.size() and t >= float(ev[next][0]):
			var what: String = ev[next][1]
			next += 1
			if what == "summon":
				h = H.summon(get_parent(), preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd").G)
				h.perfectness = perfectness
				continue
			if not is_instance_valid(h):
				continue
			match what:
				"frost":
					h.hit_frost(Vector3(-1, 0.2, 0.3))
				"lightning":
					h.hit_lightning(Vector3(0.3, 0.6, 1.0))
				"water":
					h.hit_water(Vector3(0.2, 0.1, -1.0))
				"triple":   # staggered 0.15 s so each reaction reads on its own
					h.hit_frost(Vector3(-1, 0.1, -0.4))
				"triple_lightning":
					h.hit_lightning(Vector3(0.6, 0.5, 0.8))
				"triple_water":
					h.hit_water(Vector3(0.9, 0.0, -0.5))
				"dismiss":
					h.dismiss()


static func _stone(col: Color, tile: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = STONE
	m.set_shader_parameter("base_col", col)
	m.set_shader_parameter("tile", tile)
	return m


static func build_world(root: Node) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.35, 0.5, 0.75)
	psm.sky_horizon_color = Color(0.7, 0.75, 0.8)
	psm.ground_bottom_color = Color(0.2, 0.18, 0.16)
	psm.ground_horizon_color = Color(0.55, 0.55, 0.55)
	sky.sky_material = psm
	e.sky = sky
	e.background_mode = Environment.BG_SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.6
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	# as world/combat_environment.tres
	e.glow_enabled = true
	e.glow_intensity = 0.7
	e.glow_bloom = 0.02
	e.glow_hdr_threshold = 1.0
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	var back := DirectionalLight3D.new()
	back.rotation_degrees = Vector3(-37, 180, 0)
	back.light_energy = 0.05
	back.light_specular = 5.0
	root.add_child(back)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	ground.material_override = _stone(Color(0.4, 0.37, 0.32), 0.9)
	root.add_child(ground)
	var gcol := GPUParticlesCollisionBox3D.new()
	gcol.size = Vector3(40, 2, 40)
	gcol.position = Vector3(0, -1, 0)
	root.add_child(gcol)
	var pillar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = PILLAR_SIZE
	pillar.mesh = bm
	pillar.material_override = _stone(Color(0.5, 0.46, 0.4), 0.45)
	pillar.position = PILLAR_POS
	root.add_child(pillar)
	var pcol := GPUParticlesCollisionBox3D.new()
	pcol.size = PILLAR_SIZE
	pcol.position = PILLAR_POS
	root.add_child(pcol)
	var cap := MeshInstance3D.new()
	var c := CapsuleMesh.new()
	c.radius = 0.3
	c.height = 1.8
	cap.mesh = c
	var cm := StandardMaterial3D.new()
	cm.albedo_color = Color(0.3, 0.35, 0.6)
	cap.material_override = cm
	cap.position = Vector3(0, 0.9, 0)
	root.add_child(cap)


## Game camera: ~12 m out, pitched ~48 deg down.
static func make_game_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.look_at_from_position(G + Vector3(-1.0, 9.0, 8.5), G + Vector3(0, 0.8, 0))
	return cam


## Close camera on the globe.
static func make_close_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 55.0
	root.add_child(cam)
	cam.look_at_from_position(G + Vector3(-3.6, 2.7, 5.2), G + Vector3(0.3, 1.0, 0))
	return cam
