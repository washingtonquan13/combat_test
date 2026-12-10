class_name Barks
extends RefCounted
## Pools of short in-character lines a unit says over its head when
## something happens (BG3's barks): a find, a warning. One is picked at
## random, never the one the pool gave last, and said through OverheadLine
## at the pool's priority, so its cooldown and drop rules apply.
## docs/systems/routines.md.

const POOLS: Dictionary = {
	&"found_secret": [
		"What's that?",
		"Hold on...",
		"Something here.",
		"Hm. Look at this.",
	],
	&"found_trap": [
		"Watch your step.",
		"Careful, a trap.",
		"Wait. Don't move.",
		"Hold up, that's rigged.",
	],
	&"warn_off": [
		"Hey! I can see you there.",
		"You, skulking about. Stop that.",
		"Whatever you're sneaking around for, don't.",
	],
	&"trespass": [
		"You're not supposed to be back here.",
		"Hey. Out. This isn't for you.",
		"Off limits. Turn around.",
	],
	&"guards": [
		"Guards!",
		"Guards! Over here!",
		"Guard! Thief!",
	],
	&"thief": [
		"Thief!",
		"Hey! Where'd it go? Thief!",
		"Someone's had my things!",
		"Who took it? Thief!",
	],
}
const PRIORITY: Dictionary = {
	&"found_secret": OverheadLine.Priority.REMARK,
	&"found_trap": OverheadLine.Priority.WARNING,
	&"warn_off": OverheadLine.Priority.WARNING,
	&"trespass": OverheadLine.Priority.WARNING,
	&"guards": OverheadLine.Priority.WARNING,
	&"thief": OverheadLine.Priority.WARNING,
}

## The index each pool gave last.
static var _last: Dictionary = {}


## A line from `pool`, not the one it gave last ("" for no such pool).
static func pick(pool: StringName) -> String:
	var lines: Array = POOLS.get(pool, [])
	if lines.is_empty():
		return ""
	var index: int = randi() % lines.size()
	if lines.size() > 1 and index == _last.get(pool, -1):
		index = (index + 1 + randi() % (lines.size() - 1)) % lines.size()
	_last[pool] = index
	return lines[index]


## `unit` says a line from `pool`. The OverheadLine token, 0 if not said.
static func say(unit: Unit, pool: StringName) -> int:
	return OverheadLine.say(unit, pick(pool), PRIORITY.get(pool, OverheadLine.Priority.REMARK))
