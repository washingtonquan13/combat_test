class_name GroundOutline
extends Node
## Clips VFX layers that lie on the ground to the ground surface the
## spell actually laid, so they stop where it stops (walls, ledges, slopes
## it didn't reach) instead of at the spell's circle. One source of truth:
## the surface's own film (DecalSurface.outline(), the distance field its
## edge is drawn from) feeds every material given here, through the
## uniforms of ground_outline.gdshaderinc. Parts in the air don't use it.
##
## Until a film is found at `centre` (the surface is laid at impact, a
## frame or more after the VFX may start) the layers stay whole; with no
## surface there at all (a lab, a spell into the air) they stay whole.
##
##   GroundOutline.follow(self, ground_point, [wave_mat, drops_mat])

## How often to look for the film again once lost (merged, frozen to ice).
const LOOK_EVERY := 0.1

var centre: Vector3
var materials: Array[ShaderMaterial] = []
var _film: Node
var _look_in := 0.0


static func follow(vfx: Node, at: Vector3, mats: Array) -> GroundOutline:
	var o := GroundOutline.new()
	o.name = "GroundOutline"
	o.centre = at
	for m: ShaderMaterial in mats:
		o.materials.append(m)
	vfx.add_child(o)
	return o


func add(mat: ShaderMaterial) -> void:
	materials.append(mat)
	_feed()


func _process(delta: float) -> void:
	if not is_instance_valid(_film):
		_film = null
		_look_in -= delta
		if _look_in > 0.0:
			return
		_look_in = LOOK_EVERY
		_film = SurfaceManager.film_at(centre, WorldManager.context_for(self))
	_feed()


func _feed() -> void:
	var outline: Dictionary = _film.outline() if is_instance_valid(_film) else {}
	for m in materials:
		if outline.is_empty():
			m.set_shader_parameter("ground_clip", 0.0)
			continue
		m.set_shader_parameter("ground_sdf", outline.sdf)
		m.set_shader_parameter("ground_sdf_origin", outline.origin_m)
		m.set_shader_parameter("ground_sdf_size", outline.size_m)
		m.set_shader_parameter("ground_clip", 1.0)
