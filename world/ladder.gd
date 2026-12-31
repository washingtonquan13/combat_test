@tool
class_name Ladder
extends Node3D
## A grounded-unit-only vertical connector between two points (up to a
## rooftop, down into a pit, ...) that ordinary NavigationGrid pathfinding
## can't cross on its own — NavigationGrid's grid assumes a unit either
## has solid support directly below (grounded) or roams with full
## clearance (flying); a ladder is neither, so it's handled entirely
## OUTSIDE the grid rather than teaching the grid a third case.
##
## No collision on this node or its mesh, deliberately —
## NavigationGrid::collect_static_shapes (gdextension/src/navigation_grid
## .cpp) walks every StaticBody3D in the tree with no way to exclude one,
## so any real physics collision here would make the grid treat the
## ladder's own footprint as solid, blocking the ordinary walk that's
## supposed to reach its base/top in the first place.
##
## Conceptually the same idea as Unreal's NavLinkProxy or Unity's
## NavMeshLink — a manually-placed connector the pathfinder doesn't
## discover on its own. Unlike those, this ISN'T integrated into
## NavigationGrid's own search: find_route() below is called by
## UnitMovement before it walks, prices each ladder (walk to it, climb,
## walk on) against the plain walked path from ordinary
## NavigationGrid.find_path() calls, and the winner is stitched into the
## one route UnitMovement walks — deliberately, to avoid the C++ engine
## changes real graph integration would require for a feature this narrow
## in scope. One ladder per journey; chains of ladders are not searched.
##
## Grounded units only — a flying unit already has unrestricted vertical
## movement and never needs one; UnitMovement only ever calls find_route()
## for a non-flying unit.
##
## Scene setup: base_marker/top_marker are Marker3D children, dragged
## into place in the editor (gives a real 3D gizmo, unlike typing raw
## Vector3 numbers). The ladder faces along its own +Z: the climber
## faces that way on the rungs, both ways (see facing()), so a purely
## vertical ladder still knows which way it faces. The rails and rungs
## are built from the markers (see _build), no collision.

## Paths to Marker3D children marking exactly where a unit's feet land at
## each end. NodePath rather than a direct Marker3D reference — dragging
## a child into a direct-node-typed export slot relies on the editor's
## own remapping when the scene is saved from the UI; a NodePath assigns
## unambiguously either way, including when a scene is authored by hand.
@export var base_marker: NodePath = NodePath("Base")
@export var top_marker: NodePath = NodePath("Top")

## Flat move-budget cost of using this ladder, checked as a hard
## precondition (not a clamp) before a climb ever starts — see
## find_route()/UnitMovement.move_to. Defaults to 0: a ladder is free
## once reached, BG3's rule — only the walk to the near end is paid. Set higher only for the rare ladder that should feel
## like a real commitment.
@export var required_move: float = 0.0

## The climb also costs at least this share of the climber's own Move for a
## turn, so a slow unit can always make it (a Pit's way out).
@export var turn_share: float = 0.0
## The space its foot is in (Space); its top is in the ordinary world.
var base_space: int = 0

## Climbing speed in m/s, along UnitMovement's route (the climb is part
## of the move, see _ladder_route there). 0, the default, is the climb
## clips' own pace (natural_climb_speed: ~1.6 m/s up, ~1.4 down). The
## clip's rate follows whatever this is.
@export var climb_speed: float = 0.0

## Off: no rails or rungs are drawn. The climb is the same: the heights hands
## and feet hold (rung_heights) come from the markers. A Pit's way out.
@export var shown: bool = true

## Who is on the rungs: instance id -> whether it climbs up. Several may
## be, all going the same way, each FOLLOW_DISTANCE behind the one before
## (is_busy_for). Never released explicitly — a holder that has stepped
## off, died or been freed simply stops counting (see climbers()), so no
## exit path can leak a claim and lock the ladder.
var _climbers: Dictionary = {}

## How far short of the near end a unit waits while it may not get on
## (is_busy_for): off the foot, so one climbing down lands clear of it.
const WAIT_DISTANCE: float = 1.2
## How far from the end it gets on at everyone already on the ladder must
## be before the next may follow: a body's height, so a follower's head
## stays under the feet above it.
const FOLLOW_DISTANCE: float = 2.0


