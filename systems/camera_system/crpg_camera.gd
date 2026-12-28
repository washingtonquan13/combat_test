extends Camera3D
class_name CRPGCamera

## Classic CRPG-style orbit camera (Baldur's Gate 3 / Pillars of Eternity style).
##
## There is exactly one behavior model — orbit an anchor point, zoom toward/
## away from it, auto-pitch downward as you zoom out, rotate with Q/E. Bound
## and unbound modes differ in exactly one respect: where the anchor point
## comes from.
##
##   BOUND (focus_target assigned): the selected unit while exploring,
##   whoever's turn it is in a fight:
##     anchor = focus_target's position (+ focus_offset), plus a pan
##     offset. In a fight WASD pans within max_pan_radius of the target;
##     outside one WASD lets go of the target (UNBOUND).
##
##   UNBOUND (focus_target is null):
##     anchor = a free point in space that WASD moves directly, with no
##     leash. A new selection or camera_center binds again; a move order
##     does not, the view stays where the player put it.
##
## Controls — InputMap actions (see project.godot > Input Map) rather
## than hardcoded keys, except the middle-mouse drag:
##   camera_rotate_left / camera_rotate_right (Q / E), or middle-mouse
##     drag — yaw around the anchor
##   camera_pan_forward/backward/left/right (W A S D) — move the anchor
##   camera_zoom_in / camera_zoom_out (scroll wheel)  — zoom toward/away
##     from the anchor (clamped to min_distance/max_distance)
##   camera_center (Home) — centre on the selected unit and follow it
##
## Pitch is never controlled directly — it's always derived from zoom
## distance via min_pitch/max_pitch, in both modes, exactly like bound
## mode always has been. The one exception is character mode, below.
##
## CHARACTER MODE (camera_character_mode, V; Neverwinter Nights 2's
## Character Mode): a close view bound to a unit, the selected one (or
## whoever turn order has bound in a fight), the pivot near its head
## (character_pivot_fraction of Unit.height), character_min/max_distance
## away. A middle-mouse drag turns yaw AND pitch, from character_pitch_down
## below the horizon to character_pitch_up above it, so the player can look
## up at sky and ceilings. The wheel zooms in character_zoom_step steps.
## WASD does nothing here: the view stays on the unit (panning would let go
## of it, and a close view of nobody is no view). Selection and turn rules
## are the normal ones; a new selection rebinds. Toggling back restores
## the normal zoom (so its pitch) and yaw from before.
##
## Because yaw/pitch/distance/anchor are all continuous shared state, and
## focus_target's own setter converts the anchor's stored offset between
## "relative to a target" and "absolute position" at the exact moment of
## any transition (see that property's own doc comment), gaining, losing,
## or switching focus_target at runtime never jumps the anchor's position.
##
## Every frame the camera is placed, never eased, round the eased anchor
## (_eased_anchor) and looks at it. Only yaw, pitch, distance, the anchor
## and the corrections below ease. No correction is ever written into
## distance or anchor.
##
## IN THE OPEN (_open_place), the normal view, NOTHING SOLID MOVES THE
## CAMERA. Walls, houses and tall props between it and the party fade
## (WallCutaway, BG3's way), and x-ray silhouettes show units behind the
## rest. Only the ground does: the camera stays ground_clearance over the
## ground round about, never climbing faster than lift_slope, and swings up
## to look over a hill in the way, keeping its distance.
##
## CLOSE (_close_place), in character mode or with rock over the anchor (a
## cave): walls, rock and rising ground draw it in (_pull_in), and it
## stays under the ceiling (_ground_lift, _room_above).
##
## The view blends between the two (_closeness). Whatever the easing, it
## never goes below the ground under it.
##
## Written for Godot 4.x

enum Mode { BOUND, UNBOUND }

## A hit whose normal points up more than this is ground (lift the camera
## over it); anything steeper is a wall or ceiling (pull the camera in).
const GROUND_NORMAL_Y: float = 0.5

@export_group("Target")
## The node the camera orbits. Leave empty for free-roam (unbound) mode.
## A property with a setter, not a plain field, specifically so every
## transition (gaining a target, losing one, switching to a different
## one) keeps the anchor's WORLD POSITION continuous instead of jumping.
## current_anchor_offset means something different in each mode (see its
## own doc comment below): a small offset RELATIVE to focus_target in
## bound mode, but the anchor's ABSOLUTE position in unbound mode.
## Without this setter, losing focus would reinterpret whatever small
## pan offset was active as an absolute world position instead of
## converting it — teleporting the anchor to wherever that offset sits
## near the origin, rather than seamlessly staying exactly where it was
## already looking.
@export var focus_target: Node3D:
	set(value):
		if value == focus_target:
			return
		if is_instance_valid(focus_target) and focus_target.tree_exiting.is_connected(_on_focus_leaving):
			focus_target.tree_exiting.disconnect(_on_focus_leaving)
		if value == null:
			# Character mode is a view OF a unit and cannot outlive it:
			# every way of losing the target (freed, a fight ending, a pan)
			# comes through here, so it leaves the mode the way V does,
			# before the freeze, so the anchor freezes at normal height.
			set_character_mode(false)
			# Losing focus: freeze the anchor's CURRENT world position
			# into current_anchor_offset itself, so unbound mode (which
			# reads it as an absolute position) picks up from exactly
			# where bound mode left off.
			var frozen: Vector3 = _get_anchor_point()
			current_anchor_offset = frozen
			target_anchor_offset = frozen
		elif focus_target == null:
			# Gaining focus from unbound: convert the absolute anchor
			# position into an offset relative to the new target, so
			# bound mode's leash math starts from the right place
			# instead of jumping to "no pan at all."
			var relative: Vector3 = current_anchor_offset - (place_of(value) + _pivot_offset(value))
			current_anchor_offset = relative
			target_anchor_offset = relative
		else:
			# Switching between two different non-null targets: recenter
			# on the new one rather than carrying over however far the
			# player had panned from the old one. current_anchor_offset
			# still eases toward this via the existing lerp in
			# _physics_process — same smoothing any other pan gets.
			target_anchor_offset = Vector3.ZERO
		focus_target = value
		# A target freed (travel, death, an expired summon) would leave
		# the anchor reading a relative offset as absolute. Let go while
		# its position is still there to freeze.
		if value:
			value.tree_exiting.connect(_on_focus_leaving)
