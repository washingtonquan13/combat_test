class_name Corpse
extends Node3D
## What a dead unit leaves where it fell: its body, collapsed, and anything
## it dropped, looted off the body itself. Owned by the unit system (see
## docs/systems/unit.md); UnitCombat._die leaves one for every real death,
## UnitDeath.expire (a summon running out) does not.
##
## THE BODY MOVES HERE. The Unit is freed soon after it dies (UnitDeath,
## death_cleanup_delay), and its CharacterModel would go with it, so the
## body is reparented to this node, which stays until the area is unloaded.
## Nothing on it collides with anything: units walk through a corpse, and
## the navigation grid never knew about it.
##
## HOW IT FALLS. A body whose CharacterModel declares a RagdollProfile goes
## limp: one rigid body per profile part, jointed to its parent part, and
## every physics frame the bones are posed from those bodies. Godot's own
## PhysicalBone3D is not used because the rigs are not all at scale 1
## (a body is worn at its unit's size, and imported rigs carry their own
## scale), which it does not handle; driving the bones by hand from plain
## RigidBody3Ds works at any scale. When everything has come to rest, the
## bodies are freed and the pose simply stays: a settled corpse costs
## nothing per frame. A body with no profile plays its death clip instead,
## and lies however the clip leaves it.
##
## The parts collide with the world only - never with units, which would
## leave a body propped on a neighbour who then walks away - and not with
## each other (their joints keep them apart well enough at this size).
##
## LOOT. Drops are rolled at death (UnitDefinition.level, max_drops,
## drop_chance; party members and owned demons drop nothing) into a
## StashComponent on the corpse, and the corpse offers LootInteraction like
## a chest does. Its click target is an Area3D on PICK_LAYER over where the
## body came to rest, found by GroundClickTarget._corpse_under_mouse; it is
## built once the body settles. A body always has the stash, dropped
## anything or not: it opens like a crate, in the world and in the bag,
## and things can be put in it. Only loose remains (no body) go once
## emptied.
##
## SAVED WITH THE AREA. A corpse is spawned, so the walk over persistent
## nodes never meets it; like GroundItem, the area keeps its corpses as one
## list (records / restore) under STATE_ID. A record holds where it lies,
## what its body is rebuilt from (the unit's scene and definition, what it
## wore), every bone's pose, and its stash. On a load the body is made
## again, dressed, and laid in that pose with no physics. Not rebuilt: what
## it held in its hands, and a body whose definition was made at runtime
## (a created character) when its scene has none of its own. A corpse
## saved while still falling goes on falling from the pose of that moment.
##
## GOING LIMP AGAIN. fall_again() drops a lying corpse through the ragdoll
## once more from the pose it has, so it lands on the ground that is there
## now. For a corpse put down or thrown somewhere new (decided 2026-12-08;
## nothing carries a corpse yet). A reload never does this to a settled
## corpse: its saved pose is put back as it was.
##
## THROWN. A corpse with a body is a thing in the world like a crate: it
## is clicked whether or not it holds anything, and offers Throw
## (ThrowInteraction, ThrowAbility's numbers at weight_lb). fly_to()
## carries it along the same arc a thrown prop takes, stiff in the pose it
## lay in, and where it lands it goes limp again (fall_again). Its weight
## is the body's as it died (Unit.body_weight_lb: its definition's, scaled
## by any change of size) plus what it holds.

## The layer a lootable corpse's click area is on. Free of everything else:
## the world and units are 1, a unit's pick area is 1 << 19.
const PICK_LAYER: int = 1 << 20
## The layer the falling parts are on; nothing looks for it.
const BODY_LAYER: int = 1 << 21
## What the falling parts land on.
const WORLD_MASK: int = 1

const LOOT: InteractionOption = preload("res://data/interactions/loot.tres")
const STASH_SCENE: PackedScene = preload("res://systems/inventory_system/stash_component.tscn")

## A body has come to rest when every part is slower than this (m/s, and
## rad/s for turning) for SETTLE_SECONDS, but not before MIN_FALL_SECONDS;
## it is called at rest after MAX_FALL_SECONDS whatever it is doing.
const SETTLE_SPEED: float = 0.08
const SETTLE_SECONDS: float = 0.4
const MIN_FALL_SECONDS: float = 0.5
const MAX_FALL_SECONDS: float = 5.0
## The push the torso gets as the unit dies: back, away from where it faced.
const FALL_PUSH: float = 1.2
## Dying by a drop (ledge_push): a body within LEDGE_REACH metres of ground
## at least LEDGE_DROP metres lower is sent toward it at LEDGE_PUSH m/s
## instead of falling back. First values, tuned by feel. Set ledge_falls
## false to turn the whole thing off.
static var ledge_falls: bool = true
const LEDGE_REACH: float = 1.5
const LEDGE_DROP: float = 2.0
const LEDGE_PUSH: float = 4.0
const LEDGE_DIRECTIONS: int = 16
## How many places along each direction are looked at.
const LEDGE_STEPS: int = 3
## How far below the body a landing is looked for, metres.
const LEDGE_DEPTH: float = 40.0
## The landing has to be within this of ground a unit can stand on, so the
## body and its loot do not end up out of reach.
const LEDGE_LANDING_SLACK: float = 1.0
## A body with no ragdoll is clickable once its death clip has had time.
const CLIP_SETTLE_SECONDS: float = 2.0
## The click area: the resting body's bounds, this much wider each way,
## and never smaller than PICK_MIN.
const PICK_MARGIN: float = 0.15
const PICK_MIN: Vector3 = Vector3(0.6, 0.3, 0.6)

