class_name VisionCones
extends Node3D
## BG3's sneak cones: while the player holds Show sneak cones, or a
## selected unit sneaks, every floor where a nearby NPC would see a body
## turns red, all NPCs merged into one red area, cut by real geometry and
## by sight-blocking clouds.
##
## Shadow-map method (Shadow Tactics / Desperados): each watched NPC gets an
## eye, a SubViewport whose camera sits at the NPC's eye and stores, per
## pixel, how far it can see (vision_cone_depth.gdshader). One full-screen
## quad for the player's camera (vision_cone_tint.gdshader) rebuilds each
## pixel's world position and asks every eye whether it sees the point
## `lift` above it: the chest of a body standing there, which is where
## detection's sight ray aims (LineOfSight tries the chest first). So a
## floor behind a waist-high crate is red when a standing chest would
## show over it, as detection would spot one there.
##
## Clouds that block sight (Fog, Darkness: CloudGrid) are in the eyes'
## pictures as stand-in cubes, one per cloud cube, drawn only by eye
## cameras (FOG_LAYER, DARK_LAYER): the cones stop at fog as
## LineOfSight's SurfaceManager.blocks_sight does. Darkness is on its own
## layer so an NPC with Dark Vision sees through it, as it does in
## detection.
##
## Cost: an eye render is about 1.3 ms on the dev PC whatever its size
## (geometry and the sun's shadows, not pixels), while reading the eyes is
## about 0.2 ms. So an eye renders only when its NPC moves or turns, or
## when its picture is older than STALE_SECONDS (doors and props move),
## and at most REFRESHES_PER_TICK eyes render per physics tick. The budget
## follows the tick, not the frame rate: bodies only move on ticks, so a
## faster screen gains nothing from more renders, and the cost stays the
## same at 60 fps or 200. The tint uses
## the matrices each eye was rendered WITH, so a picture and the way it is
## read always agree, however old it is.
##
## Who gets an eye: living NPCs in this node's world that are not the
## player's, shown (not hidden by the darkness), nearest the party first,
## at most MAX_EYES. Shows only in plain exploration (GameMode.EXPLORATION):
## not in a fight, cutscene, dialogue, terminal or other screen.
##
## Range and facing are measured from the body, as detection_manager.gd's
## _spots measures them; only the line-of-sight cut uses the eye. There is
## no circle around an NPC where facing stops mattering: BG3 has none.
## Only floor-like surfaces are painted (as in BG3), so walls and bodies
## stay clean.
##
## Where the display and detection still differ: detection also tries the
## head and lower sight points when the chest is hidden
## (LineOfSight._first_visible), so a body ducking behind a chest-high
## wall with its head showing is seen on a floor the cones leave clear.
##
## Sits under Indicators in MainRoot.tscn, so WorldManager carries it into
## whichever world the player is looking at; the eye viewports go with it
## and see that world.

const MAX_EYES := 8
const REFRESHES_PER_TICK := 2
## A frame that took many ticks (a hitch) doesn't earn a burst of renders.
const MAX_TICKS_BANKED := 2
## Units aren't in an eye's picture, so this only catches level geometry
## that moves (doors, pushed props).
const STALE_SECONDS := 2.0
## Render layer 18, which nothing else uses. The tint quad sits on it so
## eye cameras never draw it (it reads their textures; drawing it into
## them would be a feedback loop), and the x-ray depth camera culls it too
## (xray_silhouettes.gd). Not 20: the x-ray capture owns that one and the
## game camera culls it.
const TINT_LAYER := 1 << 17
## Render layers 17 and 16, which nothing else uses: the sight-blocking
## cloud stand-ins. Only eye cameras draw them; the game camera and the
## x-ray depth camera cull them (xray_silhouettes.gd), and they are only
## visible while the cones show.
const FOG_LAYER := 1 << 16
const DARK_LAYER := 1 << 15
## Drawn under the darkness (sight_mask.gd's darken quad, 100), so the
## cones never show the shape of floor the party hasn't seen.
const TINT_PRIORITY := 90
## Wider than the cone, so the tilted picture still covers the full cone
## at and above eye level.
const EYE_FOV_MARGIN_DEGREES := 20.0
const DEPTH_SHADER := preload("res://systems/sight_system/vision_cone_depth.gdshader")
const TINT_SHADER := preload("res://systems/sight_system/vision_cone_tint.gdshader")
const STAND_IN_SHADER := preload("res://systems/sight_system/vision_cone_stand_in.gdshader")
## Downward tilt of the eye camera, so ground near the NPC's feet is in
## its picture: with a 2:1 picture and 140 degrees across (a 120-degree
## cone plus the margin), it sees about 74 degrees below and 34 above the
## horizon.
const EYE_TILT_DEGREES := 20.0
## Party chest height when no unit is selected; otherwise the selected
## unit's chest, snapped to LIFT_STEP so breathing doesn't move it.
const DEFAULT_LIFT := 1.25
const LIFT_STEP := 0.25
## How far an eye may drift before its picture counts as out of date.
const MOVE_TOLERANCE := 0.02
const TURN_TOLERANCE_DEGREES := 0.5

