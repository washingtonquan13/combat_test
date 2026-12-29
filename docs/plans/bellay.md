# Bellay: the first loop as a greybox

Status 2026-12-29: built in the laboratory, the user's verdict awaited. Nothing here is in the game; the live overworld is unchanged
([overworld kit](../systems/overworld_kit.md)). It follows on from [greybox D](overworld_greybox.md), which stays for comparison.

Bellay is Act One's city. The question of this greybox: does a player recognise the city across the water, find a way through the
woods and come back another way, with no markers? Six districts: Mercy Rise, The Cut, South Bank, River Gardens, Ferry Ward, Bellay Exchange.

## Build and walk

- **2052 is a scene, `tools/overworld_lab/bellay_2052.tscn`, edited by hand.** No script writes to it. 1999 is still built from the plan.
- Build: `python -I tools/overworld_lab/bellay.py tools/overworld_lab/built 1999`, and `2052` for the old 2052 to compare with (about 65 s
  each; the output is not in git). Neither touches the scene.
- Walk: run `tools/overworld_lab/bellay_walk.tscn`, or F6 on the 2052 scene. 1 is 2052, 2 is 1999 and 3 the 2052 the script builds, where you
  stand; Space takes the ferry; 5 swaps the camera, 6 the size of the icon, 7 sends an enemy, 8 hides the lettering.

## Edit 2052 by hand

The Terrain3D plugin does the sculpting and painting; it is switched on in the project. Its 1.1.0 `src/ui.gd` carries one local fix, without which
our own build of the editor closes as the plugin loads: put it back after updating the plugin (`godot_patches/terrain3d/editor_info_panel.patch`).

Open `bellay_2052.tscn`. Save with Ctrl+S; Ctrl+Z works on all of it.

| To change | Do |
|---|---|
| A building, landmark or stall | Click it. W moves, E turns, R scales, Ctrl+D copies, Del deletes. Moved sideways it keeps its height over the ground; hold Shift to stop that. |
| What a building looks like | Drag another mesh from `bellay_2052/meshes/` onto its Mesh. |
| The ground | Click `Ground` in the tree, then a brush on the left: raise, height, slope. Ctrl lowers, Shift smooths. Buildings go up and down with it; streets and bridges do not. |
| The colour of the ground | `Ground`, then the paint colour brush. |
| Trees | `Ground`, then the foliage brush; pick Tree, Cypress, Brown cypress or Dead trunk under Meshes below. Ctrl rubs out that kind, Ctrl+Shift every kind. |
| Streets, bridges, wrecks, boats | Click, move or delete like a building. They keep their own height. |
| Where the water stops you | `Shore/Open`: click a line, drag its points. `Shore/UnderBridges` is the wall under decks, which ends at the line's own height. Neighbouring lines must meet. |
| An entrance, the peaceful demon | `Places/Doors`, `Places/FerryWardDemon`. |
| Districts, chasers' grounds | `Places/Districts` (green safe, red dangerous; `danger` in the inspector) and `Places/Grounds` (orange): drag the corners. |

- In the tree: `City`, then the district, then Landmarks, Buildings, Stalls, Boats, Wrecks, Bridges and Roads.
- Collision is made from what is there when the scene runs, so it follows every change. A hidden thing has none. A mesh that should not be
  solid goes into the group `no_collision`.
- Do not use Page Down (snap to floor) on buildings: their foundations reach below the ground and would be stood on top of it.
- White dashes on the ground are the plugin's region edges; they go with any brush but the first.
- Still from the plan, as finished pieces: streets, kerbs and yellow lines, one piece per street and district. They can be moved, copied and
  deleted, not redrawn. A deleted street leaves the levelled ground it lay on.
- The ferry's course, its landings and the self-walked loop are in `bellay_2052/route.json`. They do not follow the scene.
- The districts and entrances are shared: 1999 and the old 2052 take them from this scene.
- It was made once, by `bellay_to_scene.gd`, which refuses to run while the scene exists. For the scene as it first was, use git.

## How it is made

