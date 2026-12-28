extends SceneTree
## Turns shelter_kit.py's glTF into assets/level/shelter_kit/: one mesh a
## piece in meshes/, wearing the kit's materials. A material that is already
## there is kept, so what is tuned in the editor survives a rebuild.
##   godot --headless --path . --script res://tools/kits/make_shelter_kit.gd -- <kit.glb>

const OUT := "res://assets/level/shelter_kit/"
## name: [colour (linear), roughness, how much roughness wanders, lit]
const LOOKS := {
	"panel": [Color(0.36, 0.365, 0.37), 0.42, 0.1], "trim": [Color(0.065, 0.065, 0.07), 0.38, 0.1],
	"frame": [Color(0.115, 0.115, 0.12), 0.38, 0.1], "leaf": [Color(0.27, 0.273, 0.278), 0.36, 0.1],
	"metal": [Color(0.15, 0.15, 0.16), 0.38, 0.1], "concrete": [Color(0.26, 0.26, 0.26), 0.8, 0.08],
	"floor": [Color(0.05, 0.05, 0.055), 0.45, 0.1], "ceiling": [Color(0.26, 0.26, 0.26), 0.8, 0.08],
	"cast": [Color(0.1, 0.102, 0.107), 0.6, 0.2],
	"cut": [Color(0.012, 0.012, 0.014), 1.0, 0.0], "sheet": [Color(0.62, 0.6, 0.56), 0.95, 0.0],
	"blanket": [Color(0.2, 0.21, 0.22), 1.0, 0.0], "beige": [Color(0.55, 0.5, 0.38), 0.6, 0.1],
	"lamp": [Color(1, 1, 1), 0.5, 0.0],
}


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT + "meshes"))
	for name: String in LOOKS:
		if not ResourceLoader.exists(OUT + name + ".tres"):
			ResourceSaver.save(_material(name), OUT + name + ".tres")
	var state := GLTFState.new()
	var doc := GLTFDocument.new()
	if doc.append_from_file(OS.get_cmdline_user_args()[0], state) != OK:
		push_error("cannot read the kit"); quit(1); return
	var kit := doc.generate_scene(state)
	for node in kit.find_children("*", "", true, false):
		var from: Mesh = node.mesh.get_mesh() if node is ImporterMeshInstance3D else (node.mesh if node is MeshInstance3D else null)
		if from == null:
			continue
		var mesh := ArrayMesh.new()
		for i in from.get_surface_count():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from.surface_get_arrays(i))
			mesh.surface_set_material(i, load(OUT + from.surface_get_material(i).resource_name + ".tres"))
		var err := ResourceSaver.save(mesh, OUT + "meshes/" + node.name + ".res", ResourceSaver.FLAG_COMPRESS)
		print("piece ", node.name, " ", mesh.get_aabb(), " ", error_string(err))
	kit.free()
	quit()


func _material(name: String) -> StandardMaterial3D:
	var look: Array = LOOKS[name]
	var m := StandardMaterial3D.new()
	# The kit's meshes carry 0.6 as vertex colour and 1.0 on worn edges.
	var plain := name in ["floor", "ceiling", "cut"]
	var c: Color = look[0] if plain else look[0] / 0.6
	c.a = 1.0
	m.albedo_color = c.linear_to_srgb()
	m.vertex_color_use_as_albedo = not plain
	m.roughness = look[1]
	if look[2] > 0.0:
		var noise := FastNoiseLite.new()
		noise.frequency = 0.006
		noise.fractal_octaves = 3
		var ramp := Gradient.new()
		ramp.set_color(0, Color(1 - look[2], 1 - look[2], 1 - look[2]))
		ramp.set_color(1, Color.WHITE)
		var tex := NoiseTexture2D.new()
		tex.width = 256; tex.height = 256; tex.seamless = true
		tex.noise = noise; tex.color_ramp = ramp
		m.roughness_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = name != "leaf"
		m.uv1_scale = Vector3.ONE * 0.4
	if name == "cast":
		# The skin of a casting: soft, shallow unevenness.
		var skin := FastNoiseLite.new()
		skin.frequency = 0.03
		skin.fractal_octaves = 4
		var bumps := NoiseTexture2D.new()
		bumps.width = 512; bumps.height = 512; bumps.seamless = true
		bumps.noise = skin; bumps.as_normal_map = true; bumps.bump_strength = 2.0
		m.normal_enabled = true
		m.normal_texture = bumps
		m.normal_scale = 0.25
	if name == "lamp":
		m.vertex_color_use_as_albedo = false
		m.albedo_color = Color.WHITE
		m.emission_enabled = true
		m.emission = Color(1.0, 0.97, 0.93)
		m.emission_energy_multiplier = 3.0
	return m
