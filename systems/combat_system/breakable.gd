class_name Breakable
extends Node3D
## What makes a prop something that can be hit and broken, BG3-style: a
## crate, a barrel. A child of the prop (an InteractableProp or a
## MovableProp), at its origin, and itself what an attack targets - the
## same `target` a Unit is to use_ability, so to-hit, damage and the
## combat log run through the one path. Not a Unit: it has no turn, no
## defense, no stats; the AI ignores it.
##
## Numbers are GURPS's (B557-559, Damage to Objects):
## - HP: 4 x the cube root of its weight in lb (B558), so a 30 lb crate
##   has 12. BG3's crate has 4; ours lasts a few hits, like a GURPS one.
## - DR: its material's (B558 table: thin wood 1-2, oak 3, iron 10).
## - Injury: Unliving or Homogeneous (B380), its injury_preset - a hollow
##   crate is Unliving (impaling x1, piercing small).
## - Vulnerability (B161): what it takes double from, a wooden thing's
##   fire. The tooltip's "weak to".
## It is never hit in a location; every hit is the torso row.
##
## Breaking (0 HP or less): it is recorded as removed from the area
## (AreaState, as a dead unit is), leaves debris, drops what its
## StashComponent held onto the ground (_drop_contents; worse for the
## contents of one still locked), re-bakes the navigation grid where it
## stood, and is freed. Damage short of that is saved only on a
## MovableProp (MovableProp.save_state writes `hp`).
## One with a `spill` lays it where it stood (an oil barrel's oil). One
## with an `explosion` that fire reaches goes off instead (heat/ignite):
## a fire hit or burning ground sets it off whatever its HP, and a blast
## sets off the next one a beat later (light_fuse). The explosion is an
## authored Ability, run where it stood with nobody casting it
## (AbilityRunner): its damage, fire and shove are the ability's effects.
##
## Blame: whoever's fire reached it is remembered (set_off_by) and is who
## set the blast off - its hostile act on those it catches, and the one
## in whose name the next barrel's fuse is lit. Fire nobody can be named
## for (burning ground: a surface keeps no record of who laid it) is
## nobody's act.
##
## What hurts it: single-target attacks (UnitCombat.use_ability), area
## spells (AbilityTargeting.breakables_caught), and ground surfaces each
## round (SurfaceManager._burn_breakables).
##
## Elements: a unit's attack of an element (Ability.element) that lands on
## it calls element_reaching before its damage and element_reached after
## (UnitCombat._apply_effects). Fire heats and ignites it (above); any
## element in `absorbs` does it no harm (a Hydrosphere drinks water); and
## element_hit tells the prop, for one that answers a hit (a Hydrosphere's
## wave). Only a unit's attack: a blast or a wave run with nobody casting
## it (AbilityRunner) reaches no element hook, so two constructs never
## set each other off in a loop.

const UNLIVING: InjuryPreset = preload("res://data/injury_presets/unliving.tres")
## The right-click Attack its prop offers. Loaded, not preloaded: its
## script names this class.
const ATTACK_PATH: String = "res://data/interactions/attack.tres"

## Debris chunks per break, and how long they tumble before they are
## frozen where they lie.
const DEBRIS_PIECES: int = 6
const DEBRIS_SETTLE_SECONDS: float = 3.0
## Seconds between a blast reaching an explosive prop and it going off:
## the beat between barrels in a row.
const FUSE_SECONDS: float = 0.35

signal damaged(amount: int)
signal broken
## A unit's attack of element landed on it and it is still standing.
signal element_hit(element: Surface.Element, by: Unit)

