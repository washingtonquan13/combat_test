class_name SleepInteraction
extends InteractionOption
## Right-click "Sleep" on a Bed: opens the night (NightScreen). Why the
## night can't be slept now (Rest.sleep_blocked) is told in the log
## rather than hiding the verb. Part of the rest system; see
## docs/systems/rest.md.

func is_available(_actor: Unit, target) -> bool:
	return target is Bed


func execute(_actor: Unit, target) -> void:
	var bed := target as Bed
	if bed == null:
		return
	var reason := Rest.sleep_blocked(bed)
	if reason != "":
		SystemLog.print(reason)
		return
	NightScreen.begin(bed)