## How far in front of the climb line (the base marker's XZ, where the
## unit's origin travels) the rungs sit: where the climb clips' toes
## stand, this far ahead of the root.
const RUNG_OFFSET: float = 0.15
## Half the ladder's width: the clip's trailing hand grips a rail ~0.4
## out from the climb line (the captured ladder was wide).
const RAIL_HALF_SPAN: float = 0.38
## The rails stop at the top: the way off is hands flat on the landing and
## a knee over its edge (tools/anim_lab/ladder_blocking.gd), not a step
## through rails.
const RAIL_ABOVE_TOP: float = 0.0
## The rungs end this many below the landing: from there the climb-over
## (Climb_Over_Top) takes the climber up and onto it. The fallback for a
## clip without its "over_rungs" metadata (over_rungs()); the game's
## climbs 8. tools/anim_lab's blocking still reads this one.
const OVER_RUNGS: float = 3.0
## How far onto the landing, from the climb line, the climb-over ends
## standing — the clip's root motion runs stop -> elbow -> off
## (climb_waypoints) and is baked out of its hips to match. The fallback
## for a clip without its "over_reach" metadata (over_reach()).
const OVER_REACH: float = 1.0

var _built_key: Array = []


## Move unit spends on the climb.
func move_cost(unit: Unit) -> float:
	return maxf(required_move, turn_share * unit.move_per_turn())


func _ready() -> void:
	if not Engine.is_editor_hint():
		add_to_group("ladders")
	_build()


func _process(_delta: float) -> void:
	# Editor only: follow the markers as they are dragged.
	if Engine.is_editor_hint():
		_build()
	else:
		set_process(false)


## The way a climber faces on the rungs: this node's +Z, flattened.
func facing() -> Vector3:
	var forward: Vector3 = global_basis.z
	forward.y = 0.0
	return forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD


## Rung spacing is the climb clip's own: its "rung" metadata, or a whole
## rise for a clip that climbs a rung a cycle and says only that.
static func rung_spacing() -> float:
	var clip: Animation = _clip("Climb_Up")
	if clip == null:
		return 0.28
	return float(clip.get_meta("rung", clip.get_meta("rise", 0.28)))


## The clip over the top edge, going `up` or getting on there.
static func _over_clip(up: bool) -> Animation:
	return _clip("Climb_Over_Top" if up else "Climb_On_Top")


## The clip at the foot, getting on going `up` or off going down.
static func _mount_clip(up: bool) -> Animation:
	return _clip("Climb_Mount" if up else "Climb_Dismount")


## How many rungs below the landing the climb over the top starts (going
## down: getting on there ends).
static func over_rungs(up := true) -> float:
	var clip: Animation = _over_clip(up)
	return float(clip.get_meta("over_rungs", OVER_RUNGS)) if clip else OVER_RUNGS


## How far onto the landing the climb over the top ends standing (going
## down: getting on there starts).
static func over_reach(up := true) -> float:
	var clip: Animation = _over_clip(up)
	return float(clip.get_meta("over_reach", OVER_REACH)) if clip else OVER_REACH


## How long the climb over the top takes (s): its clip's length.
## UnitMovement takes its two legs in this and UnitAnimator plays the
## clip to it.
static func over_seconds(up := true) -> float:
	var clip: Animation = _over_clip(up)
	return clip.length if clip else 0.0


## The climb clip's own pace (m/s): a cycle's rise in a cycle.
static func natural_climb_speed(up := true) -> float:
	var clip: Animation = _clip("Climb_Up" if up else "Climb_Down")
	if clip == null or clip.length <= 0.0:
		return 0.75
	return float(clip.get_meta("rise", 0.3)) / clip.length


## The speed this ladder is climbed at (m/s): climb_speed, or the clip's
## own pace when that is 0; slower by as much as the cycle is shortened to
## fit the ladder's height (loop_rise), so the limbs keep their pace.
func speed(up := true, points := PackedVector3Array()) -> float:
	var own: float = climb_speed if climb_speed > 0.0 else natural_climb_speed(up)
	if points.size() != 6:
		return own
	var clip: Animation = _clip("Climb_Up" if up else "Climb_Down")
	var rise: float = float(clip.get_meta("rise", 0.0)) if clip else 0.0
	return own * loop_rise(points, up) / rise if rise > 0.0 else own


## A cycle may be stretched this share over its own rise before the climb
## takes one more, shorter, instead: legs give a little, never a rung.
const LOOP_GIVE: float = 0.08