## Height of the anchor above the focus target's origin, or above the
## ground under a free-roam anchor. It keeps the anchor in open air: the
## pull-in sweep starts there, and misreads a start inside the ground.
@export var focus_offset: Vector3 = Vector3(0, 1, 0)
## How quickly the anchor the camera orbits catches up to the true anchor
## (a walking target, a new focus). The camera's "swagger".
@export var follow_smoothing: float = 10.0

@export_group("Rotation (Q/E, middle-mouse drag)")
@export var rotation_speed: float = 90.0
## Degrees of yaw per pixel of middle-mouse drag.
@export var mouse_rotation_speed: float = 0.3
@export var rotation_smoothing: float = 10.0

@export_group("Anchor Movement (WASD)")
## Speed the anchor point moves at when panning (bound) or roaming (unbound).
@export var move_speed: float = 12.0
## How quickly the anchor eases toward its input-driven target position.
@export var move_smoothing: float = 10.0
## Max horizontal distance (XZ plane) the anchor may stray from focus_target.
## Bound mode only — unbound mode's anchor is never leashed.
@export var max_pan_radius: float = 8.0
## An underground level's edge: panning keeps the anchor inside its rooms.
## Empty = no limit.
@export var keep_to: BuriedEdge
## How far above and below to search for ground: under a free-roam
## anchor as it moves (it follows the ground up and down), and under the
## camera when terrain stands between it and the anchor.
@export var ground_probe_range: float = 20.0

@export_group("Zoom (Scroll)")
## Metres per wheel notch (x0.1): 2 m, ten notches end to end.
@export var zoom_speed: float = 20.0
@export var zoom_smoothing: float = 8.0
@export var min_distance: float = 5.0
## BG3's range: close enough to read a face, far enough for a skirmish.
## There is no tactical top-down mode. A body much bigger than a person
## (a dragon) no longer fits whole at full zoom.
@export var max_distance: float = 25.0
## The zoom where pitch reaches max_pitch and holds. If max_distance is
## raised past it, each wheel notch out there steps further.
@export var pitch_full_distance: float = 25.0

@export_group("Angle (Pitch) — tied to zoom, both modes")
## Downward pitch angle (degrees) when fully zoomed IN (close to the anchor).
@export var min_pitch: float = 30.0
## Downward pitch angle (degrees) when fully zoomed OUT (far from the anchor).
@export var max_pitch: float = 55.0
## Optional curve mapping zoom-in (0) to zoom-out (1) fraction to pitch interpolation.
@export var pitch_curve: Curve

@export_group("Character Mode (NWN2)")
## Pivot height as a fraction of the bound unit's height: about its head.
@export var character_pivot_fraction: float = 0.85
## Distance from the pivot on entering character mode.
@export var character_distance: float = 4.0
@export var character_min_distance: float = 2.0
@export var character_max_distance: float = 5.0
## Metres per wheel notch in character mode.
@export var character_zoom_step: float = 0.5
## Downward pitch (degrees) on entering character mode.
@export var character_start_pitch: float = 15.0
## Furthest below the horizon the view may look (degrees).
@export var character_pitch_down: float = 55.0
## Furthest above the horizon the view may look (degrees).
@export var character_pitch_up: float = 65.0
## Height kept above the ground under the camera in character mode. Lower
## than ground_clearance, so looking up can bring the camera down near the
## floor instead of lifting it back over the pivot.
@export var character_ground_clearance: float = 0.5

@export_group("Collision")
## Physics layer(s) the camera avoids clipping through — matches this
## project's shared ground/geometry layer (see ClickRouter's own
## ground_collision_mask default). Units live on that same layer but are
## always excluded explicitly (see _excluded_units) — the
## same "environment blocks, units don't" rule LineOfSight already
## establishes for line-of-sight raycasts (see that file's header): a
## party member or enemy walking near the sightline should never yank
## the camera around, only walls/terrain/props should.
@export var collision_mask: int = 1
## Radius of the sphere swept from the anchor to the camera: a bare ray
## slips past a door frame grazing the view.
@export var collision_shape_radius: float = 0.3
## Room kept from a wall or ceiling beyond the sphere, so the near-clip
## plane doesn't poke through at oblique angles.
@export var collision_margin: float = 0.4
## The closest a wall or ceiling may pull the camera to the anchor.
@export var min_collision_distance: float = 1.0
## Height the camera keeps above the ground directly under it.
@export var ground_clearance: float = 1.5

