# Shelter kit

**Files:** `world/shelter/kit/` (shelter_wall.gd, doors, column, furniture, kit_test.tscn), `assets/level/shelter_kit/` (meshes, materials), `tools/kits/shelter_kit.py` and `make_shelter_kit.gd` (build them), `tests/world/test_the_shelter_kit_joins_up.gd`, `test_b7_holds_together.gd`, `test_the_shared_floors_hold_together.gd` (Floor 1, B5, B6), `test_an_underground_floor_ends_in_black.gd`. `world/shelter/b7.tscn` was the first floor built from it, then `b6.tscn`, `b5.tscn` and `f1.tscn`.

## Purpose
Reusable pieces the shelter's floors are to be built from. Used by the test level `shelter_kit_test` (character creation, DEBUG box, START: SHELTER KIT) and, since 2026-12-27, by B7, where the game starts, since 2026-12-28 by B6 and B5, and since 2026-12-30 by Floor 1. The other floors are still greybox. A save made on a floor before it was built from the kit keeps its old positions, which do not fit the new one.

## How a room is made
- A `ShelterWall` is a straight run: `style`, number of `bays`, and which bays hold a doorway. Its origin is the corner it starts from, it runs along +x and faces +z, into its room. Each run places the post of the corner it starts at, so go round a room with north at 0, east at -90, south at 180, west at 90 degrees.
- Three styles on one grid: `home` (flat panels, 2 m bays, 3 m high), `hall` (flat panels, 4 m bays, 6 m high) and `cast` (thick cast metal, 4 m bays, 6 m high) for entrances and machinery rooms. A `cast` bay is two moulded blocks with a dark joint between blocks, and has no pillars: its `_pillar` piece is that joint.
- A wall is one face. A wall between two rooms is two runs back to back, each in its own style. Between them is a hollow that door leaves slide into, so a doorway needs a wall bay (or a corner post) either side.
- A run with no room behind it, over any part of its length, gets `backed`.
- A new skin is a set of meshes named `<style>_wall`, `_pillar`, `_corner`, `_home_door`, `_section_door` and a line in `ShelterWall.STYLES`.
- A hall's door is at the middle of a 4 m bay and a home's of a 2 m bay, so a home stands an odd number of metres along the hall it opens off.
- Doors are `SlidingDoor` scenes at the middle of the doorway: `door_home.tscn` (one leaf, 1.3 x 2.3 m) and `door_section.tscn` (two leaves, 2.4 x 3 m). Give each a `persistent_id`.

## Ready-made rooms
- `single_room.tscn` (6 x 6 m), `family_home.tscn` and `family_home_mirrored.tscn` (12 x 8 m: a living room and two bedrooms). Each has its floor, ceiling, walls, doors, lamps and furniture. The origin is on the front wall's line and the room runs to -z; turn it 180 degrees for a room on a hall's south side.
- The level gives each door its `persistent_id`. To move a front door to another bay, override `doorways` on the front run and the door's transform (b7.tscn does both). Turn the door so its +x, the way the leaf slides, points away from a near corner.
- `stairs_up.tscn`, `stairs_down.tscn` and `elevator.tscn` stand in a section doorway that leads off the floor; the stairs need their `shaft_up` / `shaft_down` mesh behind them. Behind the doorway is 1.2 m of floor to step in on, then one flight of 18 steps to a landing that is open to one side, where the light comes from. Its end is meant to stay out of sight from the room: going up it passes the top of the doorway, going down it passes under the sloping ceiling. No second flight is shown (tried 2026-12-27, looked staged). A shaft reaches 7.9 m back behind the wall and 3.5 m to one side (left up, right down): keep that clear, and make the level's SightMask cover it. The level adds each stair's AreaExit.
- `bed.tscn`'s mattress is 0.34 m high because the wake-up scene's body lies on it. `WakeUpMark` takes the bed's box (`Bed/Shape`) and `Bed/Pillow`, and the head end must be on the left of the side the body gets off by.

## B7
Main hall 16 x 16 m, a 12 x 12 m hall either side, the arrival room (elevator, both stairs) north of the main hall. Section doors shut off the arrival room and each side hall, and they are the only way into each. The four homes open off the side halls, the player's room and B7-05 off the main hall. A home at each corner and the two single rooms below the main hall, with 1 to 5 m of solid wall between them: packing them together was tried 2026-12-28 and taken back, it lost the symmetry. Residents, routines and door ids are the old greybox floor's, moved; the stairwell door is gone and the section and bedroom doors are new.

## B6
The shared floor. The arrival room stands where B7's does, so the elevator and both stairs line up. South of it the dining hall (20 x 16 m, six long tables, a serving counter in front of the kitchen wall), then the kitchen (cast metal, 12 x 8 m) with a door either side of the counter, and the pantry and the wash-up off its sides (6 x 6 m, 3 m high). A 12 x 12 m hall either side of the dining hall: the common room west, the stores east, handed out over a counter. All of it mirrors about x = 22. Nobody lives there or works there yet, and the shelves are empty.
- In a hall with columns, keep a big lamp well away from them: 1 m beside one it threw a grainy shadow over a whole wall.

## B5
School and clinic. The arrival room stands where B6's does. South of it a 12 x 16 m hall with benches along its walls, and every room opens off that: two classrooms west (12 x 8 m, one with computers, one with plain tables), the ward north-east (12 x 8 m), the examination room south-east (6 x 6 m, 3 m high) with the medicines behind it, and the library at the south end (12 x 8 m). The classroom computers are the kit desk's own model and cannot be used. Nobody is there yet, and the shelves are empty.
- `desk.tscn` has a computer on it; use `table.tscn` for a plain one. Leave 1 m between rows of furniture, or a unit cannot walk through.

