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
## LOOT. The corpse holds what was left in the unit's pockets
## (UnitPockets: rolled by roll_drops when first asked, at death if no
## pickpocket asked first; party members and owned demons carry nothing),
## in a StashComponent, and the corpse offers LootInteraction like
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
## (ThrowInteraction, ThrowAbility's numbers at weight()). fly_to()
## carries it along the same arc a thrown prop takes, stiff in the pose it
## lay in, and where it lands it goes limp again (fall_again). Its weight
## is the body's as it died (Unit.body_weight_lb: its definition's, scaled
## by any change of size) plus what it holds.

## The layer a lootable corpse's click area is on. Free of everything else:
## the world and units are 1, a unit's pick area is 1 << 19.
const PICK_LAYER: int = 1 << 20
## The layer the falling parts are on; nothing looks for it.
const BODY_LAYER: int = 1 << 21
## What the falling parts land on, as it reads in the corpse's space.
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
## The killing blow (Blow, _strike): the share of its speed every part of
## the body gets, and the most the struck part gets on top, m/s.
const BLOW_CARRY: float = 0.6
const BLOW_SNAP: float = 6.0
## A killing blow sends the body over a drop only when the drop lies
## where the blow goes: the least dot product of the two (the blow's own
## direction and the scan step either side of it). Any other way, the
## thrown body is left to physics.
const LEDGE_BLOW_ARC: float = 0.9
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

const PART_LINEAR_DAMP: float = RagdollParts.LINEAR_DAMP
const PART_ANGULAR_DAMP: float = RagdollParts.ANGULAR_DAMP

## The AreaState entity id an area's corpses are stored under.
const STATE_ID: StringName = &"corpses"
## The name of the list in that entry (WorldManager.SPAWNED_KINDS).
const STATE_KEY: String = "corpses"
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
## In the air, thrown (fly_to). Nothing can be done with it until it lands.
var in_flight: bool = false
var _landing: Vector3 = Vector3.ZERO

var _body: Node3D = null
var _skeleton: Skeleton3D = null
var _parts: Array[RagdollParts.Part] = []
var _joints: Array[Joint3D] = []
var _falling: float = 0.0
var _still: float = 0.0
var _pick: Area3D = null

## What the body is made from again after a load: the unit's scene, its
## definition, and the Wearables it had on (resource paths).
var _unit_scene: String = ""
var _definition: String = ""
## Unit.look_seed(): which of a crowd's bodies it had.
var _look_seed: String = ""
## The look it wore (Character.worn_look): chosen for it, or its definition's.
var _look: String = ""
var _facial_hair: String = ""
var _skin_tone: String = "ffffff"
var _hair: String = ""
var _colours: Dictionary = {}
var _wearing: Array = []
## A record restore() handed over, built into a body once in the tree.
var _pending: Dictionary = {}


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
	if in_flight:
		return []
	return InteractionOption.available(interactions + Liftable.verbs(), actor, self)


## What hands can do with it (Liftable): nothing, once the body is gone.
func can_be_thrown(_by: Unit) -> bool:
	return has_body() and not in_flight


func can_be_dragged() -> bool:
	return has_body()


func can_be_bagged() -> bool:
	return has_body() and not in_flight


func as_carried() -> Carried:
	return Carried.of_corpse(self)


func throw_label() -> String:
	return "Body of %s" % display_name if display_name != "" else String(name)


func throw_clearance() -> float:
	return ThrowAbility.CORPSE_CLEAR


## Whether there is a body here at all (a unit with none leaves only what
## it dropped).
func has_body() -> bool:
	return is_instance_valid(_body)


## What a body of strength st weighs, lb, when its definition does not
## say: GURPS's rule of thumb for a creature, ST = 2 x the cube root of
## its weight.
static func body_weight_for(st: float) -> float:
	return pow(maxf(st, 1.0) * 0.5, 3.0)


## The body and everything on it, lb: what lifting, dragging and
## throwing it go by.
func weight() -> float:
	var stash := _stash()
	return body_weight_lb + (stash.weight() if stash else 0.0)


