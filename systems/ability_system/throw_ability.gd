class_name ThrowAbility
extends Ability
## The one Throw action (data/abilities/throw.tres), everyone's: it owns
## the act — the aim, the attack action it costs in a fight, the item
## leaving the bag and lying where it lands. The item only supplies
## numbers.
##
## The hotbar slot holds the template, which is never used itself: picking
## an item arms a copy bound to it (bound()), and that copy is thrown once
## and disarmed.
##
## A weapon made for throwing (a row with AttackRow.thrown, the throwing
## axe) is thrown with that row: its own damage, Acc and ranges, at full
## skill.
##
## An item that breaks (ItemDefinition.shatter, a potion) is aimed at
## the ground, not at a body, and rolls nothing: the throw takes on that
## ability's effects, element and area, so where it lands the thrower
## has cast it, and nothing is left lying there.
##
## A thing lying in the world is thrown from where it lies, without
## passing through the bag (ThrowInteraction, bound_thing()): an item on
## the ground is taken up and thrown like one from the bag; a prop that
## can be moved (MovableProp) or a dead body (Corpse) flies itself, on
## the improvised numbers at its own weight.
##
## Numbers, for an item not made for throwing (GURPS B355-356): range is
## the thrower's ST times the weight row of MovableProp.THROW_TABLE;
## damage is thrust crushing, adjusted per die by weight against Basic
## Lift (DAMAGE_TABLE).
##
## A thrown prop that can break (Breakable) takes what it deals, rolled
## again for itself (B356, a fragile object), when it lands: on a body or
## on the ground, hit or miss. A long way down hurts it too, which is the
## one fall rule (ArcFlight.take_fall).
##
## A living unit is thrown the same way (BG3: no contest, only weight):
## its body and what it wears against the same cap, flown as Shove flies
## one (ArcFlight.fly, so a long way down is a fall), taking the throw's
## damage itself on landing. Thrown at someone not on the thrower's side
## it is an attack on them both.

const TEMPLATE_PATH: String = "res://data/abilities/throw.tres"
## [weight as a multiple of Basic Lift, damage per die of thrust].
const DAMAGE_TABLE: Array = [[0.125, -2], [0.25, -1], [0.5, 0], [1.0, 1], [2.0, 0]]
## How far short of a unit's body a throw at it comes to rest, metres.
const FEET_GAP: float = 0.25
## How far short of a body one thrown at it lands, on top of FEET_GAP.
const CORPSE_CLEAR: float = 0.5
## How far along its curve a thrown unit that meets a body in the air
## stops and drops (LimpBody.throw's clear): all but the very end.
const MET_IN_AIR: float = 0.999

## What stops a thrown thing in the air: the world.
const FLIGHT_MASK: int = 1
## A flight ending this near where it was aimed has arrived, metres.
const FLIGHT_STOP_SLACK: float = 0.6
## The ball swept along the flight for a thing with no size of its own
## to ask (an item out of the hand).
const ITEM_RADIUS: float = 0.1

## The stack one is thrown from, and the container holding it; null for
## a weapon in the thrower's hand, which leaves that hand.
var payload: ItemInstance
var source: ItemContainer
## What is thrown from where it lies in the world (bound_thing): a
## GroundItem, whose instance is the payload, or a MovableProp or a
## Corpse, which have no payload.
var thing: Node3D
var _from_world: bool = false

## held(): [thrower, ability] per held item's instance id.
static var _held: Dictionary = {}


static func template() -> ThrowAbility:
	return load(TEMPLATE_PATH)


## Why `thrower` can't throw `item`; "" when they can.
static func refusal_for(thrower: Unit, item: ItemInstance) -> String:
	if not is_instance_valid(thrower):
		return "No one is here to throw it."
	if item == null or item.definition == null:
		return "Nothing to throw."
	if item.definition.conjured:
		return "It is held up by a spell."
	if not thrower.can_lift(item.weight()):
		return "Too heavy to throw."
	return ""


