extends Resource
## All that is the same for everybody who wears one hairstyle. Made by
## tools/body_lab/hair/bake_hair.gd; never changed while the game runs.

## Every hair and every place along it, see tools/body_lab/hair/pack.py.
@export var cards: Texture2D
@export var low := Vector3.ZERO
@export var high := Vector3.ZERO
## One surface for each of `groups`; the shadow comes from fewer, wider hairs.
@export var hairs: ArrayMesh
@export var shadow: ArrayMesh
## rows, hairs_at, points_at, soft
@export var groups: Array[Dictionary] = []
@export var shadow_groups: Array[Dictionary] = []
## For hair of few textured triangles (tools/body_lab/hair/picture_cards.py), which has no `cards`: pairs of pictures, which
## way the hair runs and how it looks. Its groups hold soft, pictures (the first of its pair) and fades.
@export var pictures: Array[Texture2D] = []
@export_group("Movement")
@export var bone_names: PackedStringArray = []
@export var bone_parents: PackedInt32Array = []
## Which four bones carry each place of each guide hair, and how much.
@export var guides_which: Texture2D
@export var guides_weight: Texture2D
## stiffness, drag, tip_softness, momentum, as hair_body.gd springs() reads them.
@export var swing := {}
## Twists and braids: each goes as one cord.
@export var cords := false
@export_group("Look")
@export var shine := 0.75
@export var glow := 0.3
@export var roughness := 0.38
## How far the hairs differ in where they catch the light.
@export var scatter := 0.22
## How dark hair lies in the shade of other hair.
@export var shadow_strength := 1.0
## How much of the light handed from hair to hair the short loose ones get.
@export var lone := 0.4