## How far one cycle of the climb takes the body on this climb (`points`,
## climb_waypoints): the rungs between the mount and the stop in a whole
## number of cycles, so the loop starts and ends on its first frame at any
## height. Each limb still holds a real rung (LadderGrip): on a height
## that is not the clip's, some steps are a rung shorter.
static func loop_rise(points: PackedVector3Array, up: bool) -> float:
	var clip: Animation = _clip("Climb_Up" if up else "Climb_Down")
	var rise: float = float(clip.get_meta("rise", 0.3)) if clip else 0.3
	var span: float = points[2].y - points[1].y
	return span / maxi(1, ceili(span / rise - LOOP_GIVE)) if span > 0.01 else rise


## The world heights of the rungs, top first, as _build lays them.
func rung_heights() -> PackedFloat32Array:
	var base_node := get_node_or_null(base_marker) as Node3D
	var top_node := get_node_or_null(top_marker) as Node3D
	var base_local: Vector3 = base_node.position if base_node else Vector3.ZERO
	var top_local: Vector3 = top_node.position if top_node else Vector3.UP * 4.0
	var spacing: float = rung_spacing()
	var height: float = top_local.y - base_local.y
	var out := PackedFloat32Array()
	for i in range(1, floori((height - 0.05) / spacing) + 1):
		out.append(to_global(Vector3(base_local.x, top_local.y - spacing * i, base_local.z)).y)
	return out


## How long the mount (or dismount) takes (s): its clip's length.
## UnitMovement walks its leg in this and UnitAnimator plays the clip to
## it. 0 with no clip.
static func mount_seconds(up := true) -> float:
	var clip: Animation = _mount_clip(up)
	return clip.length if clip else 0.0


## How far the unit itself is turned from the ladder's facing (radians
## about Y) `share` of the way through a clip that turns it round: getting
## on at the top it comes facing the edge, off at the foot it leaves facing
## away. The clip's "turn" metadata, 0 throughout for one without.
static func turn_at(clip: Animation, share: float) -> float:
	var curve: PackedFloat32Array = clip.get_meta("turn", PackedFloat32Array()) if clip else PackedFloat32Array()
	if curve.is_empty():
		return 0.0
	var f: float = clampf(share, 0.0, 1.0) * (curve.size() - 1)
	var i: int = mini(floori(f), curve.size() - 1)
	return lerpf(curve[i], curve[mini(i + 1, curve.size() - 1)], f - i)


## How far short of the mount's start the walk comes in along its heading
## (approach), so the last step onto it already goes the way the clip's
## first frame walks.
const APPROACH: float = 0.6
## The mount's start and the approach must have ground the grid stands the
## unit on within MOUNT_STAND_ACROSS of them, and MOUNT_STAND_UP of their
## height; otherwise the climb has no mount. The grid answers in cell
## centres (0.25 m cells), and the mount's start is close by the ladder,
## where the unit's whole clearance does not fit: so the test is the
## unit's radius, one cell over, and a cell and a half across.
const MOUNT_STAND_ACROSS: float = 0.4
const MOUNT_STAND_UP: float = 0.25


## This ladder's climb for `unit` going `up` or down, base to top either
## way (climb_waypoints): with the mount when its start is ground the unit
## can stand on, else without.
func waypoints(unit: Unit, up := true) -> PackedVector3Array:
	var base: Vector3 = base_position()
	var top: Vector3 = top_position()
	var points: PackedVector3Array = climb_waypoints(base, top, facing(), up)
	if points[0] != base and not _can_stand(unit, points[0]):
		return climb_waypoints(base, top, Vector3.ZERO, up)
	return points


## Where the walk to the ladder's foot ends when going up: APPROACH back
## from the mount's start along its heading, so the step onto it is the
## clip's own; the start itself when there is no mount or the approach is
## not ground to stand on.
func approach(unit: Unit, points: PackedVector3Array) -> Vector3:
	var on: Vector3 = points[0]
	var clip: Animation = _clip("Climb_Mount")
	if clip == null or on.is_equal_approx(points[1]):
		return on
	var from: Vector3 = on - mount_heading() * APPROACH
	return from if _can_stand(unit, from) else on


## The way the mount's first frame walks, in the world (its clip's
## mount_heading turned onto this ladder's facing).
func mount_heading() -> Vector3:
	var clip: Animation = _clip("Climb_Mount")
	var heading: float = float(clip.get_meta("mount_heading", 0.0)) if clip else 0.0
	return Basis(Vector3.UP, atan2(facing().x, facing().z)) * Vector3(sin(heading), 0.0, cos(heading))


