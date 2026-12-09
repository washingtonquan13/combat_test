@tool
class_name AnimationPhase
extends Resource
## One clip within an AnimationSequence, plus data describing how the
## sequence advances past it — see AnimationSequence's own header for
## why this data lives here rather than the phase driving its own
## playback the way VfxStep does.

enum AdvanceTrigger {
	ON_FINISH,  ## Advance when AnimationPlayer.animation_finished fires
	            ## for this phase's own animation_name — the common
	            ## case (a swing, a spell's Enter/Shoot/Exit, Jump's
	            ## Start).
	ON_TIMER,   ## Advance after `duration` seconds regardless of the
	            ## clip's own length — for a clip authored to loop
	            ## indefinitely (an "Idle"-named hold) that would never
	            ## fire animation_finished on its own.
	EXTERNAL,   ## Doesn't self-advance — waits for unrelated gameplay
	            ## logic to call unit_animator.gd's advance_external().
	            ## For a phase whose end is a physical event with no
	            ## animation-side signal of its own (Jump's Loop, which
	            ## only ends once MoveCasterEffect's Tween completes).
	ON_CAST_VFX, ## Holds until the cast's visuals (the ability's
	            ## cast_vfx) are done. For a pose kept while the effect
	            ## plays out (Fire Breath's lunge, held until the gust is
	            ## spent).
}

@export var animation_name: String = ""
@export var advance_trigger: AdvanceTrigger = AdvanceTrigger.ON_FINISH
## Only read when advance_trigger == ON_TIMER.
@export var duration: float = 0.3
## Plays animation_name with the body's sides swapped (ClipMirror): the
## left hand does what the clip keys for the right. A one-handed weapon in
## the hand its clip wasn't made for (a pistol in the off hand).
@export var mirrored: bool = false
## Clips this phase takes in turn instead of animation_name, one per play:
## each unit keeps its own place in the list (UnitAnimator), so a unit's
## successive punches go jab, kick, hook, kick... Animation only: whatever
## the phase starts (its row's damage, its impact) is the same for every
## variant. Empty = always animation_name.
@export var animation_variants: PackedStringArray = []


## The clip for the `turn`th play of this phase (0 first).
func clip_for_turn(turn: int) -> String:
	if animation_variants.is_empty():
		return animation_name
	return animation_variants[posmod(turn, animation_variants.size())]


## Every clip this phase can play.
func all_clips() -> PackedStringArray:
	return animation_variants if not animation_variants.is_empty() else PackedStringArray([animation_name])


func describe() -> String:
	var clip: String = animation_name if animation_variants.is_empty() else "%s in turn" % ", ".join(animation_variants)
	match advance_trigger:
		AdvanceTrigger.ON_FINISH:
			return "%s (until finished)" % clip
		AdvanceTrigger.ON_TIMER:
			return "%s (%.2fs)" % [clip, duration]
		AdvanceTrigger.EXTERNAL:
			return "%s (external)" % clip
		AdvanceTrigger.ON_CAST_VFX:
			return "%s (until the cast's visuals are done)" % clip
	return clip
