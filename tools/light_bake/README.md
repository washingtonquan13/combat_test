# Baking an area's stored light

`addons/stored_light` needs one file per area, `res://world/stored_light/<area id>.res`; an area without one gets the sky or its flat light for what the picture does not show. It holds what each point of a grid sees (patches of wall and floor, the sky), no light: lamps, sun and sky are put in while the game runs. Bake again when walls, floors or large fixed things change, not for lamps.

In a windowed run with the area loaded (`world`, its root node):

```gdscript
var bake = load("res://tools/light_bake/bake.gd").new()
bake.open(world)
var data = bake.bake()
bake.close()
ResourceSaver.save(data, "res://world/stored_light/shelter.res", ResourceSaver.FLAG_COMPRESS)
```

Shelter floor 1: 20 s, 4.8 MB. Doors count as they stand at the bake. Undergrowth, pebbles, ground displacement and people are left out; glowing materials give no light.