## Why `thrower` can't throw `thing` from where it lies; "" when they
## can. It has to be within arm's reach (GroundItem.in_reach).
static func refusal_for_thing(thrower: Unit, thing) -> String:
	if not is_instance_valid(thrower):
		return "No one is here to throw it."
	if not Liftable.throwable(thing, thrower):
		return "Nothing to throw."
	if not thrower.can_lift(thing.weight()):
		return "Too heavy to throw."
	# A body is reached at its edge, not its middle.
	var edge: Vector3 = thing.global_position
	if thing is Unit:
		edge = edge.move_toward(Vector3(thrower.global_position.x, edge.y, thrower.global_position.z), thing.radius)
	if not GroundItem.in_reach(thrower, edge, Space.of(thing)):
		return "%s is too far away to throw that." % LogFormat.unit_name(thrower)
	return ""


## Every stack in `bag` that `thrower` could throw.
static func throwables(thrower: Unit, bag: ItemContainer) -> Array[ItemInstance]:
	var list: Array[ItemInstance] = []
	for item in bag.items():
		if refusal_for(thrower, item) == "":
			list.append(item)
	return list


## What `thrower` holds in the hands of the drawn set, main hand first.
static func in_hand(thrower: Unit) -> Array[ItemInstance]:
	var list: Array[ItemInstance] = []
	for off_hand in [false, true]:
		var item: ItemInstance = thrower.get_equipped_item(EquipSlot.hand_slot(thrower.active_weapon_set, off_hand))
		if item and not list.has(item) and refusal_for(thrower, item) == "":
			list.append(item)
	return list


## The throws of the made-for-throwing weapons `thrower` holds, the same
## ability each time it is asked: what the AI picks from (AiScorer),
## since the player's come from the picker.
static func held(thrower: Unit) -> Array[Ability]:
	var list: Array[Ability] = []
	for item in in_hand(thrower):
		if item.gear == null or item.gear.thrown_row() == null:
			continue
		var cached: Array = _held.get(item.get_instance_id(), [])
		if cached.is_empty() or cached[0] != thrower or cached[1].payload != item:
			cached = [thrower, bound(thrower, item, null)]
			_held[item.get_instance_id()] = cached
		list.append(cached[1])
	return list


## Throw, ready to arm: one of `item` by `thrower`, out of `container`,
## or out of the hand when `container` is null.
static func bound(thrower: Unit, item: ItemInstance, container: ItemContainer) -> ThrowAbility:
	var copy: ThrowAbility = template().duplicate()
	copy.payload = item
	copy.source = container
	if item.definition.shatter:
		return _breaking(copy, thrower, item)
	var row: AttackRow = item.gear.thrown_row() if item.gear else null
	if row:
		# The item itself is the projectile (launched()), so the row's
		# own is not shown as well.
		row = row.duplicate()
		row.cast_vfx = null
		row.thrown = false
		# Super Throw stretches a throwing weapon's ranges as it does any
		# throw's; its damage is the row's own.
		var further: float = thrower.throw_distance_multiplier()
		row.max_range *= further
		row.half_damage_range *= further
	else:
		row = improvised_row(thrower, item)
	return _attacking(copy, row)


## Throw, ready to arm: `thing` (a GroundItem, a MovableProp or a Corpse) by
## `thrower`, from where it lies.
static func bound_thing(thrower: Unit, thing: Node3D) -> ThrowAbility:
	var copy: ThrowAbility
	if thing is GroundItem:
		copy = bound(thrower, thing.instance, null)
	else:
		copy = _attacking(template().duplicate(),
				improvised(thrower, Liftable.label(thing), thing.weight()))
	copy.thing = thing
	copy._from_world = true
	return copy




## `copy` as an attack with `row` on whatever it is thrown at.
static func _attacking(copy: ThrowAbility, row: AttackRow) -> ThrowAbility:
	var damage := GearDamageEffect.new()
	damage.category = GearDamageEffect.WeaponCategory.RANGED
	damage.row = row
	copy.effects = [damage]
	copy.targeting = copy.targeting.duplicate()
	copy.targeting.max_range = row.max_range
	copy.targeting.shot = ThrowPath.new(copy)
	return copy


