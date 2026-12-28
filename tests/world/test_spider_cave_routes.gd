extends AiTestCase
## The spider cave's ways: a person can walk each of them, and each is its own
## way, not the long road round through another. Names and places as in
## tools/cave/cave_volume.py.

const ARRIVAL := Vector3(0, 0, 24)
const BALCONY := Vector3(-2, 0, 5)
const NEST := Vector3(2, 0, -25)
const FLOOR := Vector3(3, -6, -12)
const GROTTO := Vector3(3.5, -6, 3)
## What, from, to, and the longest it may take: a way that is blocked shows
## up as the detour.
const WAYS := [
	["the tunnel out to the balcony", ARRIVAL, BALCONY, 25.0],
	["the bridge to the nest", BALCONY, NEST, 36.0],
	["the shelf down to the floor", Vector3(-7, 0, 4.5), Vector3(-7, -6, -17), 34.0],
	["the passage down to the grotto", Vector3(-1, 0, 17.5), GROTTO, 34.0],
	["the ramp up to the nest", Vector3(9, -6, -3), Vector3(5, 0, -23), 32.0],
	["the grotto out to the floor", GROTTO, FLOOR, 24.0],
	["over the mound", Vector3(-3.5, -2.6, -8.5), FLOOR, 14.0],
]


## The cave has its own floor, and most of it lies under height 0.
func _build_bare_floor() -> void:
	pass


func run() -> void:
	for path in ["res://world/spider_cave/rock.scn", "res://world/spider_cave/ground/cave_ground.tscn"]:
		_root.add_child((load(path) as PackedScene).instantiate())
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationGrid.invalidate()
	var walker := spawn_brute(0.0, 24.0)
	await get_tree().physics_frame
	for way: Array in WAYS:
		var from := _on_floor(way[1])
		var to := _on_floor(way[2])
		walker.global_position = from
		var route: PackedVector3Array = NavigationGrid.find_path(get_tree(), from, to, walker, false)
		var length := 0.0
		for i in range(1, route.size()):
			length += route[i].distance_to(route[i - 1])
		var there := not route.is_empty() and route[route.size() - 1].distance_to(to) < 1.0
		check(way[0], there and length <= way[3], "%.1f m of %.0f, from %s to %s, ends %s" % [length, way[3], from, to, route[route.size() - 1] if route.size() else "nowhere"])
		print("    %s: %.1f m" % [way[0], length])


func _on_floor(at: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at + Vector3.DOWN * 2.5)
	ray.hit_back_faces = false
	var hit: Dictionary = _root.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.get("position", at)