const PART_LINEAR_DAMP: float = 0.2
const PART_ANGULAR_DAMP: float = 2.0
const PART_FRICTION: float = 0.9

## The AreaState entity id an area's corpses are stored under.
const STATE_ID: StringName = &"corpses"
## Loaded on use, as GroundItem does: the option names this script.
const THROW_PATH: String = "res://data/interactions/throw.tres"
## How fast a thrown body is still going along the ground as it lands, m/s.

## A thrown corpse has come down (fly_to).
signal landed

## Who this was, for the stash title.
var display_name: String = ""
var interactions: Array[InteractionOption] = []
## The body alone, lb.
var body_weight_lb: float = 0.0
## The Size Modifier the unit had: how big a body this is (Carried).
var size_modifier: int = 0
## The body and everything on it, lb: what a throw of it goes by.
var weight_lb: float:
	get = _total_weight
## In the air, thrown (fly_to). Nothing can be done with it until it lands.
var in_flight: bool = false
var _landing: Vector3 = Vector3.ZERO

var _body: Node3D = null
var _skeleton: Skeleton3D = null
var _parts: Array[_Part] = []
var _joints: Array[Joint3D] = []
var _falling: float = 0.0
var _still: float = 0.0
var _pick: Area3D = null

## What the body is made from again after a load: the unit's scene, its
## definition, and the Wearables it had on (resource paths).
var _unit_scene: String = ""
var _definition: String = ""
var _wearing: Array = []
## A record restore() handed over, built into a body once in the tree.
var _pending: Dictionary = {}


## One falling piece: the rigid body standing in for a bone, and where the
## bone sits in that body's frame.
class _Part:
	var bone: int = -1
	var rigid: RigidBody3D = null
	var offset: Transform3D = Transform3D.IDENTITY
	var depth: int = 0


## Leaves unit's corpse where it fell, holding what it dropped. Waits for a
## scene showing the unit on a stand-in to end first: the body under it is
## hidden and the scene is still using the unit.
static func leave(unit: Unit) -> void:
	var stand: StandIn = StandIn.of(unit)
	if stand:
		stand.tree_exited.connect(func() -> void:
			if is_instance_valid(unit) and unit.is_inside_tree() and not unit.is_queued_for_deletion():
				_leave_now(unit), CONNECT_ONE_SHOT)
		return
	_leave_now(unit)


func _init() -> void:
	add_to_group(InteractableHighlight.GROUP)


## The lootable corpse a pick area belongs to, or null for anything else.
static func from_pick_area(area: Object) -> Corpse:
	var node := area as Node
	return node.get_parent() as Corpse if node else null


## Same shape as InteractableProp.get_interactions.
func get_interactions(actor: Unit) -> Array[InteractionOption]:
	var result: Array[InteractionOption] = []
	if in_flight:
		return result
	for option in interactions + [load(THROW_PATH), load(GroundItem.PICK_UP_PATH)]:
		if option.is_available(actor, self):
			result.append(option)
	return result


## Whether there is a body here at all (a unit with none leaves only what
## it dropped).
func has_body() -> bool:
	return is_instance_valid(_body)


## What a body of strength st weighs, lb, when its definition does not
## say: GURPS's rule of thumb for a creature, ST = 2 x the cube root of
## its weight.
static func body_weight_for(st: float) -> float:
	return pow(maxf(st, 1.0) * 0.5, 3.0)


func _total_weight() -> float:
	var total: float = body_weight_lb
	var stash := _stash()
	if stash:
		for item in stash.inventory.get_container().items():
			total += ThrowAbility.weight_of(item) * item.count
	return total


## Dragged over the ground like a MovableProp (PropDrag), by a
## MovableProp's rules at the body's weight: no more than MAX_LIFT_BL x
## Basic Lift, and both the body and where it is set down within the
## mover's throwing distance for that weight. Why mover can't; "" when
## they can.
func refusal_for(mover: Unit) -> String:
	if mover == null:
		return "No one to move it"
	if in_flight or not _parts.is_empty():
		return "Still in the air"
	if weight_lb > mover.basic_lift() * MovableProp.MAX_LIFT_BL:
		return "Too heavy to lift"
	if not in_reach(mover, global_position):
		return "Too far away"
	return ""