@export var eye_size := Vector2i(512, 256)
## Shows the cones without the key held, in any mode (a probe loads a
## scene without a world, so there is no EXPLORATION). For probes and tests.
@export var always_shown := false

## One per slot, MAX_EYES of them, made once and reassigned to units.
var _eyes: Array[Dictionary] = []
var _tint: MeshInstance3D
var _tint_material: ShaderMaterial
## Eye renders asked for since the start, for probes.
var renders := 0
## Engine.get_physics_frames() when eyes were last refreshed.
var _last_tick := -1
## The cloud stand-ins: blocks every eye, and blocks eyes without Dark
## Vision.
var _fog: MultiMeshInstance3D
var _dark: MultiMeshInstance3D
## Both layers' material: knows where the eye cameras stand, and draws
## for no other camera.
var _stand_in_material: ShaderMaterial
## The CloudGrid the stand-ins were copied from, and its version then.
var _clouds: CloudGrid
var _clouds_version := -1


func _ready() -> void:
	_tint_material = ShaderMaterial.new()
	_tint_material.shader = TINT_SHADER
	_tint_material.render_priority = TINT_PRIORITY
	_tint = _full_screen_quad(_tint_material)
	_tint.layers = TINT_LAYER
	_tint.visible = false
	add_child(_tint)
	_stand_in_material = ShaderMaterial.new()
	_stand_in_material.shader = STAND_IN_SHADER
	_fog = _stand_in_layer(FOG_LAYER)
	_dark = _stand_in_layer(DARK_LAYER)
	for i in MAX_EYES:
		_eyes.append(_make_eye())


## Whether the cones are on screen this frame.
func showing() -> bool:
	return _tint.visible


## The units that have an eye right now, slot order.
func watched() -> Array[Unit]:
	var out: Array[Unit] = []
	for eye in _eyes:
		if eye.unit != null and is_instance_valid(eye.unit):
			out.append(eye.unit)
	return out


func eye_viewports() -> Array[SubViewport]:
	var out: Array[SubViewport] = []
	for eye in _eyes:
		out.append(eye.viewport)
	return out


func _process(_delta: float) -> void:
	var wanted := always_shown or ((Input.is_action_pressed(&"show_sneak_cones") or _selected_sneaking())
			and GameMode.current_mode() == GameMode.Mode.EXPLORATION)
	var observers: Array[Unit] = []
	if wanted:
		observers = _observers()
	if observers.is_empty():
		_tint.visible = false
		_fog.visible = false
		_dark.visible = false
		return
	var now := Time.get_ticks_msec() / 1000.0
	var just_shown := not _tint.visible
	_assign(observers)
	_copy_clouds(observers[0])
	if just_shown:
		_forget_out_of_date(now)
	_refresh_some(now)
	_push_to_tint()
	_tint_material.set_shader_parameter("lift", _lift())
	_tint.visible = true
	_fog.visible = true
	_dark.visible = true


## BG3 shows the cones while the character you control sneaks.
func _selected_sneaking() -> bool:
	var world := get_world_3d()
	for unit in SelectionManager.selected_units:
		if is_instance_valid(unit) and unit.is_sneaking() and unit.get_world_3d() == world:
			return true
	return false