@export var display_name: String = "Crate"
## In lb. 0 takes the prop's own (MovableProp.weight_lb).
@export var weight_lb: float = 0.0
## 0 is the GURPS rule above, from the weight.
@export var max_hp: int = 0
@export var dr: int = 1
@export var injury_preset: InjuryPreset = UNLIVING
## GURPS Vulnerability (B161): damage of these types is doubled after DR.
@export var vulnerable_to: Array[DamageResolver.WoundType] = []
## Debris colour; the prop's first mesh's if left clear.
@export var debris_color: Color = Color(0, 0, 0, 0)
## What it spills on the ground where it stood when it breaks cold (an
## oil barrel's oil), and how far.
@export var spill: Surface
@export var spill_radius: float = 2.0
## What it does when fire breaks it, or reaches it at all (see ignite):
## an oil barrel's blast. Breaking it any other way spills instead.
## An Ability with an AreaTargeting, run by AbilityRunner: only effects
## that need no caster do anything.
@export var explosion: Ability
## Elements whose attacks do it no harm: their damage is swallowed.
@export var absorbs: Array[Surface.Element] = []
## Off for a prop that is not a solid thing (a Hydrosphere): no chunks.
@export var leaves_debris: bool = true

var hp: int = 0
## Who set it off, if anyone can be named: see the header.
var set_off_by: Unit

var _profile: InjuryProfile
var _broken: bool = false
## Fire has reached it: the next break is a blast, not a spill.
var _heated: bool = false
## A blast has reached it: it goes off when the fuse runs out, and takes
## nothing until then.
var _fused: bool = false
var _last_box: AABB
## An attack of an absorbed element is landing (element_reaching).
var _absorbing: bool = false


func _ready() -> void:
	add_to_group("breakables")
	if hp <= 0:
		hp = full_hp()
	_offer_attack()


## Puts Attack on the prop's right-click menu, so a prop that breaks never
## needs it authored. A fresh array: the scene's own is not touched.
func _offer_attack() -> void:
	var p := prop()
	if p == null or not "interactions" in p:
		return
	var attack: InteractionOption = load(ATTACK_PATH)
	if attack == null or p.interactions.has(attack):
		return
	var list: Array[InteractionOption] = p.interactions.duplicate()
	list.append(attack)
	p.interactions = list


## The Breakable on node: itself, or a direct child of it (a prop).
static func of(node) -> Breakable:
	if node is Breakable:
		return node
	if not node is Node or not is_instance_valid(node):
		return null
	for child in (node as Node).get_children():
		if child is Breakable:
			return child
	return null


## Whether ability can be aimed at a prop: one that is not for allies and
## deals damage. Everything else (a heal, a shove, a sleep dart) has
## nothing to do to a crate.
static func hurt_by(ability: Ability) -> bool:
	if ability == null or ability.targeting == null or ability.targeting.requires_ally_target():
		return false
	for effect in ability.effects:
		if effect and effect.harms():
			return true
	return false


func prop() -> Node3D:
	return get_parent() as Node3D


func weight() -> float:
	if weight_lb > 0.0:
		return weight_lb
	var p := prop()
	if p is MovableProp:
		return (p as MovableProp).weight_lb
	return 10.0


func full_hp() -> int:
	if max_hp > 0:
		return max_hp
	return maxi(roundi(4.0 * pow(maxf(weight(), 0.01), 1.0 / 3.0)), 1)


func is_alive() -> bool:
	return not _broken and hp > 0 and is_inside_tree()


## Same shape as Unit.injury_profile, for DamageResolver.
func injury_profile() -> InjuryProfile:
	if _profile == null:
		_profile = InjuryProfile.build(BodyPlan.human(), injury_preset)
		for type in vulnerable_to:
			_profile.torso.multipliers[type] *= 2.0
	return _profile


## The multiplier a hit of wound_type meets (after DR), for the tooltip.
func multiplier(wound_type: DamageResolver.WoundType) -> float:
	return injury_profile().torso.multipliers[wound_type]


## Same shape as Unit.take_damage. Breaks it at 0 HP.
func take_damage(amount: int, _critical: bool = false) -> void:
	if not is_alive() or amount <= 0 or _fused:
		return
	if _absorbing:
		SystemLog.print("%s absorbs the hit." % display_name)
		return
	hp -= amount
	damaged.emit(amount)
	SystemLog.print("%s takes %d damage (%d/%d HP)." % [display_name, amount, maxi(hp, 0), full_hp()])
	if hp <= 0:
		break_apart()


