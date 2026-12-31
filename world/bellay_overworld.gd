extends "res://world/overworld.gd"
## The overworld on the city grown in Blender (BellayCity). The scene holds what is placed by hand: doors, districts, light
## and camera. The city itself is put up here, before the avatars land on it.

## How far off a red avatar appears, in map metres: this map has no fog to hold it nearer (OverworldEncounters.spawn_metres).
const CHASER_AT := 100.0


func _ready() -> void:
	var city := BellayCity.new()
	city.name = "City"
	add_child(city)
	move_child(city, 0)
	city.ground.set_camera(_camera)
	super()
	encounters.spawn_distance = CHASER_AT / avatar_speed_scale


## Water blocks everybody on this map.
func fit_avatar(avatar: OverworldAvatar) -> void:
	avatar.collision_mask |= BellayCity.SHORE


func ground_node() -> Node:
	return get_node(^"City/Ground")


func edge_node() -> Node:
	return get_node(^"City/Edge")


func water_height() -> float:
	return 0.0