## How high above the floor the eyes look for a body: the first selected
## unit's chest (lower while it crouches), snapped.
func _lift() -> float:
	var world := get_world_3d()
	for unit in SelectionManager.selected_units:
		if is_instance_valid(unit) and unit.get_world_3d() == world:
			var chest: float = unit.anchor(CharacterModel.Anchor.CHEST).y - unit.global_position.y
			return maxf(LIFT_STEP, snappedf(chest, LIFT_STEP))
	return DEFAULT_LIFT


## Copies the sight-blocking cloud cubes of the world on screen into the
## stand-ins when they changed, and queues every eye for a fresh picture
## (its old one, taken without them, shows until the budget reaches it).
func _copy_clouds(any_unit: Unit) -> void:
	var clouds: CloudGrid = SurfaceManager.clouds_of(any_unit)
	var version := clouds.version
	if clouds == _clouds and version == _clouds_version:
		return
	_clouds = clouds
	_clouds_version = version
	var fog: Array[Vector3] = []
	var dark: Array[Vector3] = []
	for key in clouds.cells:
		var surface: Surface = clouds.cells[key].surface
		if not surface.blocks_sight:
			continue
		if surface.dark_vision_sees_through:
			dark.append(CloudGrid.centre_of(key))
		else:
			fog.append(CloudGrid.centre_of(key))
	_fill_stand_ins(_fog, fog)
	_fill_stand_ins(_dark, dark)
	for eye in _eyes:
		eye.rendered_at = -INF


## Who gets an eye, nearest the party first.
func _observers() -> Array[Unit]:
	var result: Array[Unit] = []
	if CombatManager.combat_running_in_world_of(self):
		return result
	var tree := get_tree()
	if tree == null:
		return result
	# UnitQuery.living_units spans every resident world; this node rides
	# into the world on screen, so its own World3D says which one that is.
	var world := get_world_3d()
	var party: Array[Unit] = []
	var others: Array[Unit] = []
	for unit in UnitQuery.living_units(tree):
		if unit.get_world_3d() != world:
			continue
		if unit.is_player_controlled():
			party.append(unit)
		elif unit.is_visible_in_tree() and not unit.is_asleep() and Space.of(unit) == Space.WORLD:
			# A sleeper sees nothing, so it has no cone. Nor has one down a
			# pit: its picture would show no walls round it.
			others.append(unit)
	if party.is_empty():
		return result
	var distance := {}
	for unit in others:
		var nearest := INF
		for member in party:
			nearest = minf(nearest, unit.global_position.distance_squared_to(member.global_position))
		distance[unit] = nearest
	others.sort_custom(func(a: Unit, b: Unit) -> bool: return distance[a] < distance[b])
	return others.slice(0, MAX_EYES)


## Keeps a unit in the slot it already has, so its picture survives;
## newcomers take the free slots and start out of date.
func _assign(observers: Array[Unit]) -> void:
	var keep := {}
	for unit in observers:
		keep[unit] = true
	var placed := {}
	for eye in _eyes:
		if eye.unit != null and is_instance_valid(eye.unit) and keep.has(eye.unit):
			placed[eye.unit] = true
		else:
			eye.unit = null
			eye.rendered = false
	for unit in observers:
		if placed.has(unit):
			continue
		for eye in _eyes:
			if eye.unit == null:
				eye.unit = unit
				eye.rendered = false
				eye.rendered_at = -INF
				break


## Renders the out-of-date eyes that need it most, REFRESHES_PER_TICK
## for each physics tick since the last refresh: never-rendered first,
## then the oldest. Runs here, not in _physics_process, because an eye
## render is a request for the next drawn frame: placed in a tick, a frame
## with two ticks would place an eye twice and draw it once, and a frame
## with none would draw eyes placed for an older one.
func _refresh_some(now: float) -> void:
	for eye in _eyes:
		(eye.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED
	var tick := Engine.get_physics_frames()
	var ticks := 1 if _last_tick < 0 else mini(tick - _last_tick, MAX_TICKS_BANKED)
	if ticks <= 0:
		return
	_last_tick = tick
	var due: Array[Dictionary] = []
	for eye in _eyes:
		if eye.unit == null:
			continue
		if not eye.rendered or now - eye.rendered_at > STALE_SECONDS or _out_of_date(eye):
			due.append(eye)
	due.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.rendered_at < b.rendered_at)
	for eye in due.slice(0, REFRESHES_PER_TICK * ticks):
		_render(eye, now)