## `copy` as the throw of an item that breaks: an area on the ground in
## place of an attack on a body.
static func _breaking(copy: ThrowAbility, thrower: Unit, item: ItemInstance) -> ThrowAbility:
	var shatter: Ability = item.definition.shatter
	copy.effects = shatter.effects
	copy.element = shatter.element
	copy.requires_to_hit = false
	var area: AbilityTargeting = shatter.targeting.duplicate()
	area.max_range = improvised_range(thrower, item)
	area.shot = ThrowPath.new(copy)
	copy.targeting = area
	return copy


## How far `thrower` throws an item not made for throwing (B355).
static func improvised_range(thrower: Unit, item: ItemInstance) -> float:
	return MovableProp.throw_reach(thrower, item.weight())


## The attack an item not made for throwing makes in `thrower`'s hand.
static func improvised_row(thrower: Unit, item: ItemInstance) -> AttackRow:
	return improvised(thrower, item.display_name(), item.weight())


## The attack a thing of `weight` lb, not made for throwing, makes thrown
## by `thrower`.
static func improvised(thrower: Unit, label: String, weight: float) -> AttackRow:
	var st: int = int(thrower.get_stat_unhalved(StatIds.ST))
	var lift: float = thrower.basic_lift()
	var row := AttackRow.new()
	row.label = label
	row.kind = AttackRow.Kind.RANGED
	row.damage_base = AttackRow.DamageBase.THRUST
	row.wound_type = DamageResolver.WoundType.CRUSHING
	row.damage_bonus = per_die(weight, lift) * int(CharacterCombatMath._thrust_dice(st).count)
	row.max_range = MovableProp.throw_reach(thrower, weight)
	row.motion = &"attack.throw"
	return row


## Damage per die of thrust for a thrown `weight` (B356).
static func per_die(weight: float, basic_lift: float) -> int:
	var ratio: float = weight / maxf(basic_lift, 0.01)
	for entry in DAMAGE_TABLE:
		if ratio <= entry[0]:
			return entry[1]
	return 0


## One leaves the bag, hit or miss, and waits out of sight until the
## throw's release; it then flies to where it will lie (or break), and
## its landing is the attack's impact.
func launched(action: AbilityAction) -> void:
	var thrower: Unit = action.attacker
	if _from_world and is_instance_valid(thing):
		CrimeManager.laid_hands(CrimeManager.MOVE, thrower, thing)
	elif not _from_world:
		CrimeManager.threw_stolen(thrower, payload)
	if thing is Unit:
		_launch_unit(action, thing)
		return
	if is_instance_valid(thing) and not thing is GroundItem:
		_launch_thing(action, thing)
		return
	if payload == null:
		return
	var aimed_from: Vector3 = flight_start(thrower)
	if payload.carried:
		# Out of the bag as itself, on the release, from the thrower's hand
		# (flight_start, where the aim arc starts); a body is put down in
		# front as before. Set down on the ground a body-width ahead, a prop
		# thrown at someone close was already past where it lands, so it
		# never flew and the strike landed anyway.
		var carried: Carried = _take_one(thrower).carried
		var out := func() -> void:
			if not is_instance_valid(thrower):
				return
			var put: Node3D
			if carried.kind == Carried.Kind.PROP:
				put = carried.put_down(WorldManager.world_of(thrower), _let_go_at(thrower, action.target, aimed_from))
			else:
				put = carried.put_down_toward(thrower, landing_for(action))
			if put:
				Space.enter(put, Space.of(thrower))
				_launch_thing(action, put)
		if action.is_released():
			out.call()
		else:
			action.released.connect(out, CONNECT_ONE_SHOT)
		if AbilityManager.armed_ability == self:
			AbilityManager.disarm()
		return
	var ground: GroundItem = GroundItem.spawn(_take_one(thrower), WorldManager.world_of(thrower),
			thrower.global_position, thrower.rotation.y, thrower)
	var shatter: Ability = payload.definition.shatter
	ground.hold_for_throw(landing_for(action), shatter != null, via_for(action))
	if shatter:
		# The break's own look and sound, where it lands.
		ground.landed.connect(func() -> void: AbilityRunner.play(shatter, ground, ground.global_position), CONNECT_ONE_SHOT)
	ground.landed.connect(thrower.notify_impact, CONNECT_ONE_SHOT)
	var leave := func() -> void:
		if is_instance_valid(ground) and not ground.visible:
			ground.thrown_from(_let_go_at(thrower, action.target, aimed_from) if is_instance_valid(thrower) else ground.global_position)
	if action.is_released():
		leave.call()
	else:
		action.released.connect(leave, CONNECT_ONE_SHOT)
	if AbilityManager.armed_ability == self:
		AbilityManager.disarm()