func in_reach(mover: Unit, point: Vector3) -> bool:
	if not is_instance_valid(mover):
		return false
	var gap: Vector3 = point - mover.global_position
	return Vector2(gap.x, gap.z).length() <= MovableProp.throw_distance(
		mover.get_stat_unhalved(StatIds.ST), mover.basic_lift(), weight_lb)


## Lying on point, turned to basis (its own rotation if none). Its origin
## is already the middle of the body at its lowest (_settle).
func resting_transform(point: Vector3, basis = null) -> Transform3D:
	return Transform3D(basis if basis is Basis else global_basis, point)


## Its rotation turned yaw radians about the vertical.
func turned_basis(yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw) * global_basis


## Nothing solid: it fits wherever it can be reached.
func shapes() -> Array[CollisionShape3D]:
	return []


## What PropDrag shows under the cursor: the body as it lies, about this
## corpse's own origin. Null when there is no body.
func drag_ghost() -> Node3D:
	var lying: Node3D = Corpse.make_visual(carry_record()) if has_body() else null
	if lying:
		lying.transform = Transform3D.IDENTITY
	return lying


## Throws it to come down on point, limp from the moment it leaves: the
## ragdoll is let go at the velocity a thrown prop gets
## (MovableProp.launch_velocity), turning toward basis if one is given,
## and nothing slows it until a part first touches something
## (_touch_down), which emits landed. A body with no ragdoll is carried
## along the same curve stiff as it lay.
func fly_to(point: Vector3, basis = null) -> void:
	if in_flight or not is_inside_tree() or not _parts.is_empty():
		return
	if is_instance_valid(_pick):
		_pick.queue_free()
	_pick = null
	var start: Vector3 = global_position
	var to_turn: Basis = basis if basis is Basis else global_basis
	_landing = point
	in_flight = true
	if fall_again(Vector3.ZERO, true):
		# Aimed from the middle of the body as it lies, not the corpse's
		# own origin, which may be off to one side of it.
		var middle := Vector3.ZERO
		for made in _parts:
			middle += made.rigid.global_position
		middle /= _parts.size()
		var to := Vector3(point.x, point.y + middle.y - start.y, point.z)
		var spin: Vector3 = MovableProp.turn_rate(global_basis, to_turn, MovableProp.launch_time(middle, to))
		var push: Vector3 = MovableProp.launch_velocity(middle, to) + MovableProp.step_lift()
		for made in _parts:
			made.rigid.linear_velocity = push + spin.cross(made.rigid.global_position - middle)
			made.rigid.angular_velocity = spin
		return
	var seconds: float = MovableProp.launch_time(start, point)
	var velocity: Vector3 = MovableProp.launch_velocity(start, point)
	var from_turn: Quaternion = global_basis.get_rotation_quaternion()
	var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_method(func(t: float) -> void:
		global_transform = Transform3D(Basis(from_turn.slerp(to_turn.get_rotation_quaternion(), t)),
				MovableProp.launch_point(start, velocity, t * seconds)),
		0.0, 1.0, seconds)
	tween.tween_callback(func() -> void:
		in_flight = false
		global_transform = Transform3D(to_turn, point)
		_make_pickable(_rest_points())
		landed.emit())


## A thrown body's first touch: it is slowed like any falling body from
## here on.
func _touch_down() -> void:
	in_flight = false
	for made in _parts:
		made.rigid.linear_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		made.rigid.angular_damp_mode = RigidBody3D.DAMP_MODE_COMBINE
		made.rigid.linear_damp = PART_LINEAR_DAMP
		made.rigid.angular_damp = PART_ANGULAR_DAMP
		made.rigid.contact_monitor = false
	landed.emit()


## What unit drops: UnitDefinition.max_drops rolls at its level, each
## coming up drop_chance of the time. Party members and owned demons drop
## nothing.
static func roll_drops(unit: Unit) -> Array[ItemInstance]:
	var drops: Array[ItemInstance] = []
	var definition: UnitDefinition = unit.definition
	if not definition or unit.owned_demon or PartyManager.is_member(unit):
		return drops
	var rng := RandomNumberGenerator.new()
	for i in definition.max_drops:
		if rng.randf() < definition.drop_chance:
			var item := LootRoller.roll(definition.level, rng)
			if item:
				drops.append(item)
	return drops


static func _leave_now(unit: Unit) -> void:
	var body := unit.get_node_or_null(NodePath(StandIn.BODY_NAME)) as Node3D
	var drops: Array[ItemInstance] = roll_drops(unit)
	if body == null and drops.is_empty():
		return
	var corpse := Corpse.new()
	corpse.name = "Corpse"
	corpse.display_name = unit.get_display_name()
	unit.get_parent().add_child(corpse)
	corpse.global_position = unit.global_position
	corpse._remember_source(unit)
	if body:
		corpse._take_body(unit, body)
	# A body opens like a crate whether or not it dropped anything.
	if body or not drops.is_empty():
		corpse._hold(drops)
	if body == null:
		corpse._make_pickable()
		return
	var profile: RagdollProfile = (body as CharacterModel).ragdoll if body is CharacterModel else null
	if profile == null or not corpse._fall(profile, unit.visual_forward()):
		# The death clip plays on and holds its last frame (the body's own
		# AnimationTree advances itself); click it once it has lain down.
		corpse.get_tree().create_timer(CLIP_SETTLE_SECONDS).timeout.connect(corpse._make_pickable)


