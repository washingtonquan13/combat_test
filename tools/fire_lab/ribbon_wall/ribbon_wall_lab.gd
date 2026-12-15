extends Node3D
## LAB ONLY: stages the game's ribbon fire wall (fire_wall_ribbons.tscn) on
## a straight 8 m run of cubes and saves stills.
##   godot.console.exe --path . --position 1960,40 --resolution 1280x720 \
##       res://tools/fire_lab/ribbon_wall/ribbon_wall_lab.tscn -- <out_dir> [--day] [--hold] [--old]
## --hold keeps it running at the game view (for --write-movie out.avi
## --fixed-fps 30 --quit-after 150 on the engine command line).
## Also saves ignite.png (catching) and fade.png (dying) and prints GPU
## frame time.
## Views: game (45 deg, 15 m), low (30 deg, 8 m), high (55 deg, 22 m),
## end (along the wall), top (straight down). --hold keeps it running.

const WALL := "res://systems/surface_system/fire_wall_ribbons.tscn"
const OLD_WALL := "res://systems/surface_system/fire_wall.tscn"
const LENGTH := 8.0
## name -> [yaw deg, pitch deg, distance m, look-at height m]
const VIEWS := {
	"game": [20.0, 45.0, 15.0, 1.2], "low": [-25.0, 30.0, 8.5, 1.6], "high": [35.0, 55.0, 22.0, 0.8],
	"end": [84.0, 32.0, 12.0, 1.4], "top": [0.0, 89.0, 16.0, 0.0],
}

var _camera: Camera3D
var _wall: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "res://reports/fire_ribbon_wall"
	_stage(args.has("--day"))
	# --old: the volumetric wall it replaced, same cubes, side by side.
	_wall = _place(OLD_WALL if args.has("--old") else WALL)
	if args.has("--hold"):
		_look("game")
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	await get_tree().create_timer(2.5).timeout
	await _time_gpu()
	var projections := {}
	for view: String in VIEWS:
		_look(view)
		projections[view] = _projection()
		for shot in (3 if view == "game" else 1):
			await get_tree().create_timer(0.35).timeout
			await RenderingServer.frame_post_draw
			var name := view if shot == 0 else "%s_%d" % [view, shot]
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	var file := FileAccess.open("%s/projection.json" % out, FileAccess.WRITE)
	file.store_string(JSON.stringify(projections))
	file.close()
	# Six game-view stills 0.4 s apart: continuity of the base over time.
	_look("game")
	for k in 6:
		await get_tree().create_timer(0.4).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/seq_%d.png" % [out, k])
	# A fresh wall part way through catching, then all of it dying.
	_wall.free()
	_wall = _place(OLD_WALL if args.has("--old") else WALL)
	await get_tree().create_timer(0.25).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/ignite.png" % out)
	await get_tree().create_timer(1.5).timeout
	_wall.recede_cubes(_cells())
	await get_tree().create_timer(0.55).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/fade.png" % out)
	print("LAB RESULT: done")
	get_tree().quit()


## The wall scene burning over _cells().
func _place(path: String) -> Node3D:
	var wall: Node3D = load(path).instantiate()
	add_child(wall)
	wall.show_cubes(_cells())
	return wall


## A straight wall's cubes as the game fills them: LENGTH long down x,
## 1.5 m thick, 4 m tall, standing on the ground.
func _cells() -> Array:
	var cells: Array = []
	var half := roundi(LENGTH * 0.5 / CloudGrid.CELL)
	for x in range(-half, half):
		for y in range(0, 16):
			for z in range(-3, 3):
				cells.append(CloudCell.new(null, Vector3i(x, y, z), -1))
	return cells


## Screen position of points on the wall line (z 0) at x -4..4, h 0..5 m,
## in saved-image pixels, so heights can be read off a still.
func _projection() -> Dictionary:
	var image_size := Vector2(get_viewport().get_texture().get_size())
	var view_size := get_viewport().get_visible_rect().size
	var k := image_size / view_size
	var points := {}
	for xi in range(-8, 9):
		var x := xi * 0.5
		var column := []
		for hi in 11:
			var p := _camera.unproject_position(Vector3(x, hi * 0.5, 0.0)) * k
			column.append([p.x, p.y])
		points[str(x)] = column
	return {"size": [image_size.x, image_size.y], "points": points}


