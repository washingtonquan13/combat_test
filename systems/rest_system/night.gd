class_name Night
extends RefCounted
## One night's rest, owned by the rest system (see docs/systems/rest.md):
## what each member did with it and what it gave back. Pure rules, no
## scene: Rest.sleep builds one, the night screen (night_screen.gd) shows
## its odds, resolve() rolls it.
##
## GURPS-shaped. Sleep gives FP back whole. HP comes back as a share of
## the bed's (BED_SHARE), plus a natural recovery roll against HT: made,
## another RECOVERY_SHARE; a critical, all of it. A member who works
## through the night instead takes half the bed's share, no recovery roll,
## and half their missing FP. Jobs:
## - Tend wounds: a Medicine roll; made, every sleeper's HT roll is at
##   +TEND_BONUS (twice that on a critical, minus it on a critical failure).
##   With several tending, the best result counts.
## - Cook: a Survival roll; made, the party is Well Fed for its next fight
##   (Rest.FED_FLAG). Only with supplies at camp: an inn serves the meal,
##   and a hungry night has nothing to cook.
## The Downed can only sleep.
## - Keep watch: a Perception roll, against an ambush only. Spotted, the
##   party is roused before it reaches the camp: nobody has slept yet, and
##   the night is to be taken again once it is beaten. Unspotted, the
##   night is cut short (INTERRUPTED_SHARE of everything) and the fight
##   comes after.

const SLEEP := &"sleep"
const TEND := &"tend"
const COOK := &"cook"
const WATCH := &"watch"

const JOB_NAMES := {SLEEP: "Sleep", TEND: "Tend wounds", COOK: "Cook", WATCH: "Keep watch"}
const JOB_SKILLS := {TEND: "Medicine", COOK: "Survival", WATCH: "Perception"}
const JOB_HINTS := {
	SLEEP: "Sleeps the night through: FP back whole, and a roll against HT for more HP.",
	TEND: "Medicine. Made, every sleeper's recovery roll is easier. Works the night: recovers less.",
	COOK: "Survival. Made, the party is Well Fed through its next fight. Works the night: recovers less.",
	WATCH: "Perception. Spots an ambush before it reaches the camp. Works the night: recovers less.",
}

## Of each member's HP maximum, what a night in each bed gives back.
const BED_SHARE := {&"camp": 0.5, &"hungry": 0.25, &"inn": 0.75}
const BED_NAMES := {&"camp": "a bedroll", &"hungry": "a bedroll, hungry", &"inn": "a bed at the inn"}
## Of the HP maximum, what a made recovery roll adds.
const RECOVERY_SHARE := 0.25
## What a made Medicine roll adds to every sleeper's HT roll.
const TEND_BONUS := 2
## A night broken by an unspotted ambush gives back this share of everything.
const INTERRUPTED_SHARE := 0.5

## Unit -> job id. Anyone missing sleeps.
var jobs: Dictionary = {}
## &"camp", &"hungry" or &"inn".
var bed: StringName = &"camp"
## Whether an ambush is coming tonight; only a watch can see it.
var ambush: bool = false


func _init(sleepers: Array[Unit] = [], bed_kind: StringName = &"camp", ambushed := false) -> void:
	bed = bed_kind
	ambush = ambushed
	for unit in sleepers:
		jobs[unit] = SLEEP


## The jobs on offer in this bed.
func offered() -> Array[StringName]:
	var out: Array[StringName] = [SLEEP, TEND]
	if bed == &"camp":
		out.append(COOK)
	if bed != &"inn":
		out.append(WATCH)
	return out


## The jobs a member can take: the bed's, or only Sleep for the Downed.
func offered_to(unit: Unit) -> Array[StringName]:
	if unit.is_downed():
		return [SLEEP]
	return offered()


## What a member does tonight. The Downed sleep, whatever was picked.
func job_of(unit: Unit) -> StringName:
	var job: StringName = jobs.get(unit, SLEEP)
	return job if job in offered_to(unit) else SLEEP


## A member's level in the skill a job rolls, or -1 when they can't use it.
static func skill_of(unit: Unit, job: StringName) -> int:
	if not JOB_SKILLS.has(job):
		return -1
	var result: SkillCheckResult = SkillCalculator.get_skill_level(unit.character, JOB_SKILLS[job])
	return result.skill_level if result.can_use_skill else -1