## Pictures taken before the key was let go may be seconds old: drop
## the ones that no longer match (the NPC moved, turned, or gained or lost
## Dark Vision), rather than show where NPCs used to
## look while the budget catches up.
func _forget_out_of_date(now: float) -> void:
	for eye in _eyes:
		if eye.unit != null and eye.rendered and (now - eye.rendered_at > STALE_SECONDS or _out_of_date(eye)):
			eye.rendered = false


## The picture no longer matches its NPC: it moved, turned, or gained or
## lost Dark Vision (which darkness layer the eye draws).
func _out_of_date(eye: Dictionary) -> bool:
	return _moved(eye) or eye.dark_vision != (eye.unit as Unit).dark_vision


## Judged by the body, not the eye anchor: a creature whose eye is a head
## bone sways every frame while idle, and would re-render all the time.
func _moved(eye: Dictionary) -> bool:
	var unit: Unit = eye.unit
	if unit.global_position.distance_to(eye.body_position) > MOVE_TOLERANCE:
		return true
	var turn := _flat_forward(unit).angle_to(eye.body_forward)
	return turn > deg_to_rad(TURN_TOLERANCE_DEGREES)


## Places the eye and asks for one render this frame. The matrices and
## numbers the tint reads are stored now, with the picture they belong to.
func _render(eye: Dictionary, now: float) -> void:
	var unit: Unit = eye.unit
	var camera: Camera3D = eye.camera
	var pose := _eye_pose(unit)
	camera.global_transform = pose
	camera.far = unit.max_sight_range
	camera.fov = clampf(unit.vision_cone_degrees + EYE_FOV_MARGIN_DEGREES, 30.0, 170.0)
	eye.dark_vision = unit.dark_vision
	if unit.dark_vision:
		camera.cull_mask &= ~DARK_LAYER
	else:
		camera.cull_mask |= DARK_LAYER
	var depth_material: ShaderMaterial = eye.material
	depth_material.set_shader_parameter("eye", pose.origin)
	depth_material.set_shader_parameter("range", unit.max_sight_range)
	(eye.viewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	eye.pose = pose
	eye.view = Projection(pose.affine_inverse())
	eye.projection = camera.get_camera_projection()
	eye.forward = _flat_forward(unit)
	eye.range = unit.max_sight_range
	eye.half_cos = cos(deg_to_rad(unit.vision_cone_degrees * 0.5))
	eye.body_position = unit.global_position
	eye.body_forward = _flat_forward(unit)
	eye.rendered = true
	eye.rendered_at = now
	renders += 1
	_tell_stand_ins_the_eyes()


## Where every eye camera with a picture stands, so the stand-ins draw for
## them alone. An eye not yet rendered may still sit at the origin or at its
## last unit's pose, so it is left out until it renders.
func _tell_stand_ins_the_eyes() -> void:
	var at := PackedVector3Array()
	for other in _eyes:
		if other.unit != null and other.rendered:
			at.append((other.camera as Camera3D).global_position)
	_stand_in_material.set_shader_parameter("eyes", at)
	_stand_in_material.set_shader_parameter("eye_count", at.size())


## The eye camera's transform: at the unit's eyes, facing where it faces,
## level, then tilted down.
func _eye_pose(unit: Unit) -> Transform3D:
	var at := unit.anchor(CharacterModel.Anchor.EYE)
	return Transform3D(Basis.looking_at(_flat_forward(unit)), at) \
			* Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-EYE_TILT_DEGREES)), Vector3.ZERO)


func _flat_forward(unit: Unit) -> Vector3:
	var forward := unit.visual_forward()
	forward.y = 0.0
	return forward.normalized() if forward.length_squared() > 0.0001 else Vector3.FORWARD