## Mean GPU time per frame at the game view, with the wall and without.
func _time_gpu() -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	_look("game")
	var results := []
	for visible_pass in [true, false, true, false, true]:
		for child in get_children():
			if child == _wall:
				child.visible = visible_pass
		for i in 20:
			await RenderingServer.frame_post_draw
		var sum := 0.0
		for i in 60:
			await RenderingServer.frame_post_draw
			sum += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		if results.size() < 4:
			results.append(sum / 60.0)
	print("LAB GPU ms: with %.3f / %.3f, without %.3f / %.3f, wall ~%.3f" % [results[0], results[2], results[1], results[3], (results[0] + results[2] - results[1] - results[3]) * 0.5])


func _look(view: String) -> void:
	var v: Array = VIEWS[view]
	var target := Vector3(0, v[3], 0)
	var yaw := deg_to_rad(v[0])
	var pitch := deg_to_rad(v[1])
	_camera.position = target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * v[2]
	_camera.look_at(target, Vector3.UP if v[1] < 85.0 else Vector3.FORWARD)


func _stage(day: bool) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.55, 0.7) if day else Color(0.03, 0.035, 0.06)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.75) if day else Color(0.12, 0.14, 0.22)
	env.ambient_light_energy = 0.75
	# The quarry's own glow and tonemap, so brightness judged here carries over.
	env.tonemap_mode = 4
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.1
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 1.1 if day else 0.12
	sun.light_color = Color(1, 0.96, 0.9) if day else Color(0.6, 0.7, 1.0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	var dirt := StandardMaterial3D.new()
	dirt.albedo_color = Color(0.3, 0.27, 0.22)
	dirt.roughness = 0.95
	plane.material = dirt
	ground.mesh = plane
	add_child(ground)
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.42, 0.4, 0.38)
	# A person 1.8 m tall in front, another behind, and a pillar in the wall.
	for spot: Array in [[Vector3(-1.5, 0.9, 2.2), 0], [Vector3(2.0, 0.9, -2.5), 0], [Vector3(4.6, 1.5, 0.0), 1], [Vector3(-6.0, 0.6, -1.0), 2]]:
		var body := MeshInstance3D.new()
		if spot[1] == 0:
			var capsule := CapsuleMesh.new()
			capsule.radius = 0.28
			capsule.height = 1.8
			body.mesh = capsule
		else:
			var box := BoxMesh.new()
			box.size = Vector3(0.9, 3.0, 0.9) if spot[1] == 1 else Vector3(1.6, 1.2, 1.3)
			body.mesh = box
		body.material_override = stone
		body.position = spot[0]
		add_child(body)
	# Height marker: a 4 m post off the left end, white band every metre,
	# red band at 3 m (body crest target), white cap at 4 m.
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.15, 0.15, 0.16)
	var band_mat := StandardMaterial3D.new()
	band_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	band_mat.albedo_color = Color(0.8, 0.8, 0.8)
	var red_mat := band_mat.duplicate()
	red_mat.albedo_color = Color(0.9, 0.1, 0.1)
	var post := MeshInstance3D.new()
	var rod := CylinderMesh.new()
	rod.top_radius = 0.05
	rod.bottom_radius = 0.05
	rod.height = 4.0
	post.mesh = rod
	post.material_override = post_mat
	post.position = Vector3(-5.0, 2.0, 1.2)
	add_child(post)
	for m in range(1, 5):
		var band := MeshInstance3D.new()
		var ring := CylinderMesh.new()
		ring.top_radius = 0.08
		ring.bottom_radius = 0.08
		ring.height = 0.08
		band.mesh = ring
		band.material_override = red_mat if m == 3 else band_mat
		band.position = Vector3(-5.0, m - 0.04, 1.2)
		add_child(band)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