@export_group("Collision Response")
## How fast the rock of a cave draws the camera in. (In character mode
## it goes in at once.)
@export var pull_in_speed: float = 12.0
## How fast higher ground raises the camera in the open. The rise is already
## a gentle slope (lift_slope), so this only rounds its corners.
@export var lift_in_speed: float = 14.0
## Metres the camera may rise per metre it travels over the ground: it
## starts climbing before a cliff, not at it.
@export var lift_slope: float = 1.5
## The steepest view (degrees down) the camera climbs to so as to see over
## a hill between it and what it looks at. Past that the x-ray shows them.
@export var lift_max_pitch: float = 78.0
## How fast it eases back once the obstruction is gone: slower, so it
## settles rather than snaps.
@export var response_out_speed: float = 6.0

@export_group("X-Ray Silhouettes")
## Tints party units (and enemies the party is fighting) through level
## geometry that hides them. Units never hide units. See XRaySilhouettes.
@export var xray_enabled: bool = true
## Enemies in a fight with the party get a silhouette too.
@export var xray_show_enemies: bool = true
## How strongly the tint covers the wall in front of a hidden unit.
@export_range(0.0, 1.0) var xray_fill_alpha: float = 0.45
## Metres level geometry must sit in front of a unit to count as hiding
## it — see xray_silhouette.gdshader for why this cannot be zero.
@export_range(0.0, 2.0) var xray_occlusion_bias: float = 0.1
## Resolution of the level-only depth render the silhouettes test against,
## as a fraction of the screen. Lower is cheaper; edges get coarser.
@export_range(0.25, 1.0) var xray_depth_scale: float = 0.5

# shared state (kept continuous across both modes so switching never snaps)
var current_yaw: float = 0.0        # degrees
var target_yaw: float = 0.0         # degrees
var current_pitch: float = 0.0      # degrees
var target_pitch: float = 0.0       # degrees
var current_distance: float
var target_distance: float

## Bound mode: offset from focus_target's position, leashed to max_pan_radius.
## Unbound mode: no target to offset from, so this IS the absolute anchor
## position in world space, and is never leashed.
var current_anchor_offset: Vector3 = Vector3.ZERO
var target_anchor_offset: Vector3 = Vector3.ZERO

## Character mode (see the header). Set through set_character_mode.
var character_mode: bool = false
## The normal view's target distance and yaw, kept on entering character
## mode and put back on leaving it. Pitch follows from the distance.
var _normal_distance: float
var _normal_yaw: float

## The anchor the camera orbits and looks at: the true anchor
## (_get_anchor_point), eased by follow_smoothing.
var _eased_anchor: Vector3 = Vector3.ZERO

## Eased corrections, always >= 0 and never written into distance or
## anchor, so each returns to 0 by itself once it isn't needed: how much
## a wall or ceiling shortens the distance, and how far the camera is
## raised to keep ground_clearance over the ground under it.
var _pull_in: float = 0.0
var _ground_lift: float = 0.0

## The rise in the open (_open_place), eased.
var _open_lift: float = 0.0
## 0 in the open, 1 close to a unit or under rock; eased between.
var _closeness: float = 0.0

## Built once; the sweep and the ground ray reuse them every frame.
var _sweep := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()

## True from a turn in this camera's world until a fight ends: turn_started
## and combat_ended are global relays, and a fight elsewhere is not ours.
var _fight_here: bool = false

var _xray: XRaySilhouettes


func _get_mode() -> Mode:
	return Mode.BOUND if focus_target != null else Mode.UNBOUND


func _ready() -> void:
	CameraDirector.register_tactical_camera(self)
	CombatManager.turn_started.connect(_on_turn_started)
	CombatManager.combat_ended_in_world.connect(_on_combat_ended)
	# Fires for every world built; the is_ancestor_of() guard in
	# _on_world_loaded skips all but this camera's own (a resident world's
	# camera stays alive while others load).
	WorldManager.world_loaded.connect(_on_world_loaded)
	# Travel back into a resident world reparents the party into it and
	# announces only this; no selection changes on the way.
	WorldManager.world_focused.connect(_on_world_focused)
	SelectionManager.selection_changed.connect(_on_selection_changed)

	target_distance = clamp((min_distance + pitch_full_distance) * 0.5, min_distance, max_distance)
	current_distance = target_distance
	target_pitch = _calculate_pitch_for_distance(current_distance)
	current_pitch = target_pitch

	if focus_target:
		var dir: Vector3 = global_position - (place_of(focus_target) + focus_offset)
		target_yaw = rad_to_deg(atan2(dir.x, dir.z))
	else:
		target_yaw = rotation_degrees.y
		# No target to anchor to: place the initial anchor out in front of
		# wherever the camera starts, so it doesn't snap on the first frame.
		var yaw_rad: float = deg_to_rad(target_yaw)
		var pitch_rad: float = deg_to_rad(target_pitch)
		var forward: Vector3 = Vector3(
			-sin(yaw_rad) * cos(pitch_rad),
			-sin(pitch_rad),
			-cos(yaw_rad) * cos(pitch_rad)
		)
		# Raycast toward the ground first, rather than blindly projecting
		# by current_distance — confirmed bug: on this scene's authored
		# starting angle, a blind projection overshoots the floor and
		# lands the anchor underneath it, in open space below the map.
		# Harmless on its own (nothing used to care where the anchor
		# physically was), but camera collision (see
		# _required_pull_in) then faithfully finds "the floor,
		# hit from below, right in front of the anchor" and pulls the
		# camera down toward it — the reported "stuck in the void" bug.
		# Falls back to the old blind projection if the ray finds nothing
		# (e.g. the camera happens to be aimed at open sky).
		var probe_target: Vector3 = global_position + forward * current_distance
		var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var probe_query := PhysicsRayQueryParameters3D.create(global_position, probe_target)
		probe_query.collision_mask = collision_mask
		var probe_result: Dictionary = space_state.intersect_ray(probe_query)
		target_anchor_offset = (probe_result.position + focus_offset) if not probe_result.is_empty() else probe_target

	current_yaw = target_yaw
	current_anchor_offset = target_anchor_offset
	_eased_anchor = _get_anchor_point()
	_sweep.shape = SphereShape3D.new()
	_setup_xray()
	_setup_outlines()
	_setup_cutaway()