- One unit of the atlas is 4 m. The map is the middle 2 km square of the atlas. Both years share places, streets and lots.
- Taken from the atlas's own lines: river, side channels, lakes, canal, levees, marsh, floods, wild ground, basin, park, roads, bridges, railway,
  streetcar, power lines, waterworks, crater and burn scars.
- **Streets, blocks and damage are Astra's street plan** ("Municipal proposal 01", 2026-12-29), built as drawn from
  [bellay_plan.json](../../tools/overworld_lab/bellay_plan.json): geometry only. A street, block or break is changed there, not in the script.
- A street bends softly between junctions and goes straight through them. Widths: bypass 20 m, arterial 16, collector 12, local 8, towpath 6.
  Crossings are not drawn over: yellow lines stop at every junction.
- **Buildings stand only in the plan's blocks:** along the block's streets first, at the district's setback, then inside, within about 42 m of a
  street, until the block has the share of roofs the plan gives it. Heights come from the plan's storeys, 4.2 m each. Land without a block stays open.
- 2052: a street the plan calls severed is cut only where the damage lies; lost blocks stand empty. The timber walk follows the plan's line from
  the north landing to the south one. There a path takes over, then a footpath, then a marked crossing at the mill.
- Courthouse, hospital and stadium are fitted into a block each, and shrink if it is small. The market sheds stand in two blocks behind the clock.
- Water stops walkers and chasers. The edge is a wall nobody sees, open at bridges, walks and landings.
- Every build looks for buildings on roads, in one another or over 45 m from a road, for plan streets not built and for land through a road.

## Measured

- The loop is 3.3 km: 71.4 s in 2052 at the avatar's 48 m/s, the 5 s crossing included. Walked by itself: 2052 both ways, 1999 one way.
- 60 walkers sent at the water in each year: none gets in. Of 107 sent in under the bridges, two do in 2052 and none in 1999 (see Open).
- In the 2052 scene, 240 walkers sent at the water in four draws and 107 under the bridges: none gets in.
- At eight stops, 1920 x 1080, RX 5700 XT: the 2052 scene takes 3.4 to 4.0 ms on the graphics card and 2.2 to 2.5 ms on the processor to draw
  (3590 draws), the old build 4.8 to 5.9 and 0.5 (188 draws). Whole frame 5 to 10 ms against 6 to 12. Both are on screen after 5 s.
- The scene is 0.7 MB of text, its meshes, ground and trees 17 MB.

## Rough play

Walked by hand, Bellay has district names, doors and, in 2052, chasers and one peaceful demon; the self-walking runs have none of it. Layout under
`Places` in `bellay_2052.tscn`, rules in `bellay_play.gd`.

- Names use the live game's label. Each district has one entrance, at its landmark, with its marker
  and prompt (The Cut has none in 1999); opening one only names the district.
- Danger by district: Mercy Rise, South Bank and Ferry Ward are safe and end a chase. The Cut, the low ground of River Gardens and the
  farmland west of it have up to two chasers, the Exchange's crater side three, and faster. A catch stops the party for two seconds.
- One peaceful demon stands in Ferry Ward in 2052 (`FerryWardDemon`): the live green NPC icon, no collision, no name and no prompt.
  The overworld is a map of places, not a town to walk about in: at most one figure for a place, and its people belong in the area behind the door.
- `newcomer=1` is for somebody who has never seen the map: it hides lettering and test keys, starts at the clinic and asks for the mill
  chimney and another way back (at most half of it the way out). The walk is logged to `user://bellay_walk_log.txt`.

## Open

- Chasers steer straight at the party. One across the river comes to the bank and stands there; they need way-finding. A chaser directly under a
  deck has not been tested properly.
- Levees hardly show from above.
- **Dense districts stay under the plan's share of roofs:** Ferry Ward 62 % of 86, Exchange 59 of 75, East Loom 59 of 67, North Union 63 of 69.
  Separate box buildings cannot fill odd-shaped blocks further; that takes joined rows shaped to the block. The other districts are within 4 points.
- 24 m of one street, at the edge of the map, are not built.
- In the old 2052 (key 3) someone coming down the levee can leap the water's edge under Mercy Rise's bridge; not in the scene.
- Outside the square and not built: the port, the western and eastern edges, the coast.
- How long the avatar is hidden behind buildings has not been measured.