## Where it leaves the hand on the release: where the hand has swung to by
## then, or where the aim arc started when only from there the way is clear
## (a pit's wall is that close).
func _let_go_at(thrower: Unit, target, aimed_from: Vector3) -> Vector3:
	var gone: bool = typeof(target) == TYPE_OBJECT and not is_instance_valid(target)
	var hand: Vector3 = thrower.anchor(CharacterModel.Anchor.HAND)
	return aimed_from if not gone and flight_path(thrower, target, 24, hand)["stopped"] else hand


## A prop or a body flies itself, from where it lies, on the throw's
## release.
func _launch_thing(action: AbilityAction, prop: Node3D) -> void:
	var thrower: Unit = action.attacker
	var at: Vector3 = landing_for(action, Liftable.clearance(prop))
	var via = via_for(action)
	if via is Vector3 and Liftable.height(prop) > 0.0:
		# Its base passes low enough that the middle of it meets the body.
		via = _lowered(via, Liftable.height(prop) * 0.5, at.y)
	prop.landed.connect(thrower.notify_impact, CONNECT_ONE_SHOT)
	if prop is MovableProp:
		# After the impact above: what it was thrown at is hit by a whole prop.
		var bonus: int = improvised(thrower, "", prop.weight()).damage_bonus
		prop.landed.connect(_strike_thrown.bind(prop, thrower, bonus), CONNECT_ONE_SHOT)
	var leave := func() -> void:
		# Not already thrown. A prop just out of the bag is still settling
		# where it was put (place_at), so in_flight is true; checking that
		# skipped the throw and it never left the thrower.
		if is_instance_valid(prop) and not prop.is_arcing():
			prop.fly_to(at, null, thrower, via)
	if action.is_released():
		leave.call()
	else:
		action.released.connect(leave, CONNECT_ONE_SHOT)
	if AbilityManager.armed_ability == self:
		AbilityManager.disarm()


## A living unit flies as a shoved one does, to the nearest place it can
## stand by where it was aimed, on the throw's release. Something solid
## on the way stops it there and it drops (ArcFlight.fly_into). Landing is the
## attack's impact and its own hurt (_strike_unit).
func _launch_unit(action: AbilityAction, unit: Unit) -> void:
	var thrower: Unit = action.attacker
	var at: Vector3 = landing_for(action, unit.radius)
	var snap: Dictionary = Space.as_if(unit, Space.of_point(at + Vector3.DOWN * 0.1, unit), NavigationGrid.nearest_valid_point.bind(unit.get_tree(), at,
			unit.radius + unit.avoidance_margin, false, unit))
	at = snap.point if snap.found else unit.global_position
	var via = via_for(action)
	# Its feet fly low enough that its middle meets what it was thrown at.
	var aim: Vector3 = _lowered(via, _middle_height(unit), at.y) if via is Vector3 else at
	var bonus: int = improvised(thrower, "", unit.weight()).damage_bonus
	var leave := func() -> void:
		if not is_instance_valid(unit) or not unit.is_alive() or unit.is_busy() or not is_instance_valid(thrower):
			return
		if unit.faction != thrower.faction:
			thrower.hostile_act_on(unit)
		var from: Vector3 = unit.global_position
		var height: float = MovableProp.arc_height(from, aim)
		var clear: float = ArcFlight.clear_fraction(unit, from, aim, height)
		var down: Vector3 = _under(unit, ArcFlight.point(from, aim, height, clear))
		if clear >= 1.0 and aim != at:
			# Met the body in the air: it drops from there to where it lands.
			clear = MET_IN_AIR
			down = at
		var flight: Tween = LimpBody.throw(unit, aim, height, clear, down, MovableProp.launch_time(from, aim))
		flight.finished.connect(func() -> void:
			if is_instance_valid(thrower):
				thrower.notify_impact()
				_strike_unit(unit, thrower, bonus))
	if action.is_released():
		leave.call()
	else:
		action.released.connect(leave, CONNECT_ONE_SHOT)
	if AbilityManager.armed_ability == self:
		AbilityManager.disarm()


