extends SceneTree
## Puts the wind on the scanned small plants (nettles, celandine, the medium
## grass tufts): their imported StandardMaterial3D has no vertex motion, so
## each surface gets world/goblin_quarry/scanned_plant.gdshader with the same
## textures. The bake calls apply() on these meshes as it saves them
## (_meshes_of() in bake_goblin_quarry.gd); run this to redo the saved ones
## without a bake:
##   godot --headless --path . -s res://tools/quarry/scanned_plant_wind.gd

const SHADER := "res://world/goblin_quarry/scanned_plant.gdshader"
const MESHES := "res://world/goblin_quarry/meshes/"
const PLANTS := ["nettle_plant", "celandine_01", "grass_medium_01", "grass_medium_02"]


static func is_windy(file: String) -> bool:
	return file in PLANTS


static func apply(mesh: Mesh) -> void:
	var top := mesh.get_aabb().end.y
	for i in mesh.get_surface_count():
		var std := mesh.surface_get_material(i) as StandardMaterial3D
		if std == null:
			continue
		var m := ShaderMaterial.new()
		m.resource_name = std.resource_name
		m.shader = load(SHADER)
		m.set_shader_parameter("albedo_texture", std.albedo_texture)
		m.set_shader_parameter("arm_texture", std.roughness_texture)
		m.set_shader_parameter("normal_texture", std.normal_texture)
		m.set_shader_parameter("plant_height", maxf(top, 0.01))
		mesh.surface_set_material(i, m)


func _init() -> void:
	var done := 0
	for f in DirAccess.get_files_at(MESHES):
		if not f.ends_with(".res") or not PLANTS.any(func(p: String) -> bool: return f.begins_with(p + "_")):
			continue
		var path := MESHES + f
		var mesh: Mesh = load(path)
		apply(mesh)
		ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
		done += 1
	print("scanned_plant_wind: %d meshes" % done)
	quit()
