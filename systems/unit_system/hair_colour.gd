class_name HairColour
extends Resource
## A colour anybody's hair, brows or beard can have instead of their own
## (LookColours). The unit system owns it (docs/systems/unit.md).

@export var display_name: String = ""
## The hairs, and what some of them lean to. Darker than the hair looks: light
## goes from hair to hair and brightens it.
@export var tint := Color.BLACK
@export var other := Color.BLACK
## Light hair shines less and lets more light through: times the style's own.
@export var shine := 1.0
@export var glow := 1.0
## The brows, which stay darker than light hair.
@export var brows := Color.BLACK
@export var brows_light := Color.BLACK
## For the button in character creation: the hair as it looks.
@export var swatch := Color.BLACK