## Built in code rather than authored in crpg_camera.tscn so the knobs
## live in ONE inspector (this camera's X-Ray Silhouettes group) and every
## area's camera gets it without a scene edit.
func _setup_xray() -> void:
	_xray = XRaySilhouettes.new()
	_xray.name = "XRaySilhouettes"
	_xray.enabled = xray_enabled
	_xray.show_enemies = xray_show_enemies
	_xray.fill_alpha = xray_fill_alpha
	_xray.occlusion_bias = xray_occlusion_bias
	_xray.depth_scale = xray_depth_scale
	_xray.setup(self)
	add_child(_xray)


## The screen-space outlines (area targets, a dragged prop's ghost); see
## ScreenOutlines.
func _setup_outlines() -> void:
	var outlines := ScreenOutlines.new()
	outlines.name = "ScreenOutlines"
	outlines.setup(self)
	add_child(outlines)


## The walls between this camera and the party fade (BG3); see WallCutaway.
func _setup_cutaway() -> void:
	var cutaway := WallCutaway.new()
	cutaway.name = "WallCutaway"
	cutaway.setup(self, _get_anchor_point)
	add_child(cutaway)


## In a fight the camera follows whoever's turn it is. See focus_target's
## setter for how this transition stays seamless instead of snapping.
func _on_turn_started(unit: Unit) -> void:
	if not _is_here(unit):
		return
	_fight_here = true
	_centre_on(unit)


## Lets go of whichever unit acted last, then goes back to following the
## selection (deferred: SelectionManager restores the pre-fight selection
## on combat_ended, and units may still read as in combat until it has
## run). The setter freezes the anchor first, so nothing jumps if there is
## no selection to follow. A fight ending in another world is not ours.
func _on_combat_ended(world: World3D) -> void:
	if not _fight_here or world != get_world_3d():
		return
	_fight_here = false
	focus_target = null
	_follow_selection.call_deferred()


## Every area load drops this camera in wherever its OWN .tscn authors
## its starting transform, unrelated to where the party spawned. It
## glides to the selected unit in this world, else the leader, and keeps
## following.
## Ignores `reason` on purpose: the ancestor check scopes this to the
## camera inside the world that was built, so a restore that builds
## several worlds still only moves each one's own camera.
func _on_world_loaded(world: Node, _reason: WorldManager.Entry) -> void:
	_on_world_focused(world)


## Arriving in this camera's world, by load or by travel back into a
## resident one: glide to the selected unit here, else the leader if the
## leader is here.
func _on_world_focused(world: Node) -> void:
	if not world.is_ancestor_of(self):
		return
	var unit := _selected_here()
	if unit == null and _is_here(PartyManager.leader):
		unit = PartyManager.leader
	if unit:
		_centre_on(unit)


# --- Following the selection (BG3) -------------------------------------
#
# Outside a fight the camera follows the first selected unit in its own
# world. WASD lets go (the anchor stays where it is and pans freely); a
# new selection or camera_center (Home) picks it up again, centred. A
# move order never does: the player panned away to look at something,
# and ordering a move there is no reason to take the view back. In a fight turn order owns the camera
# (_on_turn_started), and WASD pans on the max_pan_radius leash instead.

func _on_selection_changed(_units: Array[Unit]) -> void:
	_follow_selection()


## The first selected unit in this camera's world, or null. Selection is
## global; a unit in another world is not this camera's to follow.
func _selected_here() -> Unit:
	for unit in SelectionManager.selected_units:
		if _is_here(unit):
			return unit
	return null


func _is_here(unit: Unit) -> bool:
	return is_instance_valid(unit) and unit.is_inside_tree() \
			and unit.get_world_3d() == get_world_3d()


func _on_focus_leaving() -> void:
	focus_target = null


## Follows the selected unit, centred. While a fight runs here, turn
## order owns the camera.
func _follow_selection() -> void:
	if _fight_here:
		return
	var unit := _selected_here()
	if unit and not unit.in_combat():
		_centre_on(unit)


## Binds to `target` and drops any pan, so the anchor glides onto it.
func _centre_on(target: Node3D) -> void:
	focus_target = target
	current_anchor_offset = Vector3.ZERO
	target_anchor_offset = Vector3.ZERO


## Enters or leaves character mode (see the header). Entering needs a unit
## to bind to: the one already followed, else the selected one here; with
## neither it stays normal. Entering keeps the yaw, so the view dollies in
## rather than swinging round.
func set_character_mode(on: bool) -> void:
	if on == character_mode:
		return
	if on:
		var target: Node3D = focus_target if focus_target else _selected_here()
		if target == null:
			return
		_normal_distance = target_distance
		_normal_yaw = target_yaw
		character_mode = true
		_centre_on(target)
		target_distance = character_distance
		target_pitch = character_start_pitch
	else:
		character_mode = false
		target_distance = _normal_distance
		target_yaw = _normal_yaw


