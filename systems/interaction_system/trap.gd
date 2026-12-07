class_name Trap
extends Node
## Drop this under a prop to make it a trap (BG3's pressure plates,
## tripwires, trapped chests). When something sets it off it casts its
## `ability` with nobody casting it (AbilityEffect.apply_from): the
## ability's own effects, at `target` (a Marker3D) or at the prop, on
## everyone there whatever their side. It goes off once.
##
## What sets it off is `trigger`:
##   PLATE     a body standing on the plate_size box around the prop;
##   TRIPWIRE  a body's footprint crossing the wire, wire_length long
##             along the prop's own X axis;
##   RADIUS    a body coming within trigger_radius of the prop;
##   ON_USE    someone using the prop (opening a trapped chest): any verb
##             but Examine and Disarm (InteractionOption.springs_traps);
##   LINKED    only another trap's `linked` list.
## Units in flight float over a plate or a wire; any living unit sets it
## off, a goblin as much as the party. Nothing goes off in a cutscene.
## `linked` traps go off with this one, so one plate can fire a row of
## vents; each still goes off only once.
##
## Hidden beside it (kind TRAP) keeps it scenery until someone spots it;
## a trap that goes off is plain to see from then on. Disarmed, the
## `armed` model hides and the `broken` one shows. A trap going off does
## not start a fight: `triggered` is where that would hook in.
##
## Saved through the prop's persistent_id, as Lock and Hidden are.
##
## A live trap the party can see (found, or never hidden) is somewhere the
## party's own routes go round (known_zones, read by UnitMovement): stepping
## into it costs NavigationGrid's AVOID_COST, so a route still crosses it
## when going round is far longer or when it is sent onto it.

signal triggered(by: Unit)

enum Trigger { PLATE, TRIPWIRE, RADIUS, ON_USE, LINKED }

## A wire is crossed by a footprint this close to it.
const WIRE_HALF_WIDTH: float = 0.05
## How high above the prop a body still counts as on the plate or wire.
const REACH_UP: float = 0.6

@export var trigger: Trigger = Trigger.PLATE
@export var plate_size: Vector2 = Vector2(1.0, 1.0)
@export var wire_length: float = 2.0
@export var trigger_radius: float = 1.5
## What it casts: an existing ability whose effects can land with no
## caster (AbilityEffect.can_apply_from).
@export var ability: Ability
## Where it lands, from this node: a Marker3D. Empty: the prop.
@export var target: NodePath
## Other traps that go off with this one: the props carrying them, or the
## Trap nodes themselves.
@export var linked: Array[NodePath] = []
## Shown while it can go off / once disarmed, from this node.
@export var armed: NodePath
@export var broken: NodePath
@export var vfx: PackedScene
@export var vfx_scale: float = 1.0
@export var sound: SfxCue
## What the log calls it, e.g. "a pressure plate".
@export var description: String = "a trap"
@export var fired: bool = false
@export var disarmed: bool = false

## Seconds the VFX is left to play before it is freed.
const VFX_LIFETIME: float = 5.0
## Every Trap, for known_zones.
const GROUP: StringName = &"traps"
## Room left around a trigger when a route goes round it.
const AVOID_MARGIN: float = 0.15


static func find_on(node: Node) -> Trap:
	if node == null:
		return null
	if node is Trap:
		return node
	for child in node.get_children():
		if child is Trap:
			return child
	return null


## Someone used prop (InteractionApproach): its ON_USE trap goes off.
static func sprung_by_use(prop: Node, actor: Unit) -> void:
	var trap := find_on(prop)
	if trap and trap.trigger == Trigger.ON_USE:
		trap.fire(actor)


func _ready() -> void:
	add_to_group(GROUP)
	if ability:
		for effect in ability.effects:
			if effect and not effect.can_apply_from():
				push_warning("Trap %s: %s does nothing without a caster" % [get_path(), effect.get_script().resource_path.get_file()])
	_show_state()


## Whether it can still go off.
func is_live() -> bool:
	return not fired and not disarmed


func _physics_process(_delta: float) -> void:
	if not is_live() or trigger in [Trigger.ON_USE, Trigger.LINKED]:
		set_physics_process(false)
		return
	var prop := get_parent() as Node3D
	if prop == null or not prop.is_inside_tree() or CinematicDirector.is_active():
		return
	var world: World3D = prop.get_world_3d()
	for unit in UnitQuery.living_units(get_tree()):
		if unit.get_world_3d() == world and sets_off(unit):
			fire(unit)
			return


## Whether unit, where it stands now, sets this trap off.
func sets_off(unit: Unit) -> bool:
	var prop := get_parent() as Node3D
	var local: Vector3 = prop.global_transform.affine_inverse() * unit.global_position
	match trigger:
		Trigger.RADIUS:
			return unit.body_shape().distance_to_point(prop.global_position) <= trigger_radius
		Trigger.PLATE:
			if unit.is_flying() or local.y > REACH_UP or local.y < -REACH_UP:
				return false
			var r: float = unit.radius
			return absf(local.x) <= plate_size.x * 0.5 + r * 0.5 and absf(local.z) <= plate_size.y * 0.5 + r * 0.5
		Trigger.TRIPWIRE:
			if unit.is_flying() or local.y > REACH_UP or local.y < -REACH_UP:
				return false
			var half: Vector3 = prop.global_transform.basis.x.normalized() * wire_length * 0.5
			var a: Vector3 = prop.global_position - half
			var b: Vector3 = prop.global_position + half
			return unit.body_shape().ground_distance_to_segment(Vector2(a.x, a.z), Vector2(b.x, b.z)) <= WIRE_HALF_WIDTH
	return false