func _take_body(unit: Unit, body: Node3D) -> void:
	_body = body
	body.reparent(self, true)
	# A unit caught in an aimed area as it died would keep its outline lit.
	UnitOutline.clear(body)
	# Held weapons and anything else solid on the body: a corpse blocks
	# nothing and is clicked through its own area.
	for solid: CollisionObject3D in body.find_children("*", "CollisionObject3D", true, false):
		solid.collision_layer = 0
		solid.collision_mask = 0
	if body is CharacterModel:
		(body as CharacterModel).stop_gazing(0.0)
	# What is still telling the body what to do. The unit is going.
	var animator: Node = unit.animator()
	if animator:
		animator.set_process(false)
		animator.set_physics_process(false)


func _hold(drops: Array[ItemInstance]) -> void:
	var stash := _add_stash()
	for item in drops:
		stash.put(item)


func _add_stash() -> StashComponent:
	var stash: StashComponent = STASH_SCENE.instantiate()
	stash.name = "Stash"
	add_child(stash)
	stash.display_name = "Remains of %s" % display_name
	interactions = [LOOT]
	StashManager.stash_closed.connect(_on_stash_closed)
	return stash


func _remember_source(unit: Unit) -> void:
	_unit_scene = unit.scene_file_path
	_definition = unit.definition.resource_path if unit.definition else ""
	body_weight_lb = unit.body_weight_lb()
	size_modifier = floori(unit.get_stat(StatIds.SM))
	for slot: EquipSlot.Slot in EquipSlot.Slot.values():
		var item: ItemInstance = unit.get_equipped_item(slot)
		var gear := item.definition as GearItem if item else null
		if gear and gear.wearable and gear.wearable.resource_path != "":
			_wearing.append(gear.wearable.resource_path)


## Every corpse in world as a list a save can hold.
static func records(world: Node) -> Array:
	var list: Array = []
	_collect(world, world, list)
	return list


static func _collect(node: Node, world: Node, list: Array) -> void:
	for child in node.get_children():
		if child is Corpse:
			if not child.is_queued_for_deletion():
				list.append((child as Corpse)._record(world))
		else:
			_collect(child, world, list)


## Puts records() back into a world just built. Each body is made when its
## corpse enters the tree with the world.
static func restore(world: Node, list: Array) -> void:
	for entry in list:
		if entry is Dictionary and entry.get("at") is Transform3D:
			from_record(world, entry)


## One corpse from its record, added to world.
static func from_record(world: Node, entry: Dictionary) -> Corpse:
	var corpse := Corpse.new()
	corpse.name = "Corpse"
	corpse._pending = entry
	corpse.transform = entry["at"]
	world.add_child(corpse)
	return corpse


## The body in `entry` to look at, dressed and lying as recorded: nothing
## to loot, nothing solid, nothing a save sees. Null when it has no body.
## It is dressed and posed once it is in the tree, as a restored corpse is.
static func make_visual(entry: Dictionary) -> Node3D:
	if not (entry.get("body") is Transform3D):
		return null
	var maker := Corpse.new()
	maker._unit_scene = String(entry.get("scene", ""))
	maker._definition = String(entry.get("definition", ""))
	maker._wearing = (entry.get("wearing", []) as Array).duplicate()
	var body: CharacterModel = maker._make_body()
	if body == null:
		maker.free()
		return null
	var root := Node3D.new()
	root.name = "BodyVisual"
	var lying: Transform3D = entry.get("at", Transform3D.IDENTITY)
	root.basis = lying.basis
	body.name = StandIn.BODY_NAME
	root.add_child(body)
	body.transform = entry["body"]
	root.ready.connect(func() -> void:
		maker._dress(body)
		maker._lay_out(body, entry.get("pose", {}))
		maker.free(), CONNECT_ONE_SHOT)
	return root


## Its record as a thing carried in a bag: lying as it lies now, at rest.
func carry_record() -> Dictionary:
	var entry: Dictionary = _record(get_parent()).duplicate(true)
	entry.erase("falling")
	return entry


