class_name BeardStyle
extends Resource
## A beard or stubble a man can be given (Character.facial_hair). The unit
## system owns it (docs/systems/unit.md). It holds the shape and the kind of
## hair; the colour is the wearer's own (beard_face.gd).
##
## Files are named by path, so a style loads without its hairs (tens of
## megabytes) and still loads where they are missing.

@export var display_name: String = ""
## The single hairs, a mesh by tools/body_lab/beard/bake_beards.gd. Empty is
## stubble: the picture on the skin is all of it.
@export_file("*.res") var hairs: String = ""
## Stubble drawn on the skin, and under a beard its roots and shade.
@export_file("*.res") var stubble: String = ""
## How dark the skin gets under closed hairs.
@export_range(0.0, 1.0) var bed: float = 0.8
@export_file("*.res") var picture: String = ""


func is_available() -> bool:
	return ResourceLoader.exists(stubble) and (hairs == "" or ResourceLoader.exists(hairs))
