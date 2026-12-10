extends "res://tools/quarry/grass_bench.gd"
## Stills of the quarry's ground cover from the game camera at a list of
## places, and one map from straight above. Run windowed on the Forward+ build:
##   godot --path <project> res://tools/quarry/foliage_snap.tscn -- <out_dir> [name ...]

## Name, x, z, distance, pitch (degrees down), yaw (degrees; 0 looks toward -Z).
const PLACES := [
	["meadow_near", -4.0, 30.0, 8.0, 35.0, 0.0],
	["meadow_far", -4.0, 30.0, 25.0, 65.0, 0.0],
	["road_near", 9.0, -4.0, 8.0, 35.0, 20.0],
	["road_far", 9.0, -4.0, 25.0, 65.0, 20.0],
	["stream_near", -13.0, -23.0, 9.0, 35.0, 0.0],
	["stream_far", -13.0, -23.0, 25.0, 65.0, 0.0],
	["saddle_near", 40.0, -30.0, 9.0, 35.0, -60.0],
	["saddle_far", 40.0, -30.0, 25.0, 65.0, -60.0],
	["town_near", 40.0, 36.0, 9.0, 35.0, 90.0],
	["town_far", 40.0, 36.0, 25.0, 65.0, 90.0],
	["pit_far", 0.0, -48.0, 28.0, 60.0, 0.0],
	["rim_near", 22.0, -40.0, 10.0, 35.0, -90.0],
	["east_far", 84.0, 20.0, 25.0, 65.0, 0.0],
	["west_far", -34.0, 4.0, 25.0, 65.0, 0.0],
	["slope_near", -30.0, 44.0, 10.0, 35.0, 120.0],
	["elder_trunk", 73.35, 24.42, 6.0, 12.0, 200.0],
	["elder_game", -26.86, 32.67, 16.0, 40.0, 30.0],
]


func _run() -> void:
	_build()
	await _frames(120)
	for i in 3:
		await get_tree().physics_frame
	var want := OS.get_cmdline_user_args().slice(1)
	if want.is_empty() or want.has("map"):
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = 200.0
		cam.position = Vector3(30.0, 150.0, -14.0)
		cam.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
		await _frames(60)
		sv.get_texture().get_image().save_png(out_dir.path_join("map.png"))
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	for p: Array in PLACES:
		if not want.is_empty() and not want.has(p[0]):
			continue
		var y := _height(Vector2(p[1], p[2]))
		var focus := Vector3(p[1], y + 1.0, p[2])
		var pitch := deg_to_rad(p[4])
		var back := Vector3(0.0, sin(pitch), cos(pitch)).rotated(Vector3.UP, deg_to_rad(p[5]))
		cam.position = focus + back * float(p[3])
		cam.look_at(focus, Vector3.UP)
		await _frames(60)
		sv.get_texture().get_image().save_png(out_dir.path_join("%s.png" % p[0]))
		print("foliage snap: %s ground %.2f" % [p[0], y])
	get_tree().quit()


func _height(p: Vector2) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 120.0, p.y), Vector3(p.x, -60.0, p.y))
	var hit := sv.find_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if hit.has("position") else _ground_y(p)