static func _can_stand(unit: Unit, point: Vector3) -> bool:
	var snap: Dictionary = NavigationGrid.nearest_valid_point(unit.get_tree(), point,
		unit.radius, false, unit, 1)
	if not snap.found:
		return false
	var at: Vector3 = snap.point
	return Vector2(at.x - point.x, at.z - point.z).length() <= MOUNT_STAND_ACROSS \
		and absf(at.y - point.y) <= MOUNT_STAND_UP


static func _clip(name: String) -> Animation:
	var library := load("res://assets/ladder_animations.tres") as AnimationLibrary
	return library.get_animation(name) if library and library.has_animation(name) else null


## Rails and rungs as one mesh, in this node's space, from base to top.
func _build() -> void:
	var base_node := get_node_or_null(base_marker) as Node3D
	var top_node := get_node_or_null(top_marker) as Node3D
	var base_local: Vector3 = base_node.position if base_node else Vector3.ZERO
	var top_local: Vector3 = top_node.position if top_node else Vector3.UP * 4.0
	var key: Array = [base_local, top_local]
	if key == _built_key:
		return
	_built_key = key
	if not shown:
		return
	var visual := get_node_or_null("Rungs") as MeshInstance3D
	if not visual:
		visual = MeshInstance3D.new()
		visual.name = "Rungs"
		add_child(visual)

	var spacing: float = rung_spacing()
	var foot: Vector3 = base_local + Vector3(0.0, 0.0, RUNG_OFFSET)
	var height: float = top_local.y - base_local.y
	var rail := BoxMesh.new()
	rail.size = Vector3(0.05, height + RAIL_ABOVE_TOP, 0.07)
	var rung := CylinderMesh.new()
	rung.top_radius = 0.018
	rung.bottom_radius = 0.018
	rung.height = RAIL_HALF_SPAN * 2.0
	rung.radial_segments = 8
	rung.rings = 1
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		var at := Vector3(side * RAIL_HALF_SPAN, (height + RAIL_ABOVE_TOP) * 0.5, 0.0)
		tool.append_from(rail, 0, Transform3D(Basis.IDENTITY, foot + at))
	var across := Basis(Vector3.BACK, PI * 0.5)
	# Counted down from the landing, so the rung the climb-over starts
	# from (over_rungs() below it) is a real rung under the support foot.
	# rung_heights() counts them the same way.
	var count: int = floori((height - 0.05) / spacing)
	for i in range(1, count + 1):
		tool.append_from(rung, 0, Transform3D(across, foot + Vector3.UP * (height - spacing * i)))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.42, 0.3, 0.2)
	material.roughness = 0.9
	tool.set_material(material)
	visual.mesh = tool.commit()


## The units on this ladder right now. Forgets whoever has left it.
func climbers() -> Array[Unit]:
	var on: Array[Unit] = []
	for id: int in _climbers.keys():
		var holder := instance_from_id(id) as Unit
		if holder and holder.climbing_ladder() == self:
			on.append(holder)
		else:
			_climbers.erase(id)
	return on


## Called by UnitMovement while `unit` is on the ladder, going `up` or down.
func claim(unit: Unit, up: bool) -> void:
	_climbers[unit.get_instance_id()] = up


## Whether `unit`, about to get on at `entry` going `up` (or down), must
## wait: someone is coming the other way, or the one ahead is still
## within FOLLOW_DISTANCE of where it gets on.
func is_busy_for(unit: Unit, up: bool, entry: Vector3) -> bool:
	for other: Unit in climbers():
		if other == unit:
			continue
		if _climbers[other.get_instance_id()] != up:
			return true
		if other.global_position.distance_to(entry) < FOLLOW_DISTANCE:
			return true
	return false


func base_position() -> Vector3:
	var marker := get_node_or_null(base_marker) as Node3D
	return marker.global_position if marker else global_position


func top_position() -> Vector3:
	var marker := get_node_or_null(top_marker) as Node3D
	return marker.global_position if marker else global_position


## How close a walked path's end must come to the asked-for point to
## count as getting there (find_path snaps an unstandable point).
const ARRIVAL: float = 1.0

static var _cache_key: Array = []
static var _cache_route: Dictionary = {}