func _unhandled_input(event: InputEvent) -> void:
	if not CameraDirector.has_control():
		return

	# Middle-mouse drag turns the camera like Q/E: drag right, turn right.
	# In character mode it also pitches: drag up, look up.
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		if UIStack.can_open():
			target_yaw -= event.relative.x * mouse_rotation_speed
			if character_mode:
				target_pitch = clampf(target_pitch + event.relative.y * mouse_rotation_speed,
						-character_pitch_up, character_pitch_down)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("camera_character_mode"):
		if UIStack.can_open():
			set_character_mode(not character_mode)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("camera_center"):
		var unit := _selected_here()
		if unit and UIStack.can_open():
			_centre_on(unit)
		return

	var scroll_up: bool = event.is_action_pressed("camera_zoom_in")
	var scroll_down: bool = event.is_action_pressed("camera_zoom_out")
	if not (scroll_up or scroll_down) or not UIStack.can_open():
		return
	# Ctrl + wheel steps the height plane (ClickRouter._step_plane), never
	# the zoom - checked here as well as consumed there, so it holds
	# whichever of the two sees the event first.
	if Input.is_action_pressed("fly_altitude_modifier"):
		return

	if character_mode:
		target_distance = clampf(target_distance + (-character_zoom_step if scroll_up else character_zoom_step),
				character_min_distance, character_max_distance)
		return

	# Identical in both modes: zoom toward/away from the anchor, clamped.
	# Steps grow in proportion past pitch_full_distance, so the long
	# range out to max_distance is a few notches, not dozens.
	var step: float = zoom_speed * 0.1 * maxf(1.0, target_distance / pitch_full_distance)
	target_distance += (-step if scroll_up else step)
	target_distance = clamp(target_distance, min_distance, max_distance)


func _process(delta: float) -> void:
	# A resident world's camera keeps running while another world is
	# focused; only the focused one reads the keys.
	if not CameraDirector.has_control() or CameraDirector._tactical_camera != self \
			or not UIStack.can_open():
		return

	_handle_rotation_input(delta)
	_handle_anchor_movement_input(delta)


func _physics_process(delta: float) -> void:
	# Yaw uses angle-aware lerping done correctly in radians (lerp_angle expects
	# radians; feeding it raw degrees causes rapid, incorrect wraparound).
	var yaw_rad: float = lerp_angle(deg_to_rad(current_yaw), deg_to_rad(target_yaw), 1.0 - exp(-rotation_smoothing * delta))
	current_yaw = rad_to_deg(yaw_rad)

	current_distance = lerp(current_distance, target_distance, 1.0 - exp(-zoom_smoothing * delta))

	# Character mode's pitch is the player's (the drag); normal pitch
	# follows the zoom.
	if character_mode:
		target_pitch = clampf(target_pitch, -character_pitch_up, character_pitch_down)
	else:
		target_pitch = _calculate_pitch_for_distance(current_distance)
	current_pitch = lerp(current_pitch, target_pitch, 1.0 - exp(-zoom_smoothing * delta))

	current_anchor_offset = current_anchor_offset.lerp(target_anchor_offset, 1.0 - exp(-move_smoothing * delta))
	var space := get_world_3d().direct_space_state
	var excluded := _excluded_units()
	_sweep.shape.radius = collision_shape_radius
	_sweep.collision_mask = collision_mask
	_ray.collision_mask = collision_mask
	var was := _eased_anchor
	_eased_anchor = _eased_anchor.lerp(_get_anchor_point(), 1.0 - exp(-follow_smoothing * delta))
	if _ceiling_over(space, excluded, was) == INF:
		# Eased, so a ledge between two units is a rise, not a step. The
		# camera has a floor of its own.
		var stand := _ground_height(space, excluded, _eased_anchor, _eased_anchor.y) + _pivot_offset(focus_target).y
		if stand > _eased_anchor.y:
			_eased_anchor.y = lerpf(_eased_anchor.y, stand, 1.0 - exp(-lift_in_speed * delta))
	else:
		_keep_anchor_above_ground(space, excluded, was)

	var pitch_rad: float = deg_to_rad(current_pitch)
	# Matches Godot's real forward convention (-Z at yaw 0, pitch 0).
	var forward: Vector3 = Vector3(
		-sin(yaw_rad) * cos(pitch_rad),
		-sin(pitch_rad),
		-cos(yaw_rad) * cos(pitch_rad)
	)

	# Two ways to stand clear of the world. In the open the view passes
	# through whatever is in the way (walls and houses fade, WallCutaway)
	# and hills raise it. Close to a unit, or with rock closed over the
	# anchor (a cave), it is drawn in instead. The view blends from one to
	# the other, so an overhang crossed for a frame moves nothing.
	var under_rock := _ceiling_over(space, excluded, _eased_anchor) != INF
	_closeness = lerpf(_closeness, 1.0 if character_mode or under_rock else 0.0, 1.0 - exp(-zoom_smoothing * delta))
	if _closeness < 0.01:
		_closeness = 0.0
	elif _closeness > 0.99:
		_closeness = 1.0
	var at := Vector3.ZERO
	if _closeness < 1.0:
		at += _open_place(space, excluded, forward, delta) * (1.0 - _closeness)
	else:
		_open_lift = 0.0
	if _closeness > 0.0:
		at += _close_place(space, excluded, forward, delta) * _closeness
	else:
		_pull_in = 0.0
		_ground_lift = 0.0
	if not under_rock:
		at.y = maxf(at.y, _ground_height(space, excluded, at, at.y) + collision_shape_radius)
	global_position = at
	look_at(_eased_anchor, Vector3.UP)


