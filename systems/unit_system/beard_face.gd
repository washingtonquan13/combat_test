extends Resource
## Where a beard sits on one person's face, how the face's shapes carry it,
## and that person's beard colours. Made by tools/body_lab/beard/bake_beards.gd
## from the pictures field.py draws; never changed while the game runs.

## Millimetres in the head's own space, and which way is out of the skin.
@export var place: Texture2D
@export var out: Texture2D
## One layer for each of `shapes`: how far it carries the skin.
@export var moves: Texture2DArray
@export var shapes: PackedStringArray = []
@export_group("Hair")
@export var tint := Color.BLACK
## What some of the hairs lean to.
@export var other := Color.BLACK
@export var shine := 1.0
@export var bounce := 1.1
@export_group("Stubble")
@export var stubble_tint := Color.BLACK
@export var stubble_other := Color.BLACK
@export var stubble_shade := 0.3