func _record(world: Node) -> Dictionary:
	if not _pending.is_empty():
		return _pending
	var lying: Transform3D = global_transform
	if in_flight:
		# Saved in the air, it is where it will land.
		lying.origin = _landing
	if world is Node3D:
		lying = (world as Node3D).global_transform.affine_inverse() * lying
	var entry := {
		"name": display_name,
		"at": lying,
		"scene": _unit_scene,
		"definition": _definition,
		"wearing": _wearing.duplicate(),
		"weight": body_weight_lb,
		"sm": size_modifier,
	}
	if is_instance_valid(_body):
		entry["body"] = _body.transform
		entry["pose"] = _pose_record()
		if not _parts.is_empty():
			entry["falling"] = true
	var stash := _stash()
	if stash:
		entry["stash"] = stash.save_state()
	return entry


## Each skeleton of the body, by its path from the body: every bone that
## is off its rest, as [position, rotation].
func _pose_record() -> Dictionary:
	var pose := {}
	for skeleton: Skeleton3D in _body.find_children("*", "Skeleton3D", true, false):
		var bones := {}
		for bone in skeleton.get_bone_count():
			var rest: Transform3D = skeleton.get_bone_rest(bone)
			var at: Vector3 = skeleton.get_bone_pose_position(bone)
			var turn: Quaternion = skeleton.get_bone_pose_rotation(bone)
			if not at.is_equal_approx(rest.origin) or not turn.is_equal_approx(rest.basis.get_rotation_quaternion()):
				bones[skeleton.get_bone_name(bone)] = [at, turn]
		pose[String(_body.get_path_to(skeleton))] = bones
	return pose


func _rebuild(entry: Dictionary) -> void:
	display_name = String(entry.get("name", ""))
	_unit_scene = String(entry.get("scene", ""))
	_definition = String(entry.get("definition", ""))
	_wearing = (entry.get("wearing", []) as Array).duplicate()
	body_weight_lb = float(entry.get("weight", 0.0))
	size_modifier = int(entry.get("sm", 0))
	var body: CharacterModel = _make_body() if entry.get("body") is Transform3D else null
	if body:
		_body = body
		body.name = StandIn.BODY_NAME
		add_child(body)
		body.transform = entry["body"]
		_dress(body)
		_lay_out(body, entry.get("pose", {}))
	var state: Variant = entry.get("stash")
	if state is Dictionary:
		_add_stash().load_state(state)
	elif body:
		# Saved before every body had one.
		_add_stash()
	if body and entry.get("falling", false):
		# Deferred: the world is still being built, and the parts must
		# not collide with units that are not in it yet.
		fall_again.call_deferred()
	elif body or state is Dictionary:
		_make_pickable(_rest_points())
	else:
		queue_free()


## The body the unit had: its definition's look, else its model_scene, else
## the one its own scene was authored with (Unit._enter_tree's order).
func _make_body() -> CharacterModel:
	var definition: UnitDefinition = null
	if _definition != "" and ResourceLoader.exists(_definition):
		definition = load(_definition) as UnitDefinition
	var body: CharacterModel = definition.look.make_body() if definition and definition.look else null
	if body == null and definition and definition.model_scene:
		var made: Node = definition.model_scene.instantiate()
		body = made as CharacterModel
		if body == null:
			made.free()
	if body == null and _unit_scene != "" and ResourceLoader.exists(_unit_scene):
		# Never in the tree, so nothing of the unit runs.
		var unit: Node = (load(_unit_scene) as PackedScene).instantiate()
		body = unit.get_node_or_null(NodePath(StandIn.BODY_NAME)) as CharacterModel
		if body:
			unit.remove_child(body)
		unit.free()
	return body


func _dress(body: CharacterModel) -> void:
	var items: Array[Wearable] = []
	for path in _wearing:
		var item := load(path) as Wearable if ResourceLoader.exists(path) else null
		if item:
			items.append(item)
	for child in body.get_children():
		if child is CCLook and not items.is_empty():
			(child as CCLook).wear(items)


## Leaves body as a settled corpse's is: nothing animating it, nothing
## solid, its bones as recorded.
func _lay_out(body: CharacterModel, pose: Dictionary) -> void:
	for mixer: AnimationMixer in body.find_children("*", "AnimationMixer", true, false):
		mixer.active = false
	for solid: CollisionObject3D in body.find_children("*", "CollisionObject3D", true, false):
		solid.collision_layer = 0
		solid.collision_mask = 0
	body.stop_gazing(0.0)
	if is_instance_valid(body.highlight_mesh):
		body.highlight_mesh.visible = false
	Unit.wear_render_layer(body)
	for skeleton: Skeleton3D in body.find_children("*", "Skeleton3D", true, false):
		for modifier: SkeletonModifier3D in skeleton.find_children("*", "SkeletonModifier3D", true, false):
			modifier.active = false
		var bones: Variant = pose.get(String(body.get_path_to(skeleton)))
		if not (bones is Dictionary):
			continue
		skeleton.reset_bone_poses()
		for bone_name in bones:
			var bone: int = skeleton.find_bone(bone_name)
			var value: Variant = bones[bone_name]
			if bone == -1 or not (value is Array) or value.size() != 2:
				continue
			skeleton.set_bone_pose_position(bone, value[0])
			skeleton.set_bone_pose_rotation(bone, value[1])


