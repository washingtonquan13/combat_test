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
## An item that breaks (ItemDefinition.breaks_when_thrown, a potion) is
## aimed at the ground, not at a body, and rolls nothing: where it lands
## its use goes off on everyone within SHATTER_RADIUS (ShatterEffect),
## and nothing is left lying there.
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
## prop's own rule (MovableProp._take_fall).

const TEMPLATE_PATH: String = "res://data/abilities/throw.tres"
## What an item with no weight of its own (anything not gear) weighs, lb.
const DEFAULT_WEIGHT: float = 1.0
## [weight as a multiple of Basic Lift, damage per die of thrust].
const DAMAGE_TABLE: Array = [[0.125, -2], [0.25, -1], [0.5, 0], [1.0, 1], [2.0, 0]]
## How far short of a unit's body a throw at it comes to rest, metres.
const FEET_GAP: float = 0.25
## How far short of a body one thrown at it lands, on top of FEET_GAP.
const CORPSE_CLEAR: float = 0.5
## How far from where it lands a breaking item reaches, metres.
const SHATTER_RADIUS: float = 1.5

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


static func weight_of(item: ItemInstance) -> float:
	if item.carried:
		return item.carried.weight_lb
	var gear: GearItem = item.gear_data
	return gear.weight if gear and gear.weight > 0.0 else DEFAULT_WEIGHT


## Why `thrower` can't throw `item`; "" when they can.
static func refusal_for(thrower: Unit, item: ItemInstance) -> String:
	if not is_instance_valid(thrower):
		return "No one is here to throw it."
	if item == null or item.definition == null:
		return "Nothing to throw."
	if weight_of(item) > thrower.basic_lift() * MovableProp.MAX_LIFT_BL:
		return "Too heavy to throw."
	return ""


## Why `thrower` can't throw `thing` from where it lies; "" when they
## can. It has to be within arm's reach (GroundItem.in_reach).
static func refusal_for_thing(thrower: Unit, thing) -> String:
	if not is_instance_valid(thrower):
		return "No one is here to throw it."
	if not is_instance_valid(thing) or thing.is_queued_for_deletion():
		return "Nothing to throw."
	if thing is GroundItem:
		var refusal: String = refusal_for(thrower, thing.instance)
		if refusal != "":
			return refusal
	elif thing is MovableProp or thing is Corpse:
		if thing.weight_lb > thrower.basic_lift() * MovableProp.MAX_LIFT_BL:
			return "Too heavy to throw."
	else:
		return "Nothing to throw."
	if thing.in_flight:
		return "Nothing to throw."
	if not GroundItem.in_reach(thrower, thing.global_position):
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
		if item.thrown_row() == null:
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
	if item.definition.breaks_when_thrown:
		return _breaking(copy, thrower, item)
	var row: AttackRow = item.thrown_row()
	if row:
		# The item itself is the projectile (launched()), so the row's
		# own is not shown as well.
		row = row.duplicate()
		row.cast_vfx = null
		row.thrown = false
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
				improvised(thrower, _thing_label(thing), thing.weight_lb))
	copy.thing = thing
	copy._from_world = true
	return copy


static func _thing_label(thing: Node3D) -> String:
	if thing is Corpse and thing.display_name != "":
		return "Body of %s" % thing.display_name
	return String(thing.name)


## `copy` as an attack with `row` on whatever it is thrown at.
static func _attacking(copy: ThrowAbility, row: AttackRow) -> ThrowAbility:
	var damage := GearDamageEffect.new()
	damage.category = GearDamageEffect.WeaponCategory.RANGED
	damage.row = row
	copy.effects = [damage]
	copy.targeting = copy.targeting.duplicate()
	copy.targeting.max_range = row.max_range
	return copy