## Dragged over the ground like a MovableProp (PropDrag), by a
## MovableProp's rules at the body's weight: no more than the mover can
## lift (Unit.can_lift), and both the body and where it is set down within
## the mover's throwing distance for that weight. Why mover can't; "" when
## they can.
func refusal_for(mover: Unit) -> String:
	if mover == null:
		return "No one to move it"
	if in_flight or not _parts.is_empty():
		return "Still in the air"
	if not mover.can_lift(weight()):
		return "Too heavy to lift"
	if not in_reach(mover, global_position) or not Space.hand_to(mover, self):
		return "Too far away"
	return ""


func in_reach(mover: Unit, point: Vector3) -> bool:
	return MovableProp.within_throw(mover, point, weight())


## Lying on point, turned to basis (its own rotation if none). Its origin
## is already the middle of the body at its lowest (_settle).
func resting_transform(point: Vector3, basis = null) -> Transform3D:
	return Transform3D(basis if basis is Basis else global_basis, point)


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
##
## With `via` (a throw at a body: ThrowAbility) it flies to that point
## first: the ragdoll is let go to pass it and falls on from there by
## itself; a stiff body flies to it and falls to point
## (MovableProp.via_state).
func fly_to(point: Vector3, basis = null, _by: Node3D = null, via = null) -> void:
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
		var aim: Vector3 = via if via is Vector3 else point
		var to := Vector3(aim.x, aim.y + middle.y - start.y, aim.z)
		var spin: Vector3 = MovableProp.turn_rate(global_basis, to_turn, MovableProp.launch_time(middle, to))
		var push: Vector3 = MovableProp.launch_velocity(middle, to) + MovableProp.step_lift()
		for made in _parts:
			made.rigid.linear_velocity = push + spin.cross(made.rigid.global_position - middle)
			made.rigid.angular_velocity = spin
		return
	var through: Vector3 = via if via is Vector3 else point
	var seconds: float = MovableProp.via_time(start, through, point)
	var from_turn: Quaternion = global_basis.get_rotation_quaternion()
	var tween: Tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_method(func(t: float) -> void:
		global_transform = Transform3D(Basis(from_turn.slerp(to_turn.get_rotation_quaternion(), t)),
				MovableProp.via_state(start, through, point, t * seconds).point),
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


## What unit carries: UnitDefinition.max_drops rolls at its level, each
## coming up drop_chance of the time. Party members and owned demons carry
## nothing. UnitPockets is the one caller: it fills a living unit's
## pockets with this, and its corpse gets what is left.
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
	var drops: Array[ItemInstance] = unit.pockets().take_all()
	if body == null and drops.is_empty():
		return
	var corpse := Corpse.new()
	corpse.name = "Corpse"
	corpse.display_name = unit.get_display_name()
	unit.get_parent().add_child(corpse)
	corpse.global_position = unit.global_position
	Space.enter(corpse, Space.of(unit))
	corpse._remember_source(unit)
	# Whose the body is (Owned on the unit): disturbing it is a crime.
	var owned := Owned.find_on(unit)
	if owned and owned.owner_id != &"":
		Owned.set_owner_of(corpse, owned.owner_id)
	if body:
		corpse._take_body(unit, body)
	# A body opens like a crate whether or not it dropped anything.
	if body or not drops.is_empty():
		corpse._hold(drops)
	if body == null:
		corpse._make_pickable()
		return
	var profile: RagdollProfile = (body as CharacterModel).ragdoll if body is CharacterModel else null
	if profile == null or not corpse._fall(profile, unit.visual_forward(), unit.last_blow):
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
	_drop_wings(body, false)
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
	_look_seed = unit.look_seed()
	var worn: CharacterPreset = unit.character.worn_look()
	_look = worn.resource_path if worn else ""
	_facial_hair = unit.character.facial_hair.resource_path if unit.character.facial_hair else ""
	_hair = unit.character.hair.resource_path if unit.character.hair else ""
	_skin_tone = unit.character.skin_tone.to_html(false)
	_colours = LookColours.to_save(unit.character.colours)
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


## Flying a throw now (Liftable.is_arcing).
func is_arcing() -> bool:
	return in_flight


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
	maker._look_seed = String(entry.get("look_seed", ""))
	maker._look = String(entry.get("look", ""))
	maker._facial_hair = String(entry.get("facial_hair", ""))
	maker._hair = String(entry.get("hair", ""))
	maker._skin_tone = String(entry.get("skin_tone", "ffffff"))
	maker._colours = entry.get("colours", {})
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
	var lying: Transform3D = Pit.out_of(self, global_transform)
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
		"look_seed": _look_seed,
		"look": _look,
		"facial_hair": _facial_hair,
		"hair": _hair,
		"skin_tone": _skin_tone,
		"colours": _colours,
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
	var whose := Owned.owner_of(self)
	if whose != &"":
		entry["owner"] = whose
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


## Folded wings would stand up off a body on its face.
static func _drop_wings(body: Node3D, at_once: bool) -> void:
	for node: Node in body.find_children("*", "Node3D", true, false):
		if node is WingRig:
			(node as WingRig).go_limp(at_once)


func _rebuild(entry: Dictionary) -> void:
	display_name = String(entry.get("name", ""))
	_unit_scene = String(entry.get("scene", ""))
	_definition = String(entry.get("definition", ""))
	_look_seed = String(entry.get("look_seed", ""))
	_look = String(entry.get("look", ""))
	_facial_hair = String(entry.get("facial_hair", ""))
	_hair = String(entry.get("hair", ""))
	_skin_tone = String(entry.get("skin_tone", "ffffff"))
	_colours = entry.get("colours", {})
	_wearing = (entry.get("wearing", []) as Array).duplicate()
	body_weight_lb = float(entry.get("weight", 0.0))
	size_modifier = int(entry.get("sm", 0))
	Owned.set_owner_of(self, StringName(entry.get("owner", &"")))
	var body: CharacterModel = _make_body() if entry.get("body") is Transform3D else null
	if body:
		_body = body
		body.name = StandIn.BODY_NAME
		add_child(body)
		body.transform = entry["body"]
		_dress(body)
		_drop_wings(body, true)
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
	# A save from before looks were chosen has none written down.
	var look: CharacterPreset = definition.look if definition else null
	if _look != "" and ResourceLoader.exists(_look):
		look = load(_look) as CharacterPreset
	var beard: BeardStyle = null
	if _facial_hair != "" and ResourceLoader.exists(_facial_hair):
		beard = load(_facial_hair) as BeardStyle
	var hair: HairStyle = null
	if _hair != "" and ResourceLoader.exists(_hair):
		hair = load(_hair) as HairStyle
	var body: CharacterModel = look.make_body(_look_seed, beard, hair, Color.html(_skin_tone), LookColours.from_save(_colours)) if look else null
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
	if not items.is_empty():
		UnitWearables.dress(body, items)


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
			modifier.active = modifier is SkirtSwing # lies as the legs lie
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


## Where the body is: the middle of it, at its lowest. Its own origin says
## so only once it lies still (_settle).
func middle() -> Vector3:
	if _parts.is_empty():
		return global_position
	var at: Vector3 = _parts[0].rigid.global_position
	for made in _parts:
		at.y = minf(at.y, made.rigid.global_position.y)
	return at


func is_falling() -> bool:
	return in_flight or not _parts.is_empty()


## Holds it still in the pose it has, falling or not, for something that
## carries it (Pit.close).
func hold_still() -> void:
	if not _parts.is_empty():
		_settle()


## Drops it from where it is: limp, or stiff onto `floor_y` for a body with
## no ragdoll.
func drop(floor_y: float) -> void:
	if is_falling() or fall_again():
		return
	var down: float = maxf(global_position.y - floor_y, 0.0)
	if down > 0.02:
		create_tween().tween_property(self, "global_position:y", floor_y, sqrt(2.0 * down / ArcFlight.GRAVITY)) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Builds the ragdoll and lets go. False when the body has no skeleton
## carrying the profile's bones, which leaves it to its death clip.
## `blow` is the hit that killed, if it shoved: the body is thrown the way
## it went, struck where it landed, instead of the small push backward.
func _fall(profile: RagdollProfile, facing: Vector3, blow: Blow = null) -> bool:
	_skeleton = RagdollParts.skeleton_for(_body, profile)
	if _skeleton == null:
		return false
	var built: Dictionary = RagdollParts.build(self, _body, _skeleton, profile, BODY_LAYER, WORLD_MASK, Space.of(self))
	if built.is_empty():
		return false
	_parts = built.parts
	_joints.append_array(built.joints)

	var push := Vector3(-facing.x, 0.0, -facing.z)
	var thrown: Vector3 = blow.velocity() if blow else Vector3.ZERO
	if thrown != Vector3.ZERO:
		push = Vector3(thrown.x, 0.0, thrown.z)
	# A blow decides which drops count: only one it sends the body toward.
	var over: Vector3 = ledge_push(self, global_position, push, thrown != Vector3.ZERO) if facing != Vector3.ZERO else Vector3.ZERO
	if over != Vector3.ZERO:
		for made in _parts:
			made.rigid.linear_velocity = over * maxf(LEDGE_PUSH, thrown.length())
	elif thrown != Vector3.ZERO:
		_strike(blow.at, thrown)
	elif push.length() > 0.001:
		_parts[0].rigid.apply_central_impulse(push.normalized() * FALL_PUSH * _parts[0].rigid.mass)
	set_physics_process(true)
	return true


## Throws the limp body at `velocity` by a blow landing at `at`: BLOW_CARRY
## of it moves every part together, so the body travels, and the rest goes
## into the part nearest `at` alone, at the point struck, so the body turns
## about the hit (a blow to the head snaps it back, one to a shoulder
## spins it). The struck part's own share is capped at BLOW_SNAP m/s.
func _strike(at: Vector3, velocity: Vector3) -> void:
	var total: float = 0.0
	var struck: RagdollParts.Part = _parts[0]
	for made in _parts:
		total += made.rigid.mass
		made.rigid.linear_velocity = velocity * BLOW_CARRY
		if made.rigid.global_position.distance_squared_to(at) < struck.rigid.global_position.distance_squared_to(at):
			struck = made
	var impulse: Vector3 = velocity * (1.0 - BLOW_CARRY) * total
	impulse = impulse.limit_length(BLOW_SNAP * struck.rigid.mass)
	struck.rigid.apply_impulse(impulse, at - struck.rigid.global_position)


## The level direction a body dying at `feet` is sent in to go over a drop,
## or zero when there is none by it (or ledge_falls is off). A drop counts
## when, LEDGE_REACH away, the ground is LEDGE_DROP or more lower, nothing
## stands in the way at knee and chest height, and the landing is by ground
## a unit can stand on. Of several, the nearest drop, then the one nearest
## `prefer` (the way the body falls anyway). `only_toward`: `prefer` is a
## blow, and a drop counts only if it lies within LEDGE_BLOW_ARC of the way
## the blow goes, so a hit away from an edge never sends the body back
## over it.
static func ledge_push(in_world: Node3D, feet: Vector3, prefer: Vector3 = Vector3.ZERO,
		only_toward: bool = false) -> Vector3:
	if not ledge_falls or not in_world.is_inside_tree():
		return Vector3.ZERO
	var space: PhysicsDirectSpaceState3D = in_world.get_world_3d().direct_space_state
	var own: int = Space.mask_in(Space.of(in_world), WORLD_MASK)
	var best: Vector3 = Vector3.ZERO
	var best_score: float = -INF
	for i in LEDGE_DIRECTIONS:
		var dir := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / LEDGE_DIRECTIONS)
		if only_toward and prefer.length() > 0.001 and dir.dot(prefer.normalized()) < LEDGE_BLOW_ARC:
			continue
		var score: float = 0.0
		for step in range(1, LEDGE_STEPS + 1):
			var out: Vector3 = feet + dir * (LEDGE_REACH * step / LEDGE_STEPS)
			if _hit(space, feet + Vector3.UP * 0.4, out + Vector3.UP * 0.4, own) \
					or _hit(space, feet + Vector3.UP * 1.2, out + Vector3.UP * 1.2, own):
				break
			# Over a pit's mouth the drop is the pit's.
			var below: int = Space.of_point(out + Vector3.DOWN * 0.1, in_world)
			var ground = _hit(space, out + Vector3.UP * 0.4, out + Vector3.DOWN * LEDGE_DEPTH, Space.mask_in(below, WORLD_MASK))
			if ground == null:
				break
			if ground.y > feet.y - LEDGE_DROP:
				continue
			if below != Space.WORLD:
				score = LEDGE_STEPS + 1 - step
				break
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
static func _hit(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, mask: int):
	var query := PhysicsRayQueryParameters3D.create(from, to, mask)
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
	return RagdollParts.skeleton_for(_body, profile)


func _bone_world(bone: int) -> Transform3D:
	return RagdollParts.bone_world(_skeleton, bone)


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
	RagdollParts.pose(_skeleton, _parts)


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
