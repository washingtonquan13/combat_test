class_name CloudPatch
extends RefCounted
## The cubes one cast filled and still holds, drawn by one visual. Only a
## drawing group: cubes a later cast of the same cloud tops up stay with
## the visual already showing them, so overlapping casts read as one
## cloud without any puff popping. Every rule reads the cubes themselves.

var surface: Surface
var cells: Array[CloudCell] = []
## A fog_cloud.gd visual, shown the cubes through show_cubes()/recede_cubes().
var visual: Node3D
## Over the cubes of a blocks_movement cloud, for the navigation grid to
## route round (SurfaceManager._sync_barrier).
var barrier: StaticBody3D
var context: WorldContext
## The space it fills (Space).
var space: int = Space.WORLD
## The patch this is the rest of, on the other side of a pit's mouth, or
## null. It stands while that one is kept up; its caster pays for that one.
var part_of: CloudPatch
## Who keeps it up, for a maintained cloud (Surface.upkeep); null for one
## that runs out on its own. With tally, the counts upkeep keeps.
var caster: Unit
var tally: Dictionary = {}
## A WALL's line on the ground, as spawn_wall raised it, carried over to
## what a reaction turns it into: a section-by-section reaction
## (SurfaceReaction.section_length) measures along it. Equal when unknown.
var line_from := Vector3.ZERO
var line_to := Vector3.ZERO
## A barrier that can be broken (Surface.barrier_hp): the HP it has left,
## kept here because the barrier body is rebuilt whenever its cubes change.
var barrier_hp_left: int = -1


func _init(p_surface: Surface, p_context: WorldContext) -> void:
	surface = p_surface
	context = p_context


## Held up by its caster (Surface.upkeep): it doesn't age.
func maintained() -> bool:
	if part_of != null:
		return part_of.maintained() and not part_of.cells.is_empty()
	return surface.upkeep != null and caster != null


func centroid(of: Array[CloudCell]) -> Vector3:
	var sum := Vector3.ZERO
	for cell in of:
		sum += cell.centre()
	return sum / maxf(of.size(), 1.0)