## `copy` as the throw of an item that breaks: an area on the ground in
## place of an attack on a body.
static func _breaking(copy: ThrowAbility, thrower: Unit, item: ItemInstance) -> ThrowAbility:
	var shatter := ShatterEffect.new()
	shatter.label = item.display_name()
	if item.definition.use:
		shatter.inner = item.definition.use.effects
	copy.effects = [shatter]
	copy.requires_to_hit = false
	var area := AreaTargeting.new()
	area.max_range = improvised_range(thrower, item)
	area.radius = SHATTER_RADIUS
	copy.targeting = area
	return copy


## How far `thrower` throws an item not made for throwing (B355).
static func improvised_range(thrower: Unit, item: ItemInstance) -> float:
	return MovableProp.throw_distance(int(thrower.get_stat_unhalved(StatIds.ST)), thrower.basic_lift(), weight_of(item))


## The attack an item not made for throwing makes in `thrower`'s hand.
static func improvised_row(thrower: Unit, item: ItemInstance) -> AttackRow:
	return improvised(thrower, item.display_name(), weight_of(item))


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
	row.max_range = MovableProp.throw_distance(st, lift, weight)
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
	if thing is MovableProp or thing is Corpse:
		_launch_thing(action, thing)
		return
	if payload == null:
		return
	if payload.carried:
		# Out of the bag as itself, at the thrower's feet, and thrown from there.
		var put: Node3D = _take_one(thrower).carried.put_down(WorldManager.world_of(thrower), thrower.global_position)
		if put:
			_launch_thing(action, put)
		return
	var ground: GroundItem = GroundItem.spawn(_take_one(thrower), WorldManager.world_of(thrower),
			thrower.global_position, thrower.rotation.y)
	ground.hold_for_throw(landing_point(thrower, action.target), payload.definition.breaks_when_thrown)
	ground.landed.connect(thrower.notify_impact, CONNECT_ONE_SHOT)
	var leave := func() -> void:
		if is_instance_valid(ground) and not ground.visible:
			ground.thrown_from(thrower.anchor(CharacterModel.Anchor.HAND) if is_instance_valid(thrower) else ground.global_position)
	if action.is_released():
		leave.call()
	else:
		action.released.connect(leave, CONNECT_ONE_SHOT)
	if AbilityManager.armed_ability == self:
		AbilityManager.disarm()


## A prop or a body flies itself, from where it lies, on the throw's
## release.
func _launch_thing(action: AbilityAction, prop: Node3D) -> void:
	var thrower: Unit = action.attacker
	var clear: float = CORPSE_CLEAR
	if prop is MovableProp:
		var box: AABB = prop.grid_aabb()
		clear = maxf(box.size.x, box.size.z) * 0.5
	var at: Vector3 = landing_point(thrower, action.target, clear)
	prop.landed.connect(thrower.notify_impact, CONNECT_ONE_SHOT)
	if prop is MovableProp:
		# After the impact above: what it was thrown at is hit by a whole prop.
		var bonus: int = improvised(thrower, "", prop.weight_lb).damage_bonus
		prop.landed.connect(_strike_thrown.bind(prop, thrower, bonus), CONNECT_ONE_SHOT)
	var leave := func() -> void:
		if is_instance_valid(prop) and not prop.in_flight:
			prop.fly_to(at)
	if action.is_released():
		leave.call()
	else:
		action.released.connect(leave, CONNECT_ONE_SHOT)
	if AbilityManager.armed_ability == self:
		AbilityManager.disarm()


## The landing's damage to the thrown prop itself: the throw's damage,
## rolled for it.
static func _strike_thrown(prop: MovableProp, thrower: Unit, bonus: int) -> void:
	var breakable := Breakable.of(prop)
	if breakable == null or not breakable.is_alive() or not is_instance_valid(thrower):
		return
	var raw: int = maxi(thrower.roll_damage(UnitCombat.DamageType.THRUST, bonus), 0)
	SystemLog.print("%s lands hard (%d)." % [breakable.display_name, raw])
	breakable.injure(raw, DamageResolver.WoundType.CRUSHING)


## A thing thrown from the world has to be there still, and in reach.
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
	if back.length() > radius + FEET_GAP:
		at += back.normalized() * (radius + FEET_GAP)
	at.y = GroundItem.floor_under(thrower, at)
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