## Where a throw in `action` comes to rest, hit or miss: by the body it
## was thrown at, on the thrower's side (landing_point); on a spot, on
## it. `clear` is how far the thrown thing reaches out from its middle.
static func landing_for(action: AbilityAction, clear: float = 0.0) -> Vector3:
	return landing_point(action.attacker, action.target, clear)


## The point a throw in `action` flies to on its way down, where it meets
## what it was thrown at (AbilityAction.struck_point): the part of the
## body aimed at, beside it on a miss, a prop's middle. Null for a throw
## at a spot, which flies straight to it.
static func via_for(action: AbilityAction):
	var target = action.target
	if target is Vector3 or not is_instance_valid(target) or target is LineTarget:
		return null
	return action.struck_point()


## `via` lowered by `middle`, the height of a thrown thing's middle above
## its base, so that middle passes through it; never below `floor`.
static func _lowered(via: Vector3, middle: float, floor_y: float) -> Vector3:
	return Vector3(via.x, maxf(via.y - middle, floor_y), via.z)


## How high a unit's middle is above its feet.
static func _middle_height(unit: Unit) -> float:
	return maxf(unit.anchor(CharacterModel.Anchor.CHEST).y - unit.global_position.y, 0.0)


## Where a thrown unit stopped in the air at `point` comes down: the
## nearest place it can stand below there, or where it is with none.
static func _under(unit: Unit, point: Vector3) -> Vector3:
	return Space.as_if(unit, Space.below(point, unit), _ground_below.bind(unit, point))


static func _ground_below(unit: Unit, point: Vector3) -> Vector3:
	var tree: SceneTree = unit.get_tree()
	point.y = NavigationGrid.ground_height_at(tree, point, unit)
	var snap: Dictionary = NavigationGrid.nearest_valid_point(tree, point,
			unit.radius + unit.avoidance_margin, false, unit)
	return snap.point if snap.found else unit.global_position


## The landing's damage to a thrown unit: the throw's damage, rolled for
## it, crushing, through its armour.
static func _strike_unit(unit: Unit, thrower: Unit, bonus: int) -> void:
	if not is_instance_valid(unit) or not unit.is_alive():
		return
	var raw: int = maxi(thrower.roll_damage(UnitCombat.DamageType.THRUST, bonus), 0)
	var injury: int = DamageResolver.injury(raw, unit, DamageResolver.WoundType.CRUSHING)
	SystemLog.print("%s lands hard (%d) and takes %d." % [LogFormat.unit_name(unit), raw, injury])
	unit.take_damage(injury)


## The landing's damage to the thrown prop itself: the throw's damage,
## rolled for it.
static func _strike_thrown(prop: MovableProp, thrower: Unit, bonus: int) -> void:
	var breakable := Breakable.of(prop)
	if breakable == null or not breakable.is_alive() or not is_instance_valid(thrower):
		return
	var raw: int = maxi(thrower.roll_damage(UnitCombat.DamageType.THRUST, bonus), 0)
	SystemLog.print("%s lands hard (%d)." % [breakable.display_name, raw])
	breakable.struck_by(thrower)
	breakable.injure(raw, DamageResolver.WoundType.CRUSHING)