## The places unit's route should go round: every live trap in its world
## the party can see. Vector4s (x, y, z, radius) for NavigationGrid.find_path.
static func known_zones(unit: Unit) -> Array:
	var zones: Array = []
	if unit == null or not unit.is_inside_tree():
		return zones
	var world: World3D = unit.get_world_3d()
	for node in unit.get_tree().get_nodes_in_group(GROUP):
		var trap := node as Trap
		var prop := trap.get_parent() as Node3D if trap else null
		if prop == null or not prop.is_inside_tree() or prop.get_world_3d() != world:
			continue
		if not trap.is_live() or Hidden.conceals(prop):
			continue
		zones.append_array(trap.avoid_zones(unit))
	return zones


## Circles, as Vector4 (x, y, z, radius), that hold every spot unit's centre
## could stand and set this off.
func avoid_zones(unit: Unit) -> Array:
	var prop := get_parent() as Node3D
	var r: float = unit.radius + AVOID_MARGIN
	var at: Vector3 = prop.global_position
	match trigger:
		Trigger.RADIUS:
			return [Vector4(at.x, at.y, at.z, trigger_radius + r)]
		Trigger.PLATE:
			if unit.is_flying():
				return []
			return [Vector4(at.x, at.y, at.z, plate_size.length() * 0.5 + r * 0.5 + AVOID_MARGIN)]
		Trigger.TRIPWIRE:
			if unit.is_flying():
				return []
			# Beads along the wire, close enough that no gap opens between.
			var half: Vector3 = prop.global_transform.basis.x.normalized() * wire_length * 0.5
			var reach: float = r + WIRE_HALF_WIDTH
			var count: int = maxi(1, ceili(wire_length / reach)) + 1
			var zones: Array = []
			for i in count:
				var p: Vector3 = (at - half).lerp(at + half, float(i) / float(count - 1))
				zones.append(Vector4(p.x, p.y, p.z, reach))
			return zones
	return []


## Where the ability lands.
func landing_point() -> Vector3:
	var marker := get_node_or_null(target) as Node3D if not target.is_empty() else null
	if marker:
		return marker.global_position
	return (get_parent() as Node3D).global_position


## Goes off: by is who set it off (null for a linked trap's own chain).
func fire(by: Unit = null) -> void:
	if not is_live():
		return
	fired = true
	set_physics_process(false)
	var prop := get_parent() as Node3D
	if prop == null or not prop.is_inside_tree():
		return
	if by:
		SystemLog.print("%s sets off %s!" % [LogFormat.unit_name(by), description])
	else:
		SystemLog.print("%s goes off!" % description.capitalize())
	var hidden := Hidden.find_on(prop)
	if hidden:
		hidden.reveal()
	var point: Vector3 = landing_point()
	_play(prop, point)
	if ability:
		for effect in ability.effects:
			if effect == null or not effect.can_apply_from():
				continue
			var result: Dictionary = effect.apply_from(prop, point, ability)
			for entry in result.get("affected", []):
				if is_instance_valid(entry.unit):
					SystemLog.print("%s hits %s for %d." % [description.capitalize(), LogFormat.unit_name(entry.unit), entry.damage])
	triggered.emit(by)
	for path in linked:
		var other := find_on(get_node_or_null(path))
		if other and other != self:
			other.fire(null)


## Made safe (step 3's Disarm): it never goes off, and shows broken.
func disarm() -> void:
	if not is_live():
		return
	disarmed = true
	set_physics_process(false)
	_show_state()


func _show_state() -> void:
	var armed_node := get_node_or_null(armed) as Node3D if not armed.is_empty() else null
	var broken_node := get_node_or_null(broken) as Node3D if not broken.is_empty() else null
	if armed_node:
		armed_node.visible = not disarmed
	if broken_node:
		broken_node.visible = disarmed


func _play(prop: Node3D, point: Vector3) -> void:
	var parent: Node = prop.get_parent()
	if sound:
		sound.play(parent, point)
	if vfx == null:
		return
	var instance: Node = vfx.instantiate()
	if instance is Node3D:
		(instance as Node3D).scale = Vector3.ONE * vfx_scale
	parent.add_child(instance)
	if instance is Node3D:
		(instance as Node3D).global_position = point
	get_tree().create_timer(VFX_LIFETIME).timeout.connect(func() -> void:
		if is_instance_valid(instance):
			instance.queue_free())


func save_state() -> Dictionary:
	return {"fired": fired, "disarmed": disarmed}


func load_state(state: Dictionary) -> void:
	fired = bool(state.get("fired", fired))
	disarmed = bool(state.get("disarmed", disarmed))
	set_physics_process(is_live())
	if is_node_ready():
		_show_state()