## The ONE shared query behind UnitMovement.plan_route — so the real move,
## its preview and the AI's pricing of a move can't disagree about whether
## a destination takes a ladder.
##
## A ladder is taken, wherever the destination is, when it is the only
## way there or the cheaper one (BG3 routes through ladders the same way):
## the walk to its near end, the free climb, and the walk on from its far
## end, against the plain walked path. Only a move that changes level
## looks at all (the unit nearer the near end's height, the destination
## nearer the far end's), so a flat click costs no path query.
##
## Returns {} when walking is as good or the only option. Otherwise:
##   ladder: Ladder
##   near / far: Vector3 — the end walked to, and the end climbed to
##   near_planned: RoutePlanner.plan()'s {path, cumulative_cost} to near,
##     planned without a budget so the caller sees the whole cost
##   tail_waypoints: find_path from far to the destination (UnitMovement
##     plans it with what budget is left)
##   going_up: bool — which way to walk climb_waypoints (see its header)
##   points: the climb for this unit, base to top (Ladder.waypoints). Going
##     up, near_planned ends at the mount's approach (Ladder.approach), not
##     at points[0]; going down, far is points[0], the mount's start.
## Whether a budget covers the climb is the caller's question (see
## UnitMovement.plan_route): the same route serves every budget.
##
## Cached on the last query (unit, cells, occupancy, ignore): the preview
## asks every frame and the mouse sitting still is the common case.
static func find_route(unit: Unit, destination: Vector3, ignore: Array = []) -> Dictionary:
	var candidates: Array = []
	var goal := Space.of_point(destination, unit)
	for end in _climbable_ends(unit):
		if goal != (Space.WORLD if end[3] else (end[0] as Ladder).base_space):
			continue
		var near: Vector3 = end[1]
		var far: Vector3 = end[2]
		# Out of a pit or into it is told by the space, whatever the heights.
		if (end[0] as Ladder).base_space == Space.WORLD and absf(destination.y - far.y) >= absf(destination.y - near.y):
			continue
		candidates.append(end)
	if candidates.is_empty():
		return {}

	var tree: SceneTree = unit.get_tree()
	var key: Array = [
		unit.get_instance_id(),
		NavigationGrid.world_to_cell(unit.global_position, unit),
		NavigationGrid.world_to_cell(destination, unit),
		NavigationGrid.occupancy_version(tree, unit),
		ignore.hash(),
		Space.of(unit), goal,
	]
	if key == _cache_key and (_cache_route.is_empty() or in_use(_cache_route.ladder)):
		return _cache_route
	var route: Dictionary = _best_route(unit, destination, ignore, candidates)
	_cache_key = key
	_cache_route = route
	return route


## The ladder ends `unit` could climb to from the level it stands on:
## [ladder, near, far, going_up] for each ladder in its world whose near
## end is nearer the unit's height than its far end. find_route's first
## filter, and the AI's question of what heights a grounded unit can ever
## get to (see AiScorer._can_ever_reach) — one copy, so the AI never
## counts a climb the move wouldn't consider.
## Whether a ladder can be climbed: there, and not one of a closing Pit's.
static func in_use(ladder: Variant) -> bool:
	return is_instance_valid(ladder) and (ladder as Ladder).is_in_group("ladders")


static func _climbable_ends(unit: Unit) -> Array:
	var ends: Array = []
	# "ladders" is one global group with no world in it, and every area is
	# authored around the origin, so a ladder two areas away sits at
	# coordinates this unit could plausibly route to.
	for node in unit.get_tree().get_nodes_in_group("ladders"):
		var ladder := node as Ladder
		if not ladder or not ladder.is_inside_tree():
			continue
		if ladder.get_world_3d() != unit.get_world_3d():
			continue
		var top: Vector3 = ladder.top_position()
		var base: Vector3 = ladder.base_position()
		for going_up in [true, false]:
			var near: Vector3 = base if going_up else top
			var far: Vector3 = top if going_up else base
			if ladder.base_space == Space.WORLD and absf(unit.global_position.y - near.y) >= absf(unit.global_position.y - far.y):
				continue
			if Space.of(unit) != (ladder.base_space if going_up else Space.WORLD):
				continue
			ends.append([ladder, near, far, going_up])
	return ends


## Heights a grounded unit can reach by one climb from where it stands —
## the far ends of _climbable_ends. No path query: whether the walk to the
## ladder exists is the route's question, not this one's.
static func climbable_heights(unit: Unit) -> PackedFloat32Array:
	var heights := PackedFloat32Array()
	for end in _climbable_ends(unit):
		heights.append((end[2] as Vector3).y)
	return heights


