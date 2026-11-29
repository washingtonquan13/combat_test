class_name TerminalHack
extends Resource
## A password lock on a Terminal (Terminal.hack): until it is broken the
## screen shows a memory dump to hack instead of its menu. The rule is
## Fallout 3 / New Vegas's word game (TerminalHackRun plays one sitting):
## one of the words in the dump is the password, each wrong guess costs an
## attempt and says how many letters sat in the right place, and a run of
## brackets with nothing but symbols between them removes a dud or gives
## the attempts back.
##
## The tier gates who may try, as Lock.tier does: the hacker needs
## Hacking at TIER_SKILL. It also sets the word length. Skill over the
## requirement thins the dump out: fewer words to choose between.
##
## The result is story state, through FlagManager like TerminalExam's:
## "<flag>/hacked" once broken (the menu opens straight away after that)
## and "<flag>/locked" after the last attempt fails, which shuts the
## terminal for good. Walking away with attempts left voids the sitting:
## the next one is a new dump with the attempts back, as in Fallout. With
## no flag, a break lasts until the Terminal is freed and a lockout too.

## Fallout's five difficulties, the same as Lock.Tier.
enum Tier { VERY_EASY, EASY, AVERAGE, HARD, VERY_HARD }

const TIER_NAMES := ["Very easy", "Easy", "Average", "Hard", "Very hard"]
## Hacking needed to try each tier: Lock's ladder (anyone, competent 8,
## professional 11, expert 14, master 17).
const TIER_SKILL := [0, 8, 11, 14, 17]
## The password's length per tier, shortest and longest.
const WORD_LENGTHS := [Vector2i(4, 5), Vector2i(6, 7), Vector2i(8, 9), Vector2i(10, 11), Vector2i(12, 12)]
## Words in the dump at the bare requirement; each point of skill over it
## takes one away, down to FEWEST_WORDS.
const MOST_WORDS := 15
const FEWEST_WORDS := 9
const ATTEMPTS := 4
const SKILL := "Hacking"

@export var tier: Tier = Tier.VERY_EASY
@export var flag: String = ""

## Session state when there is no flag (see the class note).
var _hacked := false
var _locked := false


## The hacker's Hacking, or -1 if they can't use the skill at all.
static func skill_of(hacker: Unit) -> int:
	if hacker == null:
		return -1
	var result: SkillCheckResult = SkillCalculator.get_skill_level(hacker.character, SKILL)
	return result.skill_level if result.can_use_skill else -1


func required_skill() -> int:
	return TIER_SKILL[tier]


func tier_name() -> String:
	return TIER_NAMES[tier]


func can_try(hacker: Unit) -> bool:
	var skill := skill_of(hacker)
	return skill >= 0 and skill >= required_skill()


## How many words a sitting by this hacker hides in the dump.
func word_count(hacker: Unit) -> int:
	return clampi(MOST_WORDS - maxi(skill_of(hacker) - required_skill(), 0), FEWEST_WORDS, MOST_WORDS)


func hacked_flag() -> String:
	return flag + "/hacked"


func locked_flag() -> String:
	return flag + "/locked"


func is_hacked() -> bool:
	return _hacked if flag.is_empty() else bool(FlagManager.get_flag(hacked_flag(), false))


func is_locked() -> bool:
	return _locked if flag.is_empty() else bool(FlagManager.get_flag(locked_flag(), false))


func record_hacked() -> void:
	_hacked = true
	if not flag.is_empty():
		FlagManager.set_flag(hacked_flag(), true)


func record_locked() -> void:
	_locked = true
	if not flag.is_empty():
		FlagManager.set_flag(locked_flag(), true)