## Where the camera stands in the open: on its orbit, raised over the
## ground. Raised, it keeps the zoom the player chose: it swings up over
## the anchor instead of flying off to the top of a cliff.
func _open_place(space: PhysicsDirectSpaceState3D, excluded: Array[RID], forward: Vector3, delta: float) -> Vector3:
	var orbit := _eased_anchor - forward * current_distance
	var lift := _open_ground_lift(space, excluded, orbit)
	var speed: float = lift_in_speed if lift > _open_lift else response_out_speed
	_open_lift = lerpf(_open_lift, lift, 1.0 - exp(-speed * delta))
	return _eased_anchor + (orbit + Vector3.UP * _open_lift - _eased_anchor).limit_length(current_distance)


## Where it stands close to a unit or under rock: drawn in before whatever
## solid is in the way.
func _close_place(space: PhysicsDirectSpaceState3D, excluded: Array[RID], forward: Vector3, delta: float) -> Vector3:
	var sweep := _required_pull_in(space, excluded, forward, current_distance)
	if character_mode and sweep.pull_in > _pull_in:
		# Close up there is no room to ease: a frame late is a frame inside.
		_pull_in = sweep.pull_in
	else:
		var pull_speed: float = pull_in_speed if sweep.pull_in > _pull_in else response_out_speed
		_pull_in = lerpf(_pull_in, sweep.pull_in, 1.0 - exp(-pull_speed * delta))
	var orbit := _eased_anchor - forward * maxf(current_distance - _pull_in, min_collision_distance)
	var lift := _required_ground_lift(space, excluded, orbit, sweep.terrain_between)
	var lift_speed: float = lift_in_speed if lift > _ground_lift else response_out_speed
	_ground_lift = lerpf(_ground_lift, lift, 1.0 - exp(-lift_speed * delta))
	# However slowly it eases, the camera never sinks into the ground: it
	# keeps at least its own collision radius above it.
	_ground_lift = maxf(_ground_lift, lift - (_ground_clearance() - collision_shape_radius))
	if not sweep.terrain_between:
		_ground_lift = _room_above(space, excluded, orbit, _ground_lift)
	return orbit + Vector3.UP * _ground_lift


## Bound mode: anchor = focus_target + offset + leashed pan offset.
## Unbound mode: anchor = the pan offset itself, never leashed; its height
## follows the ground as it moves (_follow_ground).
func _get_anchor_point() -> Vector3:
	if focus_target:
		return place_of(focus_target) + _pivot_offset(focus_target) + current_anchor_offset
	return current_anchor_offset


## Where something is, as a view from above treats it: down a pit, that is
## the ground over it. The floor is not cut (see Pit), so an anchor kept at
## the mouth has the same clearances and ceilings as on whole ground, and
## the camera never goes down to a room that shares the pit's place.
static func place_of(thing: Node3D) -> Vector3:
	return Pit.out_of(thing, thing.global_transform).origin


## The anchor's height over `target`: focus_offset, or in character mode
## character_pivot_fraction of the unit's height (its head). The eased
## anchor glides between the two on a toggle.
func _pivot_offset(target: Node3D) -> Vector3:
	if not character_mode:
		return focus_offset
	var height: float = (target as Unit).height if target is Unit else 2.0
	return Vector3(0.0, height * character_pivot_fraction, 0.0)


func _ground_clearance() -> float:
	return character_ground_clearance if character_mode else ground_clearance


## Units share the ground's layer, and must never move the camera.
## Global on purpose, and harmlessly so: a unit in another world has no
## body in this world's space, and excluding it costs nothing.
func _excluded_units() -> Array[RID]:
	var excluded: Array[RID] = []
	for unit in UnitQuery.all_units(get_tree()):
		excluded.append(unit.get_rid())
	# Walls that fade when in the way (WallCutaway) never move the camera.
	for body in get_tree().get_nodes_in_group(WallCutaway.GROUP):
		if body is CollisionObject3D:
			excluded.append(body.get_rid())
	# Nor does a prop that is flying or tumbling past.
	for body in get_tree().get_nodes_in_group(MovableProp.MOVING_GROUP):
		if body is CollisionObject3D:
			excluded.append(body.get_rid())
	return excluded


## Sweeps a sphere from the eased anchor to where the camera would sit.
## A wall or ceiling in the way (a hit whose normal faces sideways or
## down) gives the pull-in that keeps the camera in front of it. Ground in
## the way (a normal facing up: a hill rising behind the camera) gives no
## pull-in; it only reports terrain_between, and the ground lift raises
## the camera over it. It counts as ground only if the ray down the view
## line agrees (the sphere's deepest contact can be the ramp under a
## wall) and there is open sky over the anchor (in a cave or under a
## roof, lifting would put the camera on top of it). Looking up (character
## mode) the camera is below the anchor and lifting would undo the pitch,
## so ground in the way pulls it in instead.
func _required_pull_in(space: PhysicsDirectSpaceState3D, excluded: Array[RID],
		forward: Vector3, distance: float) -> Dictionary:
	var clear := {"pull_in": 0.0, "terrain_between": false}
	_sweep.transform = Transform3D(Basis(), _eased_anchor)
	_sweep.motion = -forward * distance
	_sweep.exclude = excluded
	var cast := space.cast_motion(_sweep)
	# A clear sweep reports a safe fraction of 1.0, not an empty array;
	# empty means the query couldn't run at all.
	if cast.is_empty() or cast[0] >= 1.0:
		return clear
	_sweep.transform = Transform3D(Basis(), _eased_anchor + _sweep.motion * cast[1])
	var touch := space.get_rest_info(_sweep)
	if forward.y < 0.0 and not touch.is_empty() and touch.normal.y > GROUND_NORMAL_Y \
			and _is_ground_along(space, excluded, _sweep.motion * cast[1]) \
			and _ceiling_over(space, excluded, _eased_anchor) == INF:
		clear.terrain_between = true
		return clear
	var safe: float = maxf(cast[0] * distance - collision_margin, min_collision_distance)
	return {"pull_in": maxf(distance - safe, 0.0), "terrain_between": false}