static func _best_route(unit: Unit, destination: Vector3, ignore: Array, candidates: Array) -> Dictionary:
	var sampler: Callable = SurfaceManager.cost_sampler(unit)
	var best_cost: float = INF
	# Asked once for every leg: a spot nobody can stand near (a cliff face)
	# is refused here, not by each ladder's own search.
	var goal := Space.of_point(destination, unit)
	var standable: bool = Space.as_if(unit, goal, _can_arrive.bind(unit, destination, ignore))
	var direct: Dictionary = {} if goal != Space.of(unit) or not _worth_asking(unit, unit.global_position, destination, standable) \
			else _plan_leg(unit, unit.global_position, destination, ignore, sampler)
	if not direct.is_empty():
		best_cost = _end_cost(direct)

	var best: Dictionary = {}
	for candidate in candidates:
		var ladder: Ladder = candidate[0]
		var near: Vector3 = candidate[1]
		var far: Vector3 = candidate[2]
		var going_up: bool = candidate[3]
		# Straight-line floor first: most ladders lose to the plain walk
		# without a single path query.
		var floor_cost: float = _flat(unit.global_position, near) + ladder.move_cost(unit) + _flat(far, destination)
		if floor_cost >= best_cost:
			continue
		# A misplaced ladder whose climb would cut through geometry
		# declines to engage rather than animate through it (see
		# climb_waypoints for the reproduced corner-clip).
		var points: PackedVector3Array = Space.as_if(unit, ladder.base_space, ladder.waypoints.bind(unit, going_up))
		if not _worth_asking(unit, far if going_up else points[0], destination, standable):
			continue
		if not Space.as_if(unit, ladder.base_space, _climb_path_is_clear.bind(unit, points, going_up)):
			continue
		# The mount's ends: the walk up comes in to its approach, and the
		# walk on from the bottom leaves from its start.
		var approach: Vector3 = ladder.approach(unit, points) if going_up else near
		if not going_up:
			far = points[0]
		# The far side first: what the ladder doesn't lead to is refused
		# before the long walk to it is worked out for nothing.
		var tail: Dictionary = Space.as_if(unit, Space.WORLD if going_up else ladder.base_space, \
				_plan_leg.bind(unit, far, destination, ignore, sampler))
		if tail.is_empty():
			continue
		var near_planned: Dictionary = _plan_leg(unit, unit.global_position, approach, ignore, sampler)
		if near_planned.is_empty():
			continue
		var total: float = _end_cost(near_planned) + ladder.move_cost(unit) + _end_cost(tail)
		if total >= best_cost:
			continue
		best_cost = total
		best = {
			"ladder": ladder,
			"near": near,
			"far": far,
			"near_planned": near_planned,
			"tail_waypoints": tail.waypoints,
			"going_up": going_up,
			"points": points,
		}
	return best


## Whether a walk to `to` can end within ARRIVAL of it: there is a spot
## that close the unit fits. The same spot find_path snaps to, so a no here
## is a no from every _plan_leg to it. Looks a little past ARRIVAL.
static func _can_arrive(unit: Unit, to: Vector3, ignore: Array) -> bool:
	var cells: int = ceili(ARRIVAL / NavigationGrid.CELL_SIZE) + 2
	var spot: Dictionary = NavigationGrid.nearest_valid_point(unit.get_tree(), to,
		unit.radius + unit.avoidance_margin, false, unit, cells, unit, ignore)
	return spot.found and (spot.point as Vector3).distance_to(to) <= ARRIVAL


## Whether _plan_leg could be anything but {}: a walk that can arrive, or
## no walk at all (see its trivial leg).
static func _worth_asking(unit: Unit, from: Vector3, to: Vector3, standable: bool) -> bool:
	return standable or from.distance_to(to) <= unit.arrival_tolerance