## A thing thrown from the world has to be there still, and in reach.
## The aim preview is the curve the thing will fly (JumpIndicator), not
## the straight line of a shot.
func indicator_ids() -> Array[StringName]:
	var ids: Array[StringName] = super()
	ids.erase(&"line_of_sight")
	if not ids.has(&"flight"):
		ids.append(&"flight")
	return ids


## Where the thrown thing leaves from: where it lies, or the thrower's
## hand for one out of the bag.
func flight_start(thrower: Unit) -> Vector3:
	if is_instance_valid(thing) and not thing is GroundItem:
		return thing.global_position
	return thrower.anchor(CharacterModel.Anchor.HAND)


## Where a throw at `target` is aimed to land (the point launched() uses).
func flight_end(thrower: Unit, target) -> Vector3:
	var clear: float = Liftable.clearance(thing) if is_instance_valid(thing) else 0.0
	if not is_instance_valid(thing) and payload and payload.carried:
		clear = CORPSE_CLEAR
	return landing_point(thrower, target, clear)


## The curve a throw at `target` is let go on, in `steps` pieces, up to
## where it meets the body or prop aimed at (flight_via, the arc
## MovableProp.launch_velocity flies) and no further: what it does after
## the hit is not drawn. Cut at the first solid thing in its way:
## {"points": PackedVector3Array, "stopped": bool}. "stopped" is true when
## it ends short of where it was aimed. The thing's own size is swept
## along the curve (_swept_radius), so a doorframe it would clip or a
## beam it would not clear stops it. This is the throw's rule as well as
## its preview (ThrowPath): a throw shown stopped is refused. A living
## unit is not traced here (it flies ArcFlight's arc). `from_hand`: where it is
## let go, if not flight_start.
func flight_path(thrower: Unit, target, steps: int = 24, from_hand = null) -> Dictionary:
	var start: Vector3 = from_hand if from_hand is Vector3 else flight_start(thrower)
	var landing: Vector3 = flight_end(thrower, target)
	var via: Vector3 = flight_via(thrower, target, landing)
	var exclude: Array[RID] = [thrower.get_rid()]
	if target is CollisionObject3D:
		exclude.append(target.get_rid())
	if thing is CollisionObject3D:
		exclude.append(thing.get_rid())
	var space: PhysicsDirectSpaceState3D = thrower.get_world_3d().direct_space_state
	var sweep := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = _swept_radius()
	sweep.shape = ball
	sweep.collision_mask = FLIGHT_MASK
	sweep.exclude = exclude
	# A thing with a size of its own rides the curve on its base, so the
	# ball sits on the path; a small item's is centred on it.
	var lift := Vector3(0.0, ball.radius if ball.radius > ITEM_RADIUS else 0.0, 0.0)
	var up: Vector3 = MovableProp.launch_velocity(start, via)
	var seconds: float = MovableProp.launch_time(start, via)
	var points := PackedVector3Array([start])
	var within := Space.of(thing if is_instance_valid(thing) else thrower)
	var goal := Space._out(via, LineOfSight.space_of(target, thrower))
	for i in range(1, steps + 1):
		var from: Vector3 = points[points.size() - 1]
		var next: Vector3 = via if i == steps else MovableProp.launch_point(start, up, seconds * float(i) / steps)
		var hit = null
		within = Space.swept_in(within, from, next, goal)
		sweep.collision_mask = Space.mask_in(within, FLIGHT_MASK)
		sweep.transform = Transform3D(Basis(), from + lift)
		sweep.motion = next - from
		var swept: PackedFloat32Array = space.cast_motion(sweep)
		if swept.size() == 2 and swept[0] < 1.0:
			if i == 1 and swept[0] <= 0.0 and (within == Space.WORLD or is_instance_valid(thing)):
				# It lies against something where it starts (the floor
				# under it): only its middle is traced off the mark. Not
				# one out of the bag against a pit's wall, which would push
				# it off its way.
				hit = _first_hit(space, from + lift, next + lift, exclude, sweep.collision_mask)
				if hit is Vector3:
					hit -= lift
			else:
				hit = from + (next - from) * swept[0]
		if hit is Vector3:
			points.append(hit)
			return {"points": points, "stopped": within != goal or hit.distance_to(via) > FLIGHT_STOP_SLACK}
		points.append(next)
	return {"points": points, "stopped": Space._out(via, within) != goal}


