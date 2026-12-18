extends Node3D
## LAB ONLY: the water bolt firing on a loop at a stone pillar.
## Caster at the origin, pillar face 9 m along +X. Open water_bolt_lab.tscn.
## Static helpers are shared with water_bolt_stills.gd / water_bolt_video.gd.

const WaterBolt := preload("res://tools/water_lab/water_bolt/water_bolt.gd")
const STONE := preload("res://tools/water_lab/water_bolt/lab_stone.gdshader")
const ORIGIN := Vector3(0.95, 1.3, 0.2)   # in front of the caster, ball clear of its body
const TARGET := Vector3(9.0, 1.15, 0.0)   # on the pillar's front face
const NORMAL := Vector3(-1, 0, 0)
const PILLAR_POS := Vector3(9.5, 1.5, 0.0)
const PILLAR_SIZE := Vector3(1.0, 3.0, 1.0)
const CYCLE_LEN := 3.0

var _t := 0.0


func _ready() -> void:
	build_world(self)
	make_camera(self).current = true
	WaterBolt.cast(self, ORIGIN, TARGET, NORMAL)


func _process(delta: float) -> void:
	_t += delta
	if _t >= CYCLE_LEN:
		_t -= CYCLE_LEN
		WaterBolt.cast(self, ORIGIN, TARGET, NORMAL)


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
	# screen-space reflections so wet decals (low roughness) actually reflect
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	# weak back light (from beyond the target, facing the game camera) so wet,
	# glossy surfaces have a light to reflect; mostly specular, no shadows
	var back := DirectionalLight3D.new()
	back.rotation_degrees = Vector3(-37, 180, 0)
	back.light_energy = 0.05
	back.light_specular = 5.0
	back.shadow_enabled = false
	root.add_child(back)
	# ground + its particle collider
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
	# target pillar + its particle collider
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
	# caster stand-in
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


## Game-like CRPG camera (~45 deg pitch, ~12 m out).
static func make_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(4.5, 9.0, 9.0), Vector3(5.0, 0.8, 0.0))
	return cam


## Close inspection camera on the impact.
static func make_close_camera(root: Node) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(6.4, 2.8, 3.6), Vector3(8.4, 1.0, 0.0))
	return cam
