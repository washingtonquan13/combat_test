# Bellay: the first loop as a greybox

Status 2026-12-29: built in the laboratory, the user's verdict awaited. Nothing here is in the game; the live overworld is unchanged
([overworld kit](../systems/overworld_kit.md)). It follows on from [greybox D](overworld_greybox.md), which stays for comparison.

Bellay is Act One's city. The question of this greybox: does a player recognise the city across the water, find a way through the
woods and come back another way, with no markers? Six districts: Mercy Rise, The Cut, South Bank, River Gardens, Ferry Ward, Bellay Exchange.

## Build and walk

- Build: `python -I tools/overworld_lab/bellay.py tools/overworld_lab/built 2052`, and `1999` (about 65 s each; the output is not in git).
- Walk: run `tools/overworld_lab/bellay_walk.tscn`. 1 is 2052 and 2 is 1999, where you stand; Space takes the ferry; 5 swaps the
  camera, 6 the size of the icon, 7 sends an enemy, 8 hides the lettering.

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
- 4.3 to 4.8 ms a frame at eight stops, 1920 x 1080, RX 5700 XT.

## Rough play

Walked by hand, Bellay has district names, doors and, in 2052, chasers and one peaceful demon; the self-walking runs have none of it. Layout in
`bellay_play.tscn`, rules in `bellay_play.gd`.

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
- In 2052 someone coming down the levee can still leap the water's edge under Mercy Rise's bridge.
- Outside the square and not built: the port, the western and eastern edges, the coast.
- How long the avatar is hidden behind buildings has not been measured.