## Rolled damage of a type, through DR and the profile: what a blast or
## a surface does to it.
func injure(raw: int, wound_type: DamageResolver.WoundType, armor_divisor: float = 1.0, ignores_dr: bool = false) -> int:
	var amount: int = DamageResolver.injury(raw, self, wound_type, armor_divisor, false, ignores_dr, null, true)
	take_damage(amount)
	return amount


## Fire is touching it (a fire hit, a blast, burning ground). Called
## before that fire's damage lands, so a break from it is a blast.
func heat(by: Unit = null) -> void:
	_heated = true
	_blame(by)


## Fire has reached it and it is still standing: one with an explosion
## goes off now, whatever HP it has left (BG3's barrel). Others are
## untouched; the fire's own damage is all they take.
func ignite(by: Unit = null) -> void:
	if explosion == null or not is_alive():
		return
	_heated = true
	_blame(by)
	break_apart()


## A unit's attack of element is about to land on it (UnitCombat):
## before its damage, so an absorbed element does none and fire's break
## is a blast.
func element_reaching(element: Surface.Element, by: Unit = null) -> void:
	_absorbing = absorbs.has(element)
	if element == Surface.Element.FIRE:
		heat(by)


## The same attack has landed: fire sets off an explosive one still
## standing; a prop still standing hears element_hit.
func element_reached(element: Surface.Element, by: Unit = null) -> void:
	_absorbing = false
	if not is_alive():
		return
	element_hit.emit(element, by if is_instance_valid(by) else null)
	if element == Surface.Element.FIRE:
		ignite(by)


## A blast has reached it (AbilityRunner): one with an explosion goes off
## FUSE_SECONDS later, so a row goes up one after another and never in
## the one frame. Until then nothing hurts it.
func light_fuse(by: Unit = null) -> void:
	if explosion == null or not is_alive():
		return
	# Already lit by a blast nobody set off: it is still this one's act.
	_blame(by)
	if _fused:
		return
	_fused = true
	get_tree().create_timer(FUSE_SECONDS).timeout.connect(_fuse_out)


func _fuse_out() -> void:
	_fused = false
	ignite()


## by hit it (DamageEffect and its kin): if it breaks, it is on them.
func struck_by(by: Unit) -> void:
	_blame(by)


func _blame(by: Unit) -> void:
	if is_instance_valid(by):
		set_off_by = by


## The world box round the prop's collision shapes - what the grid baked,
## what a blast reaches and a reach is measured to.
func box() -> AABB:
	# Out of the tree it has no transform: the box it had when it broke,
	# for what lands after (a fire bolt lighting where it stood).
	if _broken or not is_inside_tree():
		return _last_box
	var p := prop()
	if p is MovableProp:
		return (p as MovableProp).grid_aabb()
	var result := AABB(global_position, Vector3.ZERO)
	if p:
		for child in p.get_children():
			if child is CollisionShape3D and child.shape != null:
				result = result.merge(child.global_transform * child.shape.get_debug_mesh().get_aabb())
	return result


## Where a shot at it lands: the middle of the box.
func aim_point() -> Vector3:
	return box().get_center()


## The floor under its middle, for what touches the ground (a fire bolt
## lighting what it struck).
func ground_point() -> Vector3:
	var b := box()
	return Vector3(b.get_center().x, b.position.y, b.get_center().z)


## The box's point nearest point.
func closest_point(point: Vector3) -> Vector3:
	var b := box()
	return point.clamp(b.position, b.end)


## The gap from unit's body to the box: the distance a reach or a range is
## measured across, as Unit.edge_distance_to is between two bodies.
func gap_from(unit: Unit) -> float:
	var body: UnitBody = unit.body_shape()
	var middle: Vector3 = (body.column_low() + body.column_high()) * 0.5
	return body.distance_to_point(closest_point(middle))