## Where a throw at `target` will meet it, as the throw itself flies
## (via_for, assuming a hit), lowered for the thrown thing's middle; a
## spot, or the landing, is flown straight to.
func flight_via(thrower: Unit, target, landing: Vector3) -> Vector3:
	if target is Vector3 or not is_instance_valid(target) or target is LineTarget:
		return landing
	var location: HitLocation = thrower.hit_location_for(self) if target is Unit else null
	var via: Vector3 = LineOfSight.shot_to(target, thrower, 1, location)
	if thing is Unit:
		return _lowered(via, _middle_height(thing), landing.y)
	if is_instance_valid(thing) and Liftable.height(thing) > 0.0:
		return _lowered(via, Liftable.height(thing) * 0.5, landing.y)
	return via


## The radius of the ball swept along the flight for the thrown thing:
## the larger of its half-width and half-height (it tumbles), or a small
## one for an item out of the hand.
func _swept_radius() -> float:
	var wide: float = 0.0
	var tall: float = 0.0
	if is_instance_valid(thing) and not thing is GroundItem:
		wide = Liftable.clearance(thing)
		tall = Liftable.height(thing)
	elif payload and payload.carried:
		wide = maxf(payload.carried.extent.x, payload.carried.extent.z) * 0.5
		tall = payload.carried.extent.y
	return maxf(maxf(wide, tall * 0.5), ITEM_RADIUS)


static func _first_hit(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3, exclude: Array[RID], mask: int):
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, mask, exclude))
	return null if hit.is_empty() else hit.position


func out_of_ammo(unit: Unit) -> bool:
	if _from_world:
		return refusal_for_thing(unit, thing) != ""
	return super(unit)


## Where a throw at `target` comes to rest: the point aimed at, or the
## thrower's side of a body's feet, `clear` further out for a thing with
## a width of its own. A miss lands there too.
static func landing_point(thrower: Unit, target, clear: float = 0.0) -> Vector3:
	if target is Vector3:
		return target
	var at: Vector3 = target.global_position
	var back: Vector3 = thrower.global_position - at
	back.y = 0.0
	var radius: float = (target.radius if target is Unit else 0.5) + clear
	var space := LineOfSight.space_of(target, thrower)
	if back.length() > radius + FEET_GAP:
		var out: Vector3 = back.normalized()
		# Not into the wall of the pit it is in, nor back over a mouth: nearer.
		for near: float in [1.0, 0.5, 0.0]:
			var edge: Vector3 = at + out * ((radius + FEET_GAP) * near + clear) + Vector3.DOWN * 0.1
			if near == 0.0 or Space.of_point(edge, target.prop() if target is Breakable else target) == space:
				at += out * ((radius + FEET_GAP) * near)
				break
	at.y = Space.as_if(thrower, space, GroundItem.floor_under.bind(thrower, at))
	return at


func _take_one(thrower: Unit) -> ItemInstance:
	if _from_world:
		var lying := thing as GroundItem
		if payload.count > 1:
			payload.count -= 1
			var single: ItemInstance = payload.copy()
			single.count = 1
			return single
		lying.instance = null
		lying.queue_free()
		return payload
	if source == null:
		for slot in EquipSlot.HAND_SLOTS:
			if thrower.get_equipped_item(slot) == payload:
				thrower.unequip_item(slot)
		_held.erase(payload.get_instance_id())
		return payload
	if payload.count > 1:
		payload.count -= 1
		var one: ItemInstance = payload.copy()
		one.count = 1
		return one
	source.remove(payload)
	return payload