## Floor 1
The way in and out; every way passes through its middle. The arrival room (elevator, stairs down) stands where the other floors' do. South of it the guard hall (12 x 12 m), the lock (12 x 8 m) and the outer room (12 x 12 m), whose outer door leads to the stairs up to the surface. Off the guard hall: the ready room west with the rifles behind it, the air room east (the gauge between two air machines) with the store behind it. Off the lock: the wash room west, the suits east. The way in is cast metal, the rooms people use are flat panels, and it mirrors about x = 22 but for the lock's two doors, which are offset so that nobody outside sees through to the elevator. Nobody is there yet; the rifles in the racks and the crates are scenery.
- The lock's two doors name each other as `lock_partner` (`SlidingDoor`): opening one shuts the other first.
- The outer door is `door_outer.tscn` in an `outer_door` doorway (cast metal only): two thick leaves, 2.7 x 3.1 m. The stairs stand 0.6 m behind it, with `outer_sill` between, and are its `shuts_off`: they can't be clicked while it is shut.
- A section door in the bay beside a corner has one panel half inside the corner post. The level moves that panel to the door's other side (`LockInnerDoor/PanelBack`, `LockOuterDoor/PanelFront`).
- Coming in from the surface lands inside the outer door.
- Its own pieces: `air_machine` (its duct reaches a 6 m ceiling), `gauge`, `rifle_rack`, `crate`, `crate_small`, `shower`.

## The edge of a floor
An underground floor ends in black, with nothing to see past it, as BG3's interiors do.
- `world/shelter/shelter_environment.tres`: `combat_environment.tres` with a black background. Its old background colour is kept as the ambient light, so the rooms are lit as before.
- `BuriedEdge` (buried_edge.gd, one node a level, after the walls): the outer walls made 1 m thick, in the walls' own paint, then black by 2.2 m. BG3's cellars do the same (Gardener's Basement, read 2026-12-28): walls 1 m deep with a plain top, and a drawn line round the rooms that holds the camera. It reads the rooms from the level's `Ceiling`s and the `shafts` it is given, so moving a room needs nothing done. It lies level with the wall it backs, or with the lowest room within 2.5 m, and hangs under that `ShelterWall`'s body, so both fade together. Drawn only: no collision, no shadow, and its faint light is in its own shader. Tune it in `buried_edge.tres` (`paint`, `brightness`, `thick`, `reach`); `wall_top.tres` is the same paint on every wall's and column's own top, so keep the two alike.
- The camera's `keep_to` is set to it: panning keeps what the camera looks at inside a room (camera.md). Shafts don't count as rooms.
- The tops are lit by what would spill over from the rooms' lamps if they hung 1.2 m over the walls, as BG3's do (`BuriedEdge._light_tops`, worked out in the shader; no extra lights). At most 48 lamps, read once when the level loads: a lamp switched off later still lights the tops. A level without a `BuriedEdge` shows them at their dimmest.
- `shafts` (stairs) are for looking into through their doorway only. From above the wall's thickness runs on over them, and in the game each is moved under the wall it stands behind, to fade with it. A shaft must stay lower than that wall: `shaft_up`'s roof is at 5.99 m. The flights' meshes are in the list too, so they fade with it. Where a tall wall's thickness meets a low one's, a black face closes the drop.
- Floor 1, B5, B6 and B7 have it.

## Rules
- `home` pillars and collision stand 0.33 m out, not 0.4: a doorway in the bay beside a corner is 0.35 m from it.
- A run fades together with what shares its grid line behind it: the faces of the rooms there and the leaves of a door that stands open (`ShelterWall.goes_with`). A shut leaf and the door's panels stay, so the player can still find and click them.
- Every `Ceiling` in the area fades while the party is under any of them (`WallCutaway`).
- Change shapes in `shelter_kit.py`, never in the `.res` meshes: run the two commands at the top of the tools. Materials already there are kept, so tune those in the editor.
- A run is one body, so it fades whole (`WallCutaway`). Its `Footprint` is outside that body and stays on the floor.
- A door leaf's collision is 0.3 m thick, more than the leaf: it stands on a grid line, and the nav grid steps over anything that covers no cell's centre.

## Known issues
| ID | Issue | Owner | Status |
|---|---|---|---|
| KIT-1 | Lamp shadows have ragged edges beside pillars; the shadow map is coarse. The same with Emberlight off. | lamps | FIXED 12-27: the world view's lamp shadow map was 2048 for every lamp together, now 8192 with at least 1024 a lamp (`world_view.tscn`, 28 lamps at once) |
| KIT-2 | A door's panel stays visible when the wall round it fades: it is a body of its own. | `WallCutaway` | INTENTIONAL 12-27: it is what the player clicks |
| KIT-3 | Cast metal walls for entrances and machinery rooms are not made. | kit | FIXED 12-27: style `cast` |
| KIT-4 | The ceiling of the room next door can cover part of the view. It does not hide the party itself, so it does not fade. Open door leaves stand on their own the same way when the wall round them fades. | `WallCutaway` | FIXED 12-27: ceilings fade together, a wall takes the face and the open leaves behind it |
| KIT-5 | A side wall of the room next door, end on to the view, still stands and covers a narrow strip of the hall. | `WallCutaway` | NEW |
| KIT-6 | B7 has 24 lamps; Emberlight bounced the nearest 16. | b7.tscn | MOOT 12-31: it takes what is on the picture, whatever lights it |
