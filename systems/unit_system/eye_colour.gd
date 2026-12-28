class_name EyeColour
extends Resource
## A colour anybody's irises can have instead of their own (LookColours). The
## unit system owns it (docs/systems/unit.md).

@export var display_name: String = ""
## The iris from its rim to the pupil, under the picture of its fibres.
@export var iris: Texture2D
@export var boost := 0.7
## For the button in character creation, and the iris of the free eye
## (vitruvian_body.gd).
@export var swatch := Color.BLACK