## The chance a job's roll is made, 0..1; 1 for Sleep.
static func odds(unit: Unit, job: StringName) -> float:
	if job == SLEEP:
		return 1.0
	var level := skill_of(unit, job)
	return SuccessRoll.chances(level).success if level >= 0 else 0.0


## The HT roll a sleeper makes, with this night's tending in.
func recovery_target(unit: Unit, tend_bonus: int) -> int:
	return floori(unit.get_stat(StatIds.HT)) + tend_bonus


## Rolls the night and puts the pools back. Returns what happened:
## {"spotted": bool, "interrupted": bool, "fed": bool, "lines": [String]}.
## spotted: the watch saw an ambush coming, and nothing was restored or
## eaten. interrupted: it came unseen, after a cut-short night. Either
## way the fight is the caller's.
func resolve(rng: RandomNumberGenerator = null) -> Dictionary:
	var lines: Array[String] = []
	var spotted := false
	var fed := bed == &"inn"
	# Each tender's result; the best of them counts, so order never matters.
	var tends: Array[int] = []
	for unit: Unit in _living():
		var job := job_of(unit)
		if job == SLEEP:
			continue
		var level := skill_of(unit, job)
		var roll: Dictionary = SuccessRoll.roll_vs(level, rng) if level >= 0 else {"success": false,
			"critical_success": false, "critical_failure": false, "roll": 0, "target": level}
		var who := LogFormat.unit_name(unit)
		var outcome := _outcome(roll)
		match job:
			TEND:
				if roll.critical_success:
					tends.append(TEND_BONUS * 2)
				elif roll.success:
					tends.append(TEND_BONUS)
				elif roll.critical_failure:
					tends.append(-TEND_BONUS)
				else:
					tends.append(0)
				lines.append("%s tends the wounds (%s)." % [who, outcome])
			COOK:
				fed = fed or roll.success
				lines.append("%s cooks (%s)%s." % [who, outcome,
					", and the party eats well" if roll.success else ""])
			WATCH:
				if ambush:
					spotted = spotted or roll.success
				lines.append("%s keeps watch (%s)." % [who, outcome])
	var tend: int = tends.max() if not tends.is_empty() else 0
	if spotted:
		return {"spotted": true, "interrupted": false, "fed": false, "lines": lines}
	var interrupted := ambush and not spotted
	var share := INTERRUPTED_SHARE if interrupted else 1.0
	for unit: Unit in _living():
		lines.append(_restore(unit, tend, share, rng))
	return {"spotted": spotted, "interrupted": interrupted, "fed": fed, "lines": lines}


func _living() -> Array[Unit]:
	var out: Array[Unit] = []
	for unit: Unit in jobs:
		if is_instance_valid(unit) and unit.is_alive():
			out.append(unit)
	return out


func _restore(unit: Unit, tend: int, share: float, rng: RandomNumberGenerator) -> String:
	var worked := job_of(unit) != SLEEP
	var hp_top := floori(unit.get_stat(StatIds.HP))
	var fp_top := floori(unit.get_stat(StatIds.FP))
	var fp_missing := maxi(0, fp_top - unit.get_pool(StatIds.FP))
	var hp_missing := maxi(0, hp_top - unit.get_pool(StatIds.HP))
	var base: float = BED_SHARE.get(bed, 0.5) * (0.5 if worked else 1.0)
	var hp := ceili(hp_top * base)
	var note := ""
	if not worked:
		var roll := SuccessRoll.roll_vs(recovery_target(unit, tend), rng)
		if roll.critical_success:
			hp = hp_missing
			note = ", HT critical"
		elif roll.success:
			hp += ceili(hp_top * RECOVERY_SHARE)
			note = ", HT made"
		else:
			note = ", HT failed"
	var fp := fp_missing if not worked else ceili(fp_missing * 0.5)
	if bed == &"hungry" and not worked:
		fp = mini(fp_missing, ceili(fp_top * 0.5))
	hp = mini(hp_missing, ceili(hp * share))
	fp = mini(fp_missing, ceili(fp * share))
	if hp > 0:
		unit.heal(hp)
	if fp > 0:
		unit.restore_pool(StatIds.FP, fp)
	return "%s: +%d HP, +%d FP%s." % [LogFormat.unit_name(unit), hp, fp, note]


static func _outcome(roll: Dictionary) -> String:
	if roll.get("critical_success", false):
		return "critical success"
	if roll.get("critical_failure", false):
		return "critical failure"
	return "made" if roll.get("success", false) else "failed"