## The rule for 0 HP: see the header.
func break_apart() -> void:
	if _broken:
		return
	var p := prop()
	var was: AABB = box()
	_last_box = was
	_broken = true
	var root: Node = _world_root()
	var parent: Node = p.get_parent() if p else null
	var hole: Pit = Space.pit(Space.of(p)) # what it spills lies in the pit it stood in
	# The area it stands in, not the one in focus: a chained barrel can go
	# off after the view has moved elsewhere.
	var area: AreaDefinition = WorldManager.area_of(p) if p else null
	if area == null:
		area = WorldManager.current_area()
	if p and "persistent_id" in p and p.persistent_id != &"" and area:
		AreaState.mark_removed(area.id, p.persistent_id)
	SystemLog.print("%s breaks." % display_name)
	if p and is_instance_valid(set_off_by):
		CrimeManager.laid_hands(CrimeManager.BREAK, set_off_by, p)
	broken.emit()
	# While the prop is still in the tree: the blast needs its world.
	if _heated and explosion:
		SystemLog.print("%s explodes!" % display_name)
		AbilityRunner.play(explosion, self, was.get_center())
		AbilityRunner.run_at(explosion, p if p else self, was.get_center(),
				set_off_by if is_instance_valid(set_off_by) else null, "The blast")
	var spill_at: Vector3 = ground_point() if spill and p and not (_heated and explosion) else Vector3.INF
	if parent:
		if leaves_debris:
			_spawn_debris(parent, was)
		_drop_contents(parent, was)
	if p:
		# Out of the tree first, so the re-bake no longer sees it.
		p.get_parent().remove_child(p)
		NavigationGrid.invalidate_region(root, was)
		p.queue_free()
	# After the prop is gone from the nav grid: a spill covers the floor
	# the grid says is walkable (SurfaceManager._spill), which the prop
	# stood on. Its parent is still in the world to place it.
	if spill_at != Vector3.INF and parent and parent.is_inside_tree():
		SurfaceManager.spawn(spill, spill_at, spill_radius, hole if hole else parent)


func _world_root() -> Node:
	var p := prop()
	var ctx: WorldContext = WorldManager.context_for(p if p else self)
	if ctx and ctx.world_root and ctx.contains(p if p else self):
		return ctx.world_root
	return p if p else self


## How far from the middle of where it stood its contents land.
const SPILL_RING: float = 0.35

## What the prop's StashComponent held, thrown out onto the ground where
## it stood: each item lies there by itself (GroundItem), a carried crate
## or body as itself (Carried.put_down). Rolled first if it never was, so
## a crate broken unopened still drops its loot.
## Broken while its Lock is still locked, the contents suffer (forcing it
## is the worse way in): what would shatter if thrown (ItemDefinition.
## shatter, a potion) is destroyed, and the rest drops a rarity
## (LootRoller.downgrade).
func _drop_contents(_parent: Node, was: AABB) -> void:
	var p := prop()
	var stash: StashComponent = StashComponent.find_on(p)
	if stash == null:
		return
	stash.roll_loot()
	var items: Array[ItemInstance] = []
	items.assign(stash.inventory.get_container().items())
	if items.is_empty():
		return
	var lock := Lock.find_on(p)
	if lock and lock.locked:
		items = _forced_open(items)
	var world: Node = WorldManager.world_of(p)
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	# What falls out of an owned container is still its owner's.
	var whose := Owned.owner_of(p)
	var middle := Vector3(was.get_center().x, was.position.y, was.get_center().z)
	var turn: float = randf() * TAU
	for i in items.size():
		var angle: float = turn + TAU * i / items.size()
		var at: Vector3 = middle
		if items.size() > 1:
			at += Vector3(sin(angle), 0.0, cos(angle)) * minf(SPILL_RING, maxf(was.size.x, was.size.z) * 0.5)
		# The ground under it, past the prop itself (still in the tree).
		var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * (was.size.y + 0.1), at + Vector3.DOWN * 2.0, Space.solid(Space.of(p)))
		query.exclude = [p.get_rid()] if p is CollisionObject3D else []
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty() and not hit.collider is Unit:
			at.y = hit.position.y
		stash.inventory.get_container().remove(items[i])
		if whose != &"" and items[i].owner_id == &"":
			items[i].owner_id = whose
		if items[i].carried:
			items[i].carried.put_down(world, at, Space.of(p))
		else:
			GroundItem.spawn(items[i], world, (world as Node3D).to_local(at) if world is Node3D else at, angle, p)


