extends Resource
## How one hairstyle sits on one head. Made by
## tools/body_lab/hair/bake_hair.gd; never changed while the game runs.

## How far each place of the hair goes from the head it was groomed on, in
## millimetres, over the box from low to high.
@export var goes: Texture3D
@export var low := Vector3.ZERO
@export var high := Vector3.ZERO
@export var joints: PackedVector3Array = []
@export var guides_rest: Texture2D
## For each lock the room each of its joints has to the body, metres.
@export var room: Array = []
