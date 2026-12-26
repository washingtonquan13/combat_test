class_name Hidden
extends Node
## Drop this under a prop to hide it (BG3's hidden stashes, secret levers,
## traps): until the party finds it, the prop is scenery. No hover, no
## right-click menu, no drag, no attack target (InteractableProp.
## get_interactions and GroundClickTarget.resolve_cursor ask conceals()),
## though it still works: a trap still fires.
##
## Finding it is automatic, never a Search action: every SCAN_INTERVAL,
## each living party member in this prop's world within `radius` and with
## a clear line of sight to it rolls once. Secrets roll Perception; traps
## roll Perception-based Traps (Traps - IQ + Per, GURPS's rule for
## spotting a trap). `modifier` makes it harder (negative) or easier.
## A member who fails never rolls for this thing again; a success finds
## it for the whole party. Every roll, failed ones too, goes to the log;
## only a success shows over the finder's head, and the prop then glows
## for GLOW_SECONDS in the outline pass (blue for a secret, orange for a
## trap).
##
## Saved through the prop's persistent_id, as Lock and StashComponent are:
## WorldManager records every direct child with save_state(). Who has
## tried is kept by Progression.member_id.

signal found_by(finder: Unit)

enum Kind { SECRET, TRAP }

const SCAN_INTERVAL: float = 0.2
const GLOW_SECONDS: float = 2.5
const SECRET_COLOR := Color(0.35, 0.65, 1.0)
const TRAP_COLOR := Color(1.0, 0.55, 0.15)
const PERCEPTION := "Perception"
const TRAPS := "Traps"

@export var kind: Kind = Kind.SECRET
## Added to the roll's target: -4 is well hidden, +2 barely.
@export var modifier: int = 0
## Metres from the prop within which the party rolls.
@export var radius: float = 4.5
## What the finder calls it, e.g. "a hidden stash".
@export var description: String = "something hidden"
@export var found: bool = false

## Member ids that have rolled for this already.
var _tried: Dictionary = {}
var _elapsed: float = 0.0


static func find_on(node: Node) -> Hidden:
	if node == null:
		return null
	for child in node.get_children():
		if child is Hidden:
			return child
	return null


## Whether `node` is hidden from the party now.
static func conceals(node: Object) -> bool:
	if not node is Node:
		return false
	var hidden := find_on(node as Node)
	return hidden != null and not hidden.found


func _ready() -> void:
	set_physics_process(not found)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < SCAN_INTERVAL:
		return
	_elapsed = 0.0
	scan()


## One sweep: every party member in reach who hasn't rolled, rolls.
## Public so tests can force one.
func scan() -> void:
	var prop := get_parent() as Node3D
	if found or prop == null or not prop.is_inside_tree() or CinematicDirector.is_active():
		return
	for unit in UnitQuery.living_units(get_tree()):
		if found:
			return
		if can_roll(unit):
			roll(unit)


func can_roll(unit: Unit) -> bool:
	var prop := get_parent() as Node3D
	if not unit.is_player_controlled() or unit.is_downed() or has_tried(unit):
		return false
	if unit.get_world_3d() != prop.get_world_3d():
		return false
	if unit.global_position.distance_to(prop.global_position) > radius:
		return false
	# Where it is, seen from here, has to be the space it is in.
	if Space.of_point(prop.global_position, unit) != Space.of(prop):
		return false
	var exclude: Array = []
	if prop is CollisionObject3D:
		exclude.append((prop as CollisionObject3D).get_rid())
	return LineOfSight.has_clear_shot_to_point(unit, prop.global_position, 1, NAN, exclude)


func has_tried(unit: Unit) -> bool:
	return _tried.has(_member_id(unit))


## Progression.member_id, looked up at run time: naming the autoload here
## would make a preload cycle (Progression's table -> abilities -> Unit ->
## InteractableProp -> Hidden -> Progression).
func _member_id(unit: Unit) -> StringName:
	return get_tree().root.get_node(^"Progression").member_id(unit)


## The skill's name as the log shows it.
func skill_label() -> String:
	return PERCEPTION if kind == Kind.SECRET else "%s (%s)" % [PERCEPTION, TRAPS]


## The number `unit` rolls against.
func target_for(unit: Unit) -> int:
	var c: Character = unit.character
	var perception: SkillCheckResult = SkillCalculator.get_skill_level(c, PERCEPTION)
	var per: int = perception.skill_level if perception.can_use_skill else unit.get_attribute_value(&"Per")
	if kind == Kind.SECRET:
		return per + modifier
	var traps: SkillCheckResult = SkillCalculator.get_skill_level(c, TRAPS)
	var traps_level: int = traps.skill_level if traps.can_use_skill else 0
	return traps_level - unit.get_attribute_value(&"IQ") + per + modifier


## `unit` rolls once; true if it found the thing.
func roll(unit: Unit, rng: RandomNumberGenerator = null) -> bool:
	_tried[_member_id(unit)] = true
	var result: Dictionary = SuccessRoll.roll_vs(target_for(unit), rng)
	var verdict: String = "[b]spots %s[/b]" % description if result.success else "notices nothing"
	SystemLog.print("%s rolls %s: %d vs %d, %s." % [LogFormat.unit_name(unit), skill_label(),
			result.roll, result.target, verdict])
	if result.success:
		reveal(unit)
	return result.success


## Found: interactable from now on. finder (if any) remarks on it overhead
## (a bark; the roll itself is in the log) and the prop glows.
func reveal(finder: Unit = null) -> void:
	if found:
		return
	found = true
	set_physics_process(false)
	if finder:
		Barks.say(finder, &"found_trap" if kind == Kind.TRAP else &"found_secret")
	glow()
	found_by.emit(finder)


## Outlines the prop for GLOW_SECONDS.
func glow() -> void:
	var prop := get_parent()
	if prop == null or not prop.is_inside_tree():
		return
	var color: Color = SECRET_COLOR if kind == Kind.SECRET else TRAP_COLOR
	var meshes: Array[MeshInstance3D] = []
	for node in prop.find_children("*", "MeshInstance3D", true, false):
		if UnitOutline.mark(node as MeshInstance3D, color, UnitOutline.covers_whole(node as MeshInstance3D)):
			meshes.append(node as MeshInstance3D)
	get_tree().create_timer(GLOW_SECONDS).timeout.connect(func() -> void:
		for mesh in meshes:
			if is_instance_valid(mesh):
				UnitOutline.unmark(mesh))


func save_state() -> Dictionary:
	return {"found": found, "tried": _tried.keys()}


func load_state(state: Dictionary) -> void:
	found = bool(state.get("found", found))
	_tried.clear()
	for id in state.get("tried", []):
		_tried[StringName(id)] = true
	set_physics_process(not found)