## A walked leg, planned without a budget: {path, cumulative_cost,
## waypoints}, or {} when it does not get there. Standing on the start
## already is a real, free leg — the common case right after a climb,
## when the next order is the climb back.
static func _plan_leg(unit: Unit, from: Vector3, to: Vector3, ignore: Array, sampler: Callable) -> Dictionary:
	if from.distance_to(to) <= unit.arrival_tolerance:
		var trivial := PackedVector3Array([from, to])
		return {"path": trivial, "cumulative_cost": PackedFloat32Array([0.0, 0.0]), "waypoints": trivial}
	var waypoints: PackedVector3Array = NavigationGrid.find_path(unit.get_tree(), from, to, unit, false, ignore)
	if waypoints.size() < 2 or waypoints[waypoints.size() - 1].distance_to(to) > ARRIVAL:
		return {}
	var planned: Dictionary = RoutePlanner.plan(waypoints, 9999.0, sampler)
	planned["waypoints"] = waypoints
	return planned


static func _end_cost(planned: Dictionary) -> float:
	var cost: PackedFloat32Array = planned.cumulative_cost
	return cost[cost.size() - 1] if cost.size() > 0 else 0.0


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The actual climb route, ALWAYS expressed base-to-top regardless of
## which direction a unit is actually traveling — the caller reverses the
## result for a top-to-base descent (find_route and
## UnitMovement._ladder_route both know the real direction). Goes
## straight up first, staying at BASE's own XZ (clear the whole way up,
## since that's where a unit walks up to on ordinary ground before ever
## starting to climb), THEN horizontally at TOP's height onto TOP's XZ —
## that leg lands exactly at the landing surface's own height, so it
## grazes along the top of whatever's there instead of cutting through
## its interior.
##
## NOT safe to compute from whichever endpoint happens to be passed
## first — a real, reproduced bug: an earlier version anchored the
## vertical run at the FIRST argument's XZ, which broke climbing down
## (top is inset ONTO its landing, so a vertical run at top's XZ plunges
## through the landing's solid interior). The path is always computed in
## one canonical order and the caller reverses it.
##
## Shared by find_route's safety check and UnitMovement._ladder_route's
## actual climb, so what's validated and what's played can never
## disagree.
##
## Always six points, base-to-top, a leg between each pair:
##   0 on: where the mount starts, on the ground beside the ladder
##   1 mount: base's XZ, on the rung the mount ends standing on
##   2 stop: over_rungs() rungs below the landing — the rungs end here
##   3 elbow: base's XZ at top's height
##   4 off: over_reach() onto the landing toward top
##   5 top
## Leg 0-1 is the mount (Climb_Mount up, Climb_Dismount down); legs 2-3
## and 3-4 the climb-over (Climb_Over_Top up, Climb_On_Top down), the
## same legs whichever way the list is walked. A short ladder or a top
## close to the climb line collapses some legs to zero length; they are
## kept, so the indices hold, and reached at once.
##
## The clips up and down are not each other's reverse, so on, mount, stop and
## off are where the ones for this way (`up`) have them.
##
## THE MOUNT. Given the ladder's `facing`, and a Climb_Mount (going down,
## Climb_Dismount) clip, on is the clip's mount_from turned onto the facing
## (back from the ladder), at base's height; mount is the rung nearest the
## clip's own rise. The rungs are counted from the landing, so a height
## that is not a whole number of them comes out in this leg, half a rung at
## most. The loop fits itself between mount and stop (loop_rise). With no
## facing, no clip, or a ladder too short to have a rung under stop, on and
## mount are base: the climb starts at the foot.
static func climb_waypoints(base: Vector3, top: Vector3, facing := Vector3.ZERO, up := true) -> PackedVector3Array:
	var elbow := Vector3(base.x, top.y, base.z)
	var stop := Vector3(base.x, maxf(base.y, top.y - over_rungs(up) * rung_spacing()), base.z)
	var ahead := Vector3(top.x - base.x, 0.0, top.z - base.z)
	var off: Vector3 = elbow + ahead.limit_length(over_reach(up))
	var on: Vector3 = base
	var mount: Vector3 = base
	var clip: Animation = _mount_clip(up) if facing != Vector3.ZERO else null
	if clip:
		var from: Vector3 = clip.get_meta("mount_from", Vector3.ZERO)
		var rung: float = rung_spacing()
		if from.y < 0.0 and stop.y - base.y >= rung * 0.5:
			var rungs: int = maxi(0, roundi((stop.y - base.y + from.y) / rung))
			mount = Vector3(base.x, stop.y - rungs * rung, base.z)
			var turn := Basis(Vector3.UP, atan2(facing.x, facing.z))
			on = base + turn * Vector3(from.x, 0.0, from.z)
	return PackedVector3Array([on, mount, stop, elbow, off, top])


