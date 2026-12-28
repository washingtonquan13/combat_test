# Shelter kit

**Files:** `world/shelter/kit/` (shelter_wall.gd, doors, column, furniture, kit_test.tscn), `assets/level/shelter_kit/` (meshes, materials), `tools/kits/shelter_kit.py` and `make_shelter_kit.gd` (build them), `tests/world/test_the_shelter_kit_joins_up.gd`.

## Purpose
Reusable pieces the shelter's floors are to be built from. So far they are used only by the test level `shelter_kit_test` (character creation, DEBUG box, START: SHELTER KIT). The real floors are still greybox.

## How a room is made
- A `ShelterWall` is a straight run: `style`, number of `bays`, and which bays hold a doorway. Its origin is the corner it starts from, it runs along +x and faces +z, into its room. Each run places the post of the corner it starts at, so go round a room with north at 0, east at -90, south at 180, west at 90 degrees.
- Two sizes on one grid: `home` has 2 m bays and is 3 m high, `hall` has 4 m bays and is 6 m high.
- A wall is one face. A wall between two rooms is two runs back to back, each in its own style. Between them is a hollow that door leaves slide into, so a doorway needs a wall bay (or a corner post) either side.
- A run with no room behind it, over any part of its length, gets `backed`.
- A new skin is a set of meshes named `<style>_wall`, `_pillar`, `_corner`, `_home_door`, `_section_door` and a line in the tables of `ShelterWall`.
- Doors are `SlidingDoor` scenes at the middle of the doorway: `door_home.tscn` (one leaf, 1.3 x 2.3 m) and `door_section.tscn` (two leaves, 2.4 x 3 m). Give each a `persistent_id`.

## Rules
- Change shapes in `shelter_kit.py`, never in the `.res` meshes: run the two commands at the top of the tools. Materials already there are kept, so tune those in the editor.
- A run is one body, so it fades whole (`WallCutaway`). Its `Footprint` is outside that body and stays on the floor.
- A door leaf's collision is 0.3 m thick, more than the leaf: it stands on a grid line, and the nav grid steps over anything that covers no cell's centre.

## Known issues
| ID | Issue | Owner | Status |
|---|---|---|---|
| KIT-1 | Lamp shadows have ragged edges beside pillars; the shadow map is coarse. The same with Emberlight off. | lamps | NEW |
| KIT-2 | A door's panel stays visible when the wall round it fades: it is a body of its own. | `WallCutaway` | NEW |
| KIT-3 | Cast metal walls for entrances and machinery rooms are not made. | kit | NEW |
