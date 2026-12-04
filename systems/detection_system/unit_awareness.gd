class_name UnitAwareness
extends RefCounted
## What one unit currently knows about another — the state DetectionManager
## drives and everything downstream reads. Owned per-Unit, same component
## split UnitCombat/UnitMovement/UnitActionState/UnitSkills already use
## (constructed in Unit._ready, reached through thin forwarders on Unit).
##
## Two states, as in BG3: an NPC has either spotted you or it hasn't.
##
##   UNAWARE  nothing has registered.
##   AWARE    knows what and where. If that something is hostile, this is
##            what starts a fight.
##
## Holds no timers and does no scanning. DetectionManager owns the when;
## this owns only the what.

enum State { UNAWARE, AWARE }

## How obscured a position is, from the observer's side (BG3's three
## tiers). DetectionManager.obscurity_at works it out; what each tier does
## is DetectionManager's rule, not a number carried here.
##   CLEAR  in the open: seen.
##   LIGHT  in shadow (the sun's, a darkness cloud's or a unit's): a
##          sneaker may stay hidden (a Stealth contest).
##   HEAVY  inside a sight-blocking cloud: not seen at all, except that
##          Dark Vision sees darkness (not fog) as LIGHT.
enum Obscurity { CLEAR, LIGHT, HEAVY }

var state: State = State.UNAWARE
## Who this unit is aware of. Null while UNAWARE.
var subject: Unit = null
## Where the subject was when it was last perceived. Survives losing
## track of it, so a unit that breaks line of sight leaves behind
## somewhere to look.
var last_known_position: Vector3 = Vector3.ZERO
## Sneakers who won this round's Stealth contest against this unit:
## subject instance id -> true. A won contest holds until the round ends
## (DetectionManager clears it on RoundClock.round_passed), so a sneaker
## in shadow is rolled against once per 6 s round, not once per sweep.
var hidden_from: Dictionary = {}

var _owner: Unit


func _init(owner: Unit) -> void:
	_owner = owner


## Spotted target. Returns true if this is news. Never downgrades — losing
## sight of something you have already identified does not un-identify it,
## and a CRPG that let enemies forget mid-encounter would read as broken
## rather than as realistic.
func notice(target: Unit) -> bool:
	if state == State.AWARE and subject != null:
		# Already knows someone. Keep its breadcrumb current, since a known
		# enemy that keeps moving should not leave a stale one behind.
		if subject == target:
			last_known_position = target.global_position
		return false
	last_known_position = target.global_position
	subject = target
	state = State.AWARE
	return true


func is_aware_of(target: Unit) -> bool:
	return state == State.AWARE and subject == target


## Back to knowing nothing — called when a fight ends, so the next
## encounter starts fresh rather than with every survivor permanently
## alerted to everyone they have ever met.
func reset() -> void:
	state = State.UNAWARE
	subject = null
	last_known_position = Vector3.ZERO
	hidden_from.clear()