## Whether `points` (Ladder.waypoints)' planned route is actually clear of
## solid geometry along its full length, not just at its endpoints (those
## are already confirmed valid points by construction — this checks what
## connects them). Sampled roughly every 0.5m along each segment against
## NavigationGrid's own already-baked solidity data, via
## nearest_valid_point with max_radius_cells=0 — passing 0 means
## find_nearest_free_cell (see navigation_grid.cpp) never searches
## outward from the sampled point's own exact cell, so a `found: false`
## result means precisely "this exact point is solid," not "nothing
## valid was found nearby." No new NavigationGrid binding needed — this
## reuses the exact query nearest_valid_point already exposes.
##
## Checked with flying=true, even though a ladder is otherwise a
## grounded-only mechanic (see this file's own header) — that's about who
## may USE a ladder and how it costs move budget, not about what makes a
## given point in space "clear." A mid-climb point is airborne by
## definition (gripping a ladder, not standing on unsupported ground), so
## the right validity rule for it is flying's — pure clearance, no
## "solid directly below" requirement — not grounded's. Checking with
## flying=false was a real bug caught by testing, not a hypothetical:
## every sampled point partway up any vertical climb has nothing solid
## directly beneath it by construction, so that check rejected every
## climb, including entirely unobstructed ones.
##
## Second bug caught by the SAME test run, same root cause (guessing
## instead of reading is_valid_cell's actual C++): flying=true ALSO
## enforces NavigationGrid's own FLIGHT_MIN_ALTITUDE floor
## (navigation_grid.cpp's is_valid_cell, the `if (flying)` block at the
## very top) — a "you can't hover at ground level" GAME RULE, not a
## collision fact, and it rejected this ladder's own base region (a
## typical ground-level base sits well under that altitude). There's no
## public query for "clear of solid geometry, no support-below
## requirement, no altitude floor" — building one would be exactly the
## NavigationGrid engine change this whole feature was built to avoid.
## Sample points below that floor are skipped instead: they're always
## close to `near`, already confirmed walkable by the ordinary
## ground-based find_path call earlier in find_route, so skipping them
## isn't skipping a real risk — it's a small region this specific check
## structurally can't see, covered by a different one instead. The floor is
## measured from the ground UNDER each sample (flight_floor_at), as the grid
## measures it: a world-height cut only ever matched it for a landing near
## y 0, and refused every climb onto a platform higher than the floor
## itself (a rampart walk at 2.2 m), because the last metre over the
## landing is below the flier floor there.
##
## Third bug, also caught by the same run: max_radius_cells=0 (an exact,
## no-snap check) is precise but brittle exactly where this needs it
## least — the horizontal step lands deliberately ON a landing surface's
## own top boundary (see climb_waypoints), and rasterize_chunk's
## inside-test is inclusive of a box's exact boundary, so a sample
## landing in the cell nearest that boundary can get classified as still
## part of the solid platform rather than the clear space just above it.
## Every OTHER caller in this codebase that snaps a point sidesteps this
## with a real (nonzero) search radius; a small one (SNAP_RADIUS_CELLS,
## one cell) fixes the false rejection at an exact boundary without
## meaningfully weakening real-obstruction detection — an obstacle
## actually worth rejecting a ladder over spans many cells, not one.
static func _climb_path_is_clear(unit: Unit, points: PackedVector3Array, going_up: bool) -> bool:
	const SAMPLE_SPACING: float = 0.5
	const SNAP_RADIUS_CELLS: int = 1

	var clearance: float = unit.radius + unit.avoidance_margin
	var waypoints: PackedVector3Array = points.duplicate()
	if not going_up:
		waypoints.reverse()

	for i in range(1, waypoints.size()):
		var a: Vector3 = waypoints[i - 1]
		var b: Vector3 = waypoints[i]
		var segment_length: float = a.distance_to(b)
		if segment_length < 0.001:
			continue

		var steps: int = max(1, ceili(segment_length / SAMPLE_SPACING))
		for s in range(steps + 1):
			var t: float = float(s) / float(steps)
			var sample: Vector3 = a.lerp(b, t)
			if sample.y < NavigationGrid.flight_floor_at(unit.get_tree(), sample, unit):
				continue
			var check: Dictionary = NavigationGrid.nearest_valid_point(unit.get_tree(), sample, clearance, true, unit, SNAP_RADIUS_CELLS)
			if not check.found:
				return false

	return true