## Where the ragdoll's parts would lie on the body as it is posed now, for
## the click area. Empty for a body with no profile.
func _rest_points() -> PackedVector3Array:
	var points: PackedVector3Array = []
	var profile: RagdollProfile = (_body as CharacterModel).ragdoll if _body is CharacterModel else null
	if profile == null:
		return points
	_skeleton = _skeleton_for(profile)
	if _skeleton == null:
		return points
	for part in profile.parts:
		var bone: int = _skeleton.find_bone(part.bone)
		if bone != -1:
			points.append(_bone_world(bone).origin)
	return points


func _stash() -> StashComponent:
	return StashComponent.find_on(self)


## Builds the ragdoll and lets go. False when the body has no skeleton
## carrying the profile's bones, which leaves it to its death clip.
func _fall(profile: RagdollProfile, facing: Vector3) -> bool:
	_skeleton = _skeleton_for(profile)
	if _skeleton == null:
		return false
	for mixer: AnimationMixer in _body.find_children("*", "AnimationMixer", true, false):
		mixer.active = false
	for modifier: SkeletonModifier3D in _skeleton.find_children("*", "SkeletonModifier3D", true, false):
		modifier.active = false

	var by_bone: Dictionary = {}
	for part in profile.parts:
		var made := _make_part(part)
		if made:
			by_bone[made.bone] = made
			_parts.append(made)
	if _parts.is_empty():
		return false
	_parts.sort_custom(func(a: _Part, b: _Part) -> bool: return a.depth < b.depth)

	var live: Array[Node] = get_tree().get_nodes_in_group("units")
	for made in _parts:
		for unit in live:
			if unit is PhysicsBody3D:
				made.rigid.add_collision_exception_with(unit)
	for part in profile.parts:
		var bone: int = _skeleton.find_bone(part.bone)
		if not by_bone.has(bone):
			continue
		var parent_part: _Part = _parent_part(bone, by_bone)
		if parent_part:
			_join(parent_part, by_bone[bone], part)

	var push := Vector3(-facing.x, 0.0, -facing.z)
	var over: Vector3 = ledge_push(self, global_position, push) if facing != Vector3.ZERO else Vector3.ZERO
	if over != Vector3.ZERO:
		for made in _parts:
			made.rigid.linear_velocity = over * LEDGE_PUSH
	elif push.length() > 0.001:
		_parts[0].rigid.apply_central_impulse(push.normalized() * FALL_PUSH * _parts[0].rigid.mass)
	set_physics_process(true)
	return true


## The level direction a body dying at `feet` is sent in to go over a drop,
## or zero when there is none by it (or ledge_falls is off). A drop counts
## when, LEDGE_REACH away, the ground is LEDGE_DROP or more lower, nothing
## stands in the way at knee and chest height, and the landing is by ground
## a unit can stand on. Of several, the nearest drop, then the one nearest
## `prefer` (the way the body falls anyway).
static func ledge_push(in_world: Node3D, feet: Vector3, prefer: Vector3 = Vector3.ZERO) -> Vector3:
	if not ledge_falls or not in_world.is_inside_tree():
		return Vector3.ZERO
	var space: PhysicsDirectSpaceState3D = in_world.get_world_3d().direct_space_state
	var best: Vector3 = Vector3.ZERO
	var best_score: float = -INF
	for i in LEDGE_DIRECTIONS:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / LEDGE_DIRECTIONS)
		var score: float = 0.0
		for step in range(1, LEDGE_STEPS + 1):
			var out: Vector3 = feet + dir * (LEDGE_REACH * step / LEDGE_STEPS)
			if _hit(space, feet + Vector3.UP * 0.4, out + Vector3.UP * 0.4) 					or _hit(space, feet + Vector3.UP * 1.2, out + Vector3.UP * 1.2):
				break
			var ground = _hit(space, out + Vector3.UP * 0.4, out + Vector3.DOWN * LEDGE_DEPTH)
			if ground == null:
				break
			if ground.y > feet.y - LEDGE_DROP:
				continue
			var stand: Dictionary = NavigationGrid.nearest_valid_point(in_world.get_tree(), ground, 0.3, false, null)
			if stand.found and (stand.point as Vector3).distance_to(ground) <= LEDGE_LANDING_SLACK:
				score = LEDGE_STEPS + 1 - step
			break
		if score == 0.0:
			continue
		if prefer.length() > 0.001:
			score += 0.5 * dir.dot(prefer.normalized())
		if score > best_score:
			best_score = score
			best = dir
	return best


## Where a ray from `from` to `to` first meets the world, or null.
static func _hit(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3):
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	var result: Dictionary = space.intersect_ray(query)
	return result.position if result else null


