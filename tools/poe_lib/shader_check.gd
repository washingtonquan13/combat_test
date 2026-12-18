extends SceneTree
## Compile-checks every .gdshader in the given res:// folders by assigning each
## to a mesh in a tiny SubViewport for a few frames. Errors print as ERROR lines.
## Run (patched render exe, never headless — headless skips compilation):
##   <godot> --path . --position 1960,40 --resolution 64x64 \
##     --script res://tools/poe_lib/shader_check.gd -- res://dir1/ res://dir2/
## Particle (process) shaders only get a spatial-mode parse; the lab render covers them.
var files := []
var i := -1
var mi: MeshInstance3D
var wait := 0

func _init() -> void:
	for d in OS.get_cmdline_user_args():
		if not d.ends_with("/"): d += "/"
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gdshader"): files.append(d + f)
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 64)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 3)
	vp.add_child(cam)
	mi = MeshInstance3D.new()
	mi.mesh = QuadMesh.new()
	vp.add_child(mi)
	process_frame.connect(_step)

func _step() -> void:
	wait += 1
	if wait % 4 != 0: return
	i += 1
	if i >= files.size():
		print("shader_check: %d files" % files.size())
		quit()
		return
	print("== ", files[i])
	var m := ShaderMaterial.new()
	m.shader = load(files[i])
	mi.material_override = m
