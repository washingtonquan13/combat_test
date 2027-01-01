## What the light bake (tools/light_bake) keeps of one area. Nothing in it depends on any light: where its
## surfaces are and what colour they have, what every point of a grid sees of them and of the sky.
extends Resource

const VERSION := 2

@export var version := 0
@export var under_sky := false
@export var corner := Vector3.ZERO       # of the grid: its first point
@export var spacing := 1.0               # metres between its points
@export var size := Vector3i.ZERO        # points each way
@export var box := AABB()                # places below are in it, 16 bits each way

@export_group("Points")
@export var index := PackedInt32Array()  # a place in the grid -> its point, -1 where none is needed
@export var sky := PackedByteArray()     # 10 halves a point: how open it is to the sky, 9 of SH, one unused
@export var starts := PackedInt32Array() # a point -> the first entry of its list; one more at the end
@export var lists := PackedByteArray()   # 4 bytes an entry: patch (20 bits), direction (2 x 6)
@export var weights := PackedByteArray() # an entry's share of all directions: 2 ^ (-11 / 255 of it)

@export_group("Cells between the points")
@export var cells := PackedInt32Array()  # two a cell: its 64 bytes in `sides` and in `solid`; cells that are alike share them
@export var sides := PackedByteArray()   # for each 4th of a cell (each way) which of the cell's 8 corners it can see, a bit each
@export var solid := PackedByteArray()   # 8 x 8 x 8 small cubes, in blocks of 4 x 4 x 4, a bit each: which of them anything touches; the first 64 bytes: none

@export_group("Patches")
@export var levels := PackedInt32Array() # where each size of patch starts, the small ones first; one more at the end
@export var places := PackedByteArray()  # 8 bytes a small patch: place, normal (2 x 8)
@export var looks := PackedByteArray()   # 8 bytes more: root of its colour (3 x 8), openness, open direction (2 x 8), from which cube its ways to the lamps start: -8..7 from its own (3 x 4), 1 if there is one
@export var children := PackedInt32Array() # from the second size on: where its children start in `kids` (24 bits), how many (8)
@export var kids := PackedInt32Array()
@export var shares := PackedByteArray()  # how much of its parent a patch is, of 255; none for the widest
