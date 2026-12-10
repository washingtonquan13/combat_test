class_name PickpocketInteraction
extends InteractionOption
## "Pickpocket" (BG3's): lift something a unit carries but does not wear
## (its UnitPockets), one item at a time, from PickpocketWindow.
##
## Offered on a living, conscious unit outside the party, out of a fight,
## to a party member who is sneaking within touch reach (`reach`, body to
## body). Sneaking out of a fight already means unseen: DetectionManager
## stands a sneaker up the moment anyone spots it (a hostile starts a
## fight instead), so a sneaker still sneaking has not been caught by this
## unit.
##
## Each lift is a GURPS Quick Contest, rolled at once with no wheel and
## logged: the thief's Sleight of Hand (GURPS's own skill for picking a
## pocket; DX-6 by default), less one per bag cell the item takes past the
## first (size_penalty), against the victim's Perception. The verdict is
## DetectionManager.sneaker_hides (criticals count, a tie goes to the
## thief), and the chance the window shows is SuccessRoll.contest_chance
## over that same verdict. Won: the item goes into the party bag. Lost:
## the victim catches the thief (DetectionManager.catch_in_the_act: it
## notices it, and the thief stands up and comes out of hiding) and turns
## on it the way an attacked unit does (caught()).

const PATH := "res://data/interactions/pickpocket.tres"
const SKILL := "Sleight of Hand"


func is_available(actor: Unit, target) -> bool:
	return target is Unit and can_pick(actor, target)


func springs_traps() -> bool:
	return false


func execute(actor: Unit, target) -> void:
	var victim := target as Unit
	if victim == null or not can_pick(actor, victim):
		return
	if not in_reach(actor, victim):
		SystemLog.print("%s is too far away to reach %s's pockets." % [LogFormat.unit_name(actor), LogFormat.unit_name(victim)])
		return
	# Another screen holding input (a conversation, a trade) comes first.
	if not UIStack.can_open() or GameMode.input_is_taken():
		return
	PickpocketWindow.open_on(actor, victim)


## Whether thief may go through victim's pockets now: a party member
## sneaking out of a fight, free to act, and a living, conscious victim
## outside the party, not in a fight either.
static func can_pick(thief: Unit, victim: Unit) -> bool:
	if not is_instance_valid(thief) or not is_instance_valid(victim) or thief == victim:
		return false
	if not thief.is_player_controlled() or not thief.is_sneaking() or thief.in_combat() \
			or not thief.is_alive() or thief.is_downed() or thief.status_prevents_turn():
		return false
	return victim.is_alive() and not victim.is_downed() and not victim.is_asleep() \
			and not victim.is_player_controlled() and not PartyManager.is_member(victim) \
			and not victim.in_combat()


## Sleight of Hand, or 0 for a thief who can't use it (only a critical
## success, 3 or 4, beats that).
static func skill_of(thief: Unit) -> int:
	var result: SkillCheckResult = SkillCalculator.get_skill_level(thief.character, SKILL)
	return result.skill_level if result.can_use_skill else 0


## One per bag cell past the first: a ring is free, a 2x3 sword is -5.
static func size_penalty(item: ItemInstance) -> int:
	var cells: Vector2i = item.size()
	return maxi(cells.x * cells.y - 1, 0)


## What the thief rolls against to lift item.
static func target_for(thief: Unit, item: ItemInstance) -> int:
	return skill_of(thief) - size_penalty(item)


static func perception_of(victim: Unit) -> int:
	return floori(victim.get_stat(StatIds.PER))


## The exact chance, 0..1, that thief lifts item from victim: the same
## contest steal() rolls.
static func chance(thief: Unit, victim: Unit, item: ItemInstance) -> float:
	return SuccessRoll.contest_chance(target_for(thief, item), perception_of(victim),
			func(a: Dictionary, b: Dictionary) -> bool: return _thief_wins(a, b))


## The contest's verdict on the two rolls (DetectionManager's Stealth rule).
static func _thief_wins(thief_roll: Dictionary, victim_roll: Dictionary) -> bool:
	return DetectionManager.sneaker_hides(thief_roll, victim_roll)


## Thief tries to lift item from victim's pockets, rolled now and logged.
## True when it is taken and in the party bag. False, and nothing taken,
## when the contest is lost (the thief is caught), when the bag has no
## room, or when the lift can't be tried (item gone, thief seen).
## rng: tests pin the dice; null uses the global generator.
static func steal(thief: Unit, victim: Unit, item: ItemInstance, rng: RandomNumberGenerator = null) -> bool:
	if not can_pick(thief, victim) or not victim.pockets().items().has(item):
		return false
	var bag: ItemContainer = PartyManager.inventory
	if bag.first_free_cell(item) == Vector2i(-1, -1):
		SystemLog.print("The bag has no room for it.")
		return false
	var target: int = target_for(thief, item)
	var mine: Dictionary = SuccessRoll.roll_vs(target, rng)
	var theirs: Dictionary = SuccessRoll.roll_vs(perception_of(victim), rng)
	var won: bool = _thief_wins(mine, theirs)
	SystemLog.print("%s rolls %s%s: %d vs %d; %s rolls Perception: %d vs %d. %s" % [
		LogFormat.unit_name(thief), SKILL, _penalty_text(item), mine.roll, mine.target,
		LogFormat.unit_name(victim), theirs.roll, theirs.target,
		("[b]Lifts %s.[/b]" % item.display_name()) if won else "Caught!",
	])
	if not won:
		caught(thief, victim)
		return false
	victim.pockets().take(item)
	CrimeManager.mark_stolen(item, victim.persistent_id)
	bag.add(item)
	return true


## A lift gone wrong: victim catches thief in the act, and turns on it the
## way a provoked unit does (the escalation TriggerCombatEffect and
## UnitCombat._maybe_trigger_combat use, victim as the instigator): their
## factions go temporarily hostile and a fight starts.
static func caught(thief: Unit, victim: Unit) -> void:
	DetectionManager.catch_in_the_act(victim, thief)
	if not victim.is_hostile_to(thief):
		victim.attacked_non_hostile_unit.emit(victim, thief)
		FactionRelations.escalate_to_temporary_hostile(victim.faction, thief.faction)
	CombatManager.start_combat_from_hostile_act(victim, thief)


static func _penalty_text(item: ItemInstance) -> String:
	var penalty: int = size_penalty(item)
	return "-%d" % penalty if penalty > 0 else ""
