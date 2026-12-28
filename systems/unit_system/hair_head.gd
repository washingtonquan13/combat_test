extends Resource
## One person's head and body as hair needs to know them, whatever the
## hairstyle. Made by tools/body_lab/hair/bake_hair.gd; never changed while the
## game runs.

@export var tint := Color.BLACK
## What some of the hairs lean to.
@export var other := Color.BLACK
## Light hair shines less and lets more light through: times the cut's own.
@export var shine := 1.0
@export var glow := 1.0
## The face's skin without painted hair, where it has any.
@export var bare_skin: Texture2D
@export_group("Body")
## What hair may not swing into: capsules for the springs, the volumes for the
## hairs, and how the person stood when they were made (hair_body.gd).
@export var capsules: Array = []
@export var stands := {}
@export var body_shape: Texture3D
@export var body_goes: Texture3D
@export var body_low := Vector3.ZERO
@export var body_high := Vector3.ZERO
@export var body_range := Vector2.ZERO
@export var skull := Vector3(0.0, 0.0345, -0.0011)
@export var skull_size := Vector3(0.0745, 0.1664, 0.0913)