## In the open: how far `orbit` must be raised to clear the ground under it
## and to see the anchor over the ground between. The ground round about
## counts too, less the further it is (lift_slope), so turning or panning
## towards a cliff climbs gradually: the answer never steps.
func _open_ground_lift(space: PhysicsDirectSpaceState3D, excluded: Array[RID], orbit: Vector3) -> float:
	var lift := _ground_height(space, excluded, orbit, orbit.y) + ground_clearance - orbit.y
	for radius: float in [1.5, 3.0, 5.0, 8.0]:
		for i in 8:
			var at := orbit + Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 8.0) * radius
			lift = maxf(lift, _ground_height(space, excluded, at, orbit.y)
					+ ground_clearance - orbit.y - radius * lift_slope)
	var out := orbit - _eased_anchor
	var flat := Vector2(out.x, out.z).length()
	var over := flat * tan(deg_to_rad(lift_max_pitch)) - out.y
	for i in range(1, 8):
		var t := i / 8.0
		var on_line := _eased_anchor + out * t
		var need := (_ground_height(space, excluded, on_line, on_line.y) + collision_shape_radius - on_line.y) / t
		lift = maxf(lift, minf(need, over))
	return maxf(lift, 0.0)


## The height of the ground at `at`, or -INF: the terrain, else a floor no
## higher than `below`, else the lowest bare collider. Houses, trees and
## props standing on it are not ground.
func _ground_height(space: PhysicsDirectSpaceState3D, excluded: Array[RID], at: Vector3, below: float) -> float:
	var skip := excluded.duplicate()
	var bare := -INF
	_ray.from = Vector3(at.x, maxf(at.y, below) + ground_probe_range, at.z)
	_ray.to = Vector3(at.x, at.y - ground_probe_range, at.z)
	for i in 8:
		_ray.exclude = skip
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			break
		match WallCutaway.kind_of(hit.collider):
			WallCutaway.Kind.TERRAIN:
				return hit.position.y
			WallCutaway.Kind.FLOOR:
				if hit.position.y <= below + collision_shape_radius:
					return hit.position.y
			WallCutaway.Kind.BARE:
				bare = hit.position.y
		skip.append(hit.rid)
	return bare


## How far `orbit` must be raised to sit ground_clearance above the
## ground directly under it, or 0. With terrain between the camera and
## the anchor (only ever under open sky) the camera may be inside a
## hill, so the ray starts ground_probe_range up; otherwise it starts at
## the camera, so a roof over an indoor camera is never mistaken for the
## ground. A bridge or overhang over the camera but not the anchor can
## still be taken for ground in the first case.
func _required_ground_lift(space: PhysicsDirectSpaceState3D, excluded: Array[RID],
		orbit: Vector3, terrain_between: bool) -> float:
	var top: float = ground_probe_range if terrain_between else collision_shape_radius
	_ray.from = orbit + Vector3.UP * top
	_ray.to = orbit + Vector3.DOWN * ground_probe_range
	_ray.exclude = excluded
	var hit := space.intersect_ray(_ray)
	if hit.is_empty():
		return 0.0
	return maxf(hit.position.y + _ground_clearance() - orbit.y, 0.0)


## The height of the lowest ceiling (a surface facing down) within
## ground_probe_range over `at`, or INF under open sky.
func _ceiling_over(space: PhysicsDirectSpaceState3D, excluded: Array[RID], at: Vector3) -> float:
	_ray.from = at
	_ray.to = at + Vector3.UP * ground_probe_range
	_ray.exclude = excluded
	var hit := space.intersect_ray(_ray)
	if not hit.is_empty() and hit.normal.y < -GROUND_NORMAL_Y:
		return hit.position.y
	return INF


## True unless the first thing on the ray from the anchor along `motion`
## (a little past the sweep's stop) faces sideways or down.
func _is_ground_along(space: PhysicsDirectSpaceState3D, excluded: Array[RID], motion: Vector3) -> bool:
	_ray.from = _eased_anchor
	_ray.to = _eased_anchor + motion + motion.normalized() * (collision_shape_radius * 2.0)
	_ray.exclude = excluded
	var hit := space.intersect_ray(_ray)
	return hit.is_empty() or hit.normal.y > GROUND_NORMAL_Y


## `lift`, cut short so the camera's sphere stays under any ceiling over
## `orbit`.
func _room_above(space: PhysicsDirectSpaceState3D, excluded: Array[RID],
		orbit: Vector3, lift: float) -> float:
	if lift <= 0.0:
		return lift
	var ceiling := _ceiling_over(space, excluded, orbit)
	return maxf(minf(lift, ceiling - collision_shape_radius - orbit.y), 0.0)