func _push_to_tint() -> void:
	var textures: Array = []
	var views: Array = []
	var projections: Array = []
	var positions := PackedVector3Array()
	var bodies := PackedVector3Array()
	var forwards := PackedVector3Array()
	var ranges := PackedFloat32Array()
	var half_cos := PackedFloat32Array()
	for eye in _eyes:
		if eye.unit == null or not eye.rendered:
			continue
		textures.append((eye.viewport as SubViewport).get_texture())
		views.append(eye.view)
		projections.append(eye.projection)
		positions.append((eye.pose as Transform3D).origin)
		bodies.append(eye.body_position)
		forwards.append(eye.forward)
		ranges.append(eye.range)
		half_cos.append(eye.half_cos)
	_tint_material.set_shader_parameter("eye_depth", textures)
	_tint_material.set_shader_parameter("eye_view", views)
	_tint_material.set_shader_parameter("eye_projection", projections)
	_tint_material.set_shader_parameter("eye_position", positions)
	_tint_material.set_shader_parameter("eye_body", bodies)
	_tint_material.set_shader_parameter("eye_forward", forwards)
	_tint_material.set_shader_parameter("eye_range", ranges)
	_tint_material.set_shader_parameter("eye_half_angle_cos", half_cos)
	_tint_material.set_shader_parameter("eye_count", positions.size())


func _make_eye() -> Dictionary:
	var viewport := SubViewport.new()
	viewport.size = eye_size
	viewport.use_hdr_2d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.positional_shadow_atlas_size = 0
	viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.use_taa = false
	var camera := Camera3D.new()
	camera.fov = 120.0
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.near = 0.05
	# Left out of the eye's picture, because detection's line of sight
	# (physics) ignores them too: units (a body casts no cone shadow, and
	# the NPC's own head would blind its eye), plants that never hide
	# anyone (grass, ferns, bushes), props tagged see-through (movable
	# crates and barrels, SightTags.EYES_SKIP_LAYER), and the x-ray's
	# capture layer.
	camera.cull_mask = 0xFFFFF & ~TINT_LAYER & ~SightTags.EYES_SKIP_LAYER \
			& ~(1 << (Unit.RENDER_LAYER - 1)) \
			& ~(1 << (XRaySilhouettes.SEE_THROUGH_LAYER - 1)) \
			& ~(1 << (XRaySilhouettes.CAPTURE_LAYER - 1))
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.WHITE
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	camera.environment = environment
	viewport.add_child(camera)
	add_child(viewport)
	camera.current = true
	var material := ShaderMaterial.new()
	material.shader = DEPTH_SHADER
	material.render_priority = 127
	# Parked far away until the eye first renders, so no camera ever
	# matches it by accident.
	material.set_shader_parameter("eye", Vector3(1e9, 1e9, 1e9))
	var quad := _full_screen_quad(material)
	add_child(quad)
	return {
		unit = null, viewport = viewport, camera = camera, material = material,
		quad = quad, rendered = false, rendered_at = -INF, pose = Transform3D(),
		view = Projection(), projection = Projection(), forward = Vector3.FORWARD,
		range = 0.0, half_cos = 1.0, dark_vision = false,
		body_position = Vector3(1e9, 1e9, 1e9), body_forward = Vector3.FORWARD,
	}


## A layer of cloud stand-in cubes: unshaded boxes that write depth, seen
## from inside too (an NPC standing in fog sees nothing, as
## SurfaceManager.blocks_sight has it).
func _stand_in_layer(layer: int) -> MultiMeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3.ONE * CloudGrid.CELL
	box.material = _stand_in_material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.layers = layer
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	instance.visible = false
	add_child(instance)
	return instance


func _fill_stand_ins(instance: MultiMeshInstance3D, centres: Array[Vector3]) -> void:
	var multimesh := instance.multimesh
	multimesh.instance_count = centres.size()
	for i in centres.size():
		multimesh.set_instance_transform(i, Transform3D(Basis(), centres[i]))


func _full_screen_quad(material: ShaderMaterial) -> MeshInstance3D:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2, 2)
	var quad := MeshInstance3D.new()
	quad.mesh = mesh
	quad.material_override = material
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.extra_cull_margin = 16384.0
	quad.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	return quad