## What is left of `items` after their locked container was broken open,
## with a line in the log for what was lost.
func _forced_open(items: Array[ItemInstance]) -> Array[ItemInstance]:
	var kept: Array[ItemInstance] = []
	var smashed: int = 0
	var worse: int = 0
	for item in items:
		if item.carried == null and item.definition and item.definition.shatter:
			smashed += item.count
			continue
		if item.carried == null and LootRoller.downgrade(item):
			worse += 1
		kept.append(item)
	if smashed > 0 or worse > 0:
		var parts: Array[String] = []
		if smashed > 0:
			parts.append("%d smashed" % smashed)
		if worse > 0:
			parts.append("%d damaged" % worse)
		SystemLog.print("Breaking the %s open ruins what it held: %s." % [display_name.to_lower(), ", ".join(parts)])
	return kept


## Pieces the size of a slat, thrown out a little from where it stood,
## that fall and then freeze. Physics only among themselves and the
## world: they block nothing and the grid never sees them.
func _spawn_debris(parent: Node, was: AABB) -> void:
	var color: Color = debris_color if debris_color.a > 0.0 else _prop_color()
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	var span: float = maxf(was.size.x, was.size.z)
	var piece_size := Vector3(span * 0.6, maxf(span * 0.06, 0.02), maxf(span * 0.15, 0.04))
	var centre: Vector3 = was.get_center()
	var pieces: Array[RigidBody3D] = []
	for i in DEBRIS_PIECES:
		var body := RigidBody3D.new()
		body.name = "Debris%d" % i
		body.collision_layer = Corpse.BODY_LAYER
		body.collision_mask = Space.mask_in(Space.of(prop()), Corpse.WORLD_MASK) | Corpse.BODY_LAYER
		body.mass = maxf(weight() / DEBRIS_PIECES * 0.45, 0.1)
		var shape := CollisionShape3D.new()
		var cube := BoxShape3D.new()
		cube.size = piece_size
		shape.shape = cube
		body.add_child(shape)
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = piece_size
		box_mesh.material = material
		mesh.mesh = box_mesh
		body.add_child(mesh)
		parent.add_child(body)
		var angle: float = TAU * i / DEBRIS_PIECES
		var out := Vector3(cos(angle), 0, sin(angle))
		body.global_position = centre + out * span * 0.2 + Vector3(0, (i % 3) * piece_size.y * 2.0, 0)
		body.rotation = Vector3(0, angle, (i % 2) * 0.4)
		body.linear_velocity = out * 1.5 + Vector3(0, 1.5, 0)
		body.angular_velocity = Vector3(out.z, 0, -out.x) * 4.0
		pieces.append(body)
	var tree := parent.get_tree()
	if tree:
		tree.create_timer(DEBRIS_SETTLE_SECONDS).timeout.connect(func():
			for body in pieces:
				if is_instance_valid(body):
					body.freeze = true)


func _prop_color() -> Color:
	var p := prop()
	if p:
		for mesh: MeshInstance3D in p.find_children("*", "MeshInstance3D", true, false):
			var material: Material = mesh.get_active_material(0)
			if material is StandardMaterial3D:
				return (material as StandardMaterial3D).albedo_color
	return Color(0.45, 0.32, 0.2)
