extends RefCounted
## LAB: the water orb moved into the game as Water Orb's visual,
## scenes/vfx/water_orb/water_orb.gd (with its shaders). This forwards the
## old lab entry point there so nothing that still preloads this path
## breaks; water_orb_lab.gd preloads the game script directly.

const GameOrb := preload("res://scenes/vfx/water_orb/water_orb.gd")


static func cast(parent: Node, target: Vector3,
		wall_point := Vector3.ZERO, wall_normal := Vector3.ZERO) -> Node3D:
	return GameOrb.cast(parent, target, wall_point, wall_normal)