## The eased anchor glides in a straight line to a new focus. If this
## frame's step went into a hill or cliff between two units, it is set
## back on top: the ground under its new spot, searched down from the
## lowest ceiling over where it was. It then rides over the ridge.
func _keep_anchor_above_ground(space: PhysicsDirectSpaceState3D, excluded: Array[RID],
		was: Vector3) -> void:
	_ray.from = was
	_ray.to = _eased_anchor
	_ray.exclude = excluded
	var hit := space.intersect_ray(_ray)
	if hit.is_empty() or hit.normal.y < -GROUND_NORMAL_Y:
		return
	# Under the ceiling over where it was AND over where it is going: a
	# glide to a unit indoors meets the wall, and must not land on the roof.
	var top := minf(was.y + ground_probe_range,
		minf(_ceiling_over(space, excluded, was), _ceiling_over(space, excluded, _get_anchor_point())) - 0.05)
	_ray.from = Vector3(_eased_anchor.x, top, _eased_anchor.z)
	_ray.to = Vector3(_eased_anchor.x, _eased_anchor.y - ground_probe_range, _eased_anchor.z)
	var ground := space.intersect_ray(_ray)
	if not ground.is_empty():
		_eased_anchor.y = maxf(_eased_anchor.y, ground.position.y + _pivot_offset(focus_target).y)


func _handle_rotation_input(delta: float) -> void:
	# Note: in Godot, increasing rotation_degrees.y turns the camera
	# counterclockwise (left) when viewed from above — the opposite of the
	# usual "E turns right" expectation. Q therefore increases yaw (turn
	# left) and E decreases it (turn right) to match that expectation.
	# A blocking screen (the party sheet) has Q/E for itself.
	if not UIStack.can_open():
		return
	if Input.is_action_pressed("camera_rotate_left"):
		target_yaw += rotation_speed * delta
	if Input.is_action_pressed("camera_rotate_right"):
		target_yaw -= rotation_speed * delta


## Moves the anchor point with WASD, relative to the camera's current facing,
## flattened to the ground plane (yaw only — ignoring pitch keeps panning
## level instead of diving with the camera's tilt). Following a unit in a
## fight, the result is leashed to max_pan_radius around it; otherwise the
## camera lets go of its target and pans free, since target_anchor_offset
## IS the absolute anchor position there.
func _handle_anchor_movement_input(delta: float) -> void:
	# Character mode stays on its unit: WASD does nothing (see the header).
	if character_mode:
		return
	var input_dir: Vector2 = _get_wasd_input()
	if input_dir == Vector2.ZERO:
		return
	# Outside a fight panning lets go of the followed unit; the setter
	# freezes the anchor where it is.
	if focus_target and not (focus_target is Unit and focus_target.in_combat()):
		focus_target = null

	var facing: Array = _get_flat_facing(current_yaw)
	var forward: Vector3 = facing[0]
	var right: Vector3 = facing[1]

	var move: Vector3 = (right * input_dir.x + forward * -input_dir.y) * move_speed * delta
	target_anchor_offset += move

	_limit_pan()
	if _get_mode() == Mode.UNBOUND:
		_follow_ground()


## Keeps a pan on its leash round the followed unit, and inside the rooms
## of a level that names them (keep_to).
func _limit_pan() -> void:
	var from := Vector3.ZERO
	if _get_mode() == Mode.BOUND:
		target_anchor_offset = target_anchor_offset.limit_length(max_pan_radius)
		from = place_of(focus_target) + _pivot_offset(focus_target)
	if keep_to:
		target_anchor_offset = keep_to.nearest_inside(from + target_anchor_offset) - from


## Free roam: sets the anchor focus_offset.y above the ground under its
## new spot, up a slope or down off a ledge alike. Written into the true
## anchor, so it never ratchets. Searches down from the lowest ceiling
## over the anchor (else ground_probe_range up), so panning under a roof
## stays under it; a hill the anchor has run into shows no ceiling facing
## down, so the search finds its top. A step that lands inside a wall
## sees no ceiling either, so panning in from outside a building can put
## the anchor on its roof.
func _follow_ground() -> void:
	var space := get_world_3d().direct_space_state
	var here := target_anchor_offset
	var top := here + Vector3.UP * ground_probe_range
	_ray.exclude = _excluded_units()
	_ray.from = here
	_ray.to = top
	var ceiling := space.intersect_ray(_ray)
	if not ceiling.is_empty() and ceiling.normal.y < -GROUND_NORMAL_Y:
		top = ceiling.position + Vector3.DOWN * 0.05
	var ground := _ground_height(space, _ray.exclude, Vector3(here.x, top.y - ground_probe_range, here.z), top.y - ground_probe_range)
	if ground != -INF:
		target_anchor_offset.y = ground + focus_offset.y


## Ground-plane forward/right for a given yaw, ignoring pitch. Signs match
## Godot's actual camera basis at pitch 0 (forward = -Z, right = +X).
func _get_flat_facing(yaw_deg: float) -> Array:
	var yaw_rad: float = deg_to_rad(yaw_deg)
	var forward: Vector3 = Vector3(-sin(yaw_rad), 0.0, -cos(yaw_rad))
	var right: Vector3 = Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
	return [forward, right]


func _get_wasd_input() -> Vector2:
	var input_dir: Vector2 = Vector2.ZERO
	if Input.is_action_pressed("camera_pan_forward"):
		input_dir.y -= 1.0
	if Input.is_action_pressed("camera_pan_backward"):
		input_dir.y += 1.0
	if Input.is_action_pressed("camera_pan_left"):
		input_dir.x -= 1.0
	if Input.is_action_pressed("camera_pan_right"):
		input_dir.x += 1.0
	return input_dir.normalized() if input_dir.length() > 0.0 else input_dir


## Maps the current zoom distance to a downward pitch angle. Used in both modes.
func _calculate_pitch_for_distance(distance: float) -> float:
	var t: float = inverse_lerp(min_distance, pitch_full_distance, distance)
	t = clamp(t, 0.0, 1.0)
	var curved: float = t
	if pitch_curve:
		curved = pitch_curve.sample(t)
	return lerp(min_pitch, max_pitch, curved)