## Lets a lying corpse fall again from the pose it is in, pushed by push
## (a velocity for the whole body, m/s). `thrown`: nothing slows a part,
## and each reports what it touches, until _touch_down. False for a body
## with no ragdoll, which stays as it is.
func fall_again(push: Vector3 = Vector3.ZERO, thrown: bool = false) -> bool:
	var profile: RagdollProfile = (_body as CharacterModel).ragdoll if _body is CharacterModel else null
	if profile == null or not is_inside_tree() or not _parts.is_empty():
		return false
	if is_instance_valid(_pick):
		_pick.queue_free()
	_pick = null
	_falling = 0.0
	_still = 0.0
	if not _fall(profile, Vector3.ZERO):
		_make_pickable()
		return false
	for made in _parts:
		made.rigid.linear_velocity = push
		if thrown:
			made.rigid.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
			made.rigid.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
			made.rigid.linear_damp = 0.0
			made.rigid.angular_damp = 0.0
			made.rigid.contact_monitor = true
			made.rigid.max_contacts_reported = 1
	return true


func _skeleton_for(profile: RagdollProfile) -> Skeleton3D:
	if profile.parts.is_empty():
		return null
	for skeleton: Skeleton3D in _body.find_children("*", "Skeleton3D", true, false):
		if skeleton.find_bone(profile.parts[0].bone) != -1:
			return skeleton
	return null


func _bone_world(bone: int) -> Transform3D:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(bone)


func _make_part(part: RagdollPart) -> _Part:
	var bone: int = _skeleton.find_bone(part.bone)
	if bone == -1:
		return null
	var bone_xf: Transform3D = _bone_world(bone)
	var scale: float = _skeleton.global_basis.get_scale().x
	var tip: int = _skeleton.find_bone(part.tip) if part.tip != &"" else -1
	var tip_b: int = _skeleton.find_bone(part.tip_b) if part.tip_b != &"" else -1

	var shape: Shape3D
	var frame: Transform3D
	if tip != -1:
		var from: Vector3 = _bone_world(tip).origin if tip_b != -1 else bone_xf.origin
		var to: Vector3 = _bone_world(tip_b).origin if tip_b != -1 else _bone_world(tip).origin
		var length: float = maxf(from.distance_to(to), 0.01)
		var capsule := CapsuleShape3D.new()
		capsule.radius = length * part.radius_ratio
		capsule.height = length + capsule.radius * 2.0
		shape = capsule
		frame = Transform3D(_basis_along(to - from, bone_xf.basis), (from + to) * 0.5)
	else:
		var sphere := SphereShape3D.new()
		sphere.radius = part.sphere_radius * scale
		shape = sphere
		var up: Vector3 = bone_xf.basis.y.normalized()
		frame = Transform3D(bone_xf.basis.orthonormalized(), bone_xf.origin + up * sphere.radius)

	var rigid := RigidBody3D.new()
	rigid.name = "Part" + String(part.bone)
	rigid.collision_layer = BODY_LAYER
	rigid.collision_mask = WORLD_MASK
	rigid.mass = part.mass
	rigid.linear_damp = PART_LINEAR_DAMP
	rigid.angular_damp = PART_ANGULAR_DAMP
	rigid.continuous_cd = true
	var material := PhysicsMaterial.new()
	material.friction = PART_FRICTION
	rigid.physics_material_override = material
	var collider := CollisionShape3D.new()
	collider.shape = shape
	rigid.add_child(collider)
	add_child(rigid)
	rigid.global_transform = frame

	var made := _Part.new()
	made.bone = bone
	made.rigid = rigid
	made.offset = frame.affine_inverse() * bone_xf
	var walk: int = bone
	while walk != -1:
		made.depth += 1
		walk = _skeleton.get_bone_parent(walk)
	return made


## An orthonormal basis whose Y runs along `along`, turned to match
## `hint`'s X as near as it can, so a part starts out facing its bone.
static func _basis_along(along: Vector3, hint: Basis) -> Basis:
	var y: Vector3 = along.normalized()
	var x: Vector3 = hint.x - y * y.dot(hint.x)
	if x.length() < 0.001:
		x = y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


func _parent_part(bone: int, by_bone: Dictionary) -> _Part:
	var walk: int = _skeleton.get_bone_parent(bone)
	while walk != -1:
		if by_bone.has(walk):
			return by_bone[walk]
		walk = _skeleton.get_bone_parent(walk)
	return null


## A cone at the child bone's origin, its X (the twist axis) along the
## child part's length.
func _join(parent: _Part, child: _Part, part: RagdollPart) -> void:
	var at: Vector3 = _bone_world(child.bone).origin
	var along: Vector3 = child.rigid.global_basis.y
	var x: Vector3 = along.normalized()
	var y: Vector3 = x.cross(Vector3.UP if absf(x.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD).normalized()
	var joint := ConeTwistJoint3D.new()
	joint.name = "Joint" + String(part.bone)
	add_child(joint)
	joint.global_transform = Transform3D(Basis(x, y, x.cross(y)), at)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(part.swing_degrees))
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(part.twist_degrees))
	joint.node_a = joint.get_path_to(parent.rigid)
	joint.node_b = joint.get_path_to(child.rigid)
	_joints.append(joint)


