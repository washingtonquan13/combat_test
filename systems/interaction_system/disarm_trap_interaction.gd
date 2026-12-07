class_name DisarmTrapInteraction
extends InteractionOption
## Right-click "Disarm" on a trap the party has found that can still go
## off (BG3's Disarm). Needs a Trap Disarm Toolkit in the party bag and
## rolls the actor's Traps skill on the odds wheel. Success: the trap is
## made safe and shows its broken model; the kit is kept. Failure: the
## kit is used up and the trap goes off on the actor, so there is no
## second try. Reasons it can't are told in the log, as Pick lock does.
##
## Never sets off an ON_USE trap by itself (springs_traps).

const TOOLKIT: ItemDefinition = preload("res://data/items/trap_disarm_toolkit.tres")
const SKILL: String = "Traps"

## Tests seed this; null rolls on the global dice.
var rng: RandomNumberGenerator = null
## One disarm at a time: the wheel only shows one roll.
static var _busy: bool = false


func springs_traps() -> bool:
	return false


func is_available(_actor: Unit, target) -> bool:
	var trap := Trap.find_on(target as Node)
	return trap != null and trap.is_live() and not Hidden.conceals(target)


func execute(actor: Unit, target) -> void:
	var trap := Trap.find_on(target as Node)
	if trap == null or not trap.is_live() or _busy:
		return
	if not PartyManager.inventory.has(TOOLKIT):
		SystemLog.print("No trap disarm toolkit.")
		return
	var skill: SkillCheckResult = SkillCalculator.get_skill_level(actor.character, SKILL)
	if not skill.can_use_skill:
		SystemLog.print("%s has no way to disarm %s." % [LogFormat.unit_name(actor), trap.description])
		return
	# Decided before it is shown: the wheel only plays the roll back.
	var roll: Dictionary = SuccessRoll.roll_vs(skill.skill_level, rng)
	_busy = true
	await SkillCheckWheelPopup.play_roll(SKILL, roll)
	_busy = false
	if not is_instance_valid(trap) or not trap.is_live():
		return
	var who: Unit = actor if is_instance_valid(actor) else null
	var who_name: String = LogFormat.unit_name(who) if who else "Someone"
	if roll.success:
		SystemLog.print("%s rolls %s: %d vs %d, [b]disarms %s[/b]." % [who_name, SKILL, roll.roll, roll.target, trap.description])
		trap.disarm()
		return
	SystemLog.print("%s rolls %s: %d vs %d, fails. The toolkit is spent." % [who_name, SKILL, roll.roll, roll.target])
	PartyManager.inventory.consume(TOOLKIT)
	trap.fire(who)
