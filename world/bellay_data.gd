class_name BellayData
extends Resource
## The grown city's numbers, as Blender wrote them (BellayCity reads them):
## `plan` names what stands where, `parts` holds the packed arrays and
## pictures by name. One file, assets/level/bellay/city_data.res, written by
## tools/overworld_lab/bellay_to_game/.

@export var plan: Dictionary = {}
@export var parts: Dictionary = {}