func _ready() -> void:
	set_physics_process(false)
	if not _pending.is_empty():
		var entry: Dictionary = _pending
		_pending = {}
		_rebuild(entry)


func _physics_process(delta: float) -> void:
	if _parts.is_empty() or not is_instance_valid(_skeleton):
		set_physics_process(false)
		return
	_pose_from_parts()
	_falling += delta
	if in_flight:
		# Thrown: its touches count once it has left the ground it lay on.
		if _falling >= MovableProp.LAUNCH_GRACE:
			for made in _parts:
				if made.rigid.get_contact_count() > 0:
					_touch_down()
					break
		if in_flight and _falling < MAX_FALL_SECONDS:
			return
	var resting := true
	for made in _parts:
		if made.rigid.linear_velocity.length() > SETTLE_SPEED or made.rigid.angular_velocity.length() > SETTLE_SPEED * 4.0:
			resting = false
			break
	_still = _still + delta if resting else 0.0
	if (_falling >= MIN_FALL_SECONDS and _still >= SETTLE_SECONDS) or _falling >= MAX_FALL_SECONDS:
		_settle()


## Poses each part's bone from its rigid body, parents first, so each
## bone's local pose is taken against its parent's new one. Bones with no
## part keep their local pose and ride along.
func _pose_from_parts() -> void:
	var to_skeleton: Transform3D = _skeleton.global_transform.affine_inverse()
	for made in _parts:
		var wanted: Transform3D = to_skeleton * made.rigid.global_transform * made.offset
		var parent: int = _skeleton.get_bone_parent(made.bone)
		var local: Transform3D = wanted if parent == -1 else _skeleton.get_bone_global_pose(parent).affine_inverse() * wanted
		_skeleton.set_bone_pose_position(made.bone, local.origin)
		_skeleton.set_bone_pose_rotation(made.bone, local.basis.get_rotation_quaternion())


## Frees the physics and keeps the pose. The corpse's own origin moves to
## the middle of the body (what InteractionOption.in_reach measures to),
## the body staying where it lies.
func _settle() -> void:
	set_physics_process(false)
	if in_flight:
		# Thrown and never touched anything in MAX_FALL_SECONDS.
		in_flight = false
		landed.emit.call_deferred()
	_pose_from_parts()
	var points: PackedVector3Array = []
	for made in _parts:
		points.append(made.rigid.global_position)
	for joint in _joints:
		joint.queue_free()
	for made in _parts:
		made.rigid.queue_free()
	_joints.clear()
	_parts.clear()
	var centre := Vector3.ZERO
	for p in points:
		centre += p
	centre /= maxf(points.size(), 1)
	var lowest: float = INF
	for p in points:
		lowest = minf(lowest, p.y)
	var body_xf: Transform3D = _body.global_transform
	global_position = Vector3(centre.x, lowest, centre.z)
	_body.global_transform = body_xf
	_make_pickable(points)


## The click area over the body: round its rest points when it fell as a
## ragdoll, round its meshes otherwise.
func _make_pickable(points: PackedVector3Array = []) -> void:
	if not is_inside_tree() or is_instance_valid(_pick) or in_flight or (_stash() == null and not has_body()):
		return
	var box := AABB(Vector3.ZERO, Vector3.ZERO)
	if not points.is_empty():
		box = AABB(to_local(points[0]), Vector3.ZERO)
		for p in points:
			box = box.expand(to_local(p))
	elif _body:
		var first := true
		for mesh: VisualInstance3D in _body.find_children("*", "VisualInstance3D", true, false):
			if not mesh.visible:
				continue
			var local: AABB = (global_transform.affine_inverse() * mesh.global_transform) * mesh.get_aabb()
			box = local if first else box.merge(local)
			first = false
	box = box.grow(PICK_MARGIN)
	var size := Vector3(maxf(box.size.x, PICK_MIN.x), maxf(box.size.y, PICK_MIN.y), maxf(box.size.z, PICK_MIN.z))
	var area := Area3D.new()
	area.name = "PickArea"
	area.collision_layer = PICK_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = false
	area.input_ray_pickable = false
	var shape := CollisionShape3D.new()
	var cube := BoxShape3D.new()
	cube.size = size
	shape.shape = cube
	shape.position = box.get_center()
	area.add_child(shape)
	add_child(area)
	_pick = area


func _on_stash_closed() -> void:
	var stash := _stash()
	if stash == null or not stash.inventory.get_container().items().is_empty():
		return
	# A body stays something to open, and to put things in; only loose
	# remains go once they are emptied.
	if has_body():
		return
	StashManager.stash_closed.disconnect(_on_stash_closed)
	interactions = []
	stash.queue_free()
	if not has_body():
		queue_free()
