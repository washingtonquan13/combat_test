class_name Bed
extends InteractableProp
## Somewhere to sleep: a bedroll at camp, a bed at the inn. Right-click
## Sleep (SleepInteraction) opens the night (NightScreen), where each
## member's job is picked before the night is slept (Rest.sleep). Part of
## the rest system; see docs/systems/rest.md.

const CAMP := "camp"
const INN := "inn"

## "camp": the camp's one night, hungry without supplies, open to its
## ambush. "inn": paid for, the meal served, never ambushed.
@export_enum("camp", "inn") var kind: String = CAMP
## Gold a night in this bed costs. Only an inn bed charges.
@export var price: int = 0
