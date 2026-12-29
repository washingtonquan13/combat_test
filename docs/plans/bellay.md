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
- **The atlas's district outlines are planning boundaries, not edges of anything.** They only say which part of town a place belongs to. Where
  building stops comes from the land: it thins out past them, follows the roads, leaves gaps and keeps off low and wet ground.
- **Streets (Astra's patch, 2026-12-29):** the atlas shows corridors, so junctions are designed, not drawn over one another. Exchange is one crossing,
  Gardens Bridge has its own turning, and the streetcar shares the Mercy to Exchange road. Side streets end at a kerb, meet it nearly square
  and are dropped if no main road can reach them. Yellow lines stop at junctions. In the six districts no lot lies over 45 m from a road.
- Water stops walkers and chasers. The edge is a wall nobody sees, open at bridges, walks and landings.
- Every build looks for buildings on roads or in one another and for land through a road.

## Measured

- The loop is 3.3 km: 71.5 s in 2052 at the avatar's 48 m/s, the 5 s crossing included. Walked by itself: 2052 both ways, 1999 one way.
- 60 walkers sent at the water in each year: one gets in, the same one both years, below Mercy Rise's bridge (see Open).
- 4.9 to 5.4 ms a frame at eight stops, 1920 x 1080, RX 5700 XT.

## Open

- Chasers steer straight at the party. One across the river comes to the bank and stands there; they need way-finding. A chaser directly under a
  deck has not been tested properly.
- Levees hardly show from above.
- **River Gardens is thinner since the street patch:** 105 buildings to 67 in 2052, 114 to 73 in 1999. The 45 m rule accounts for nearly all of it:
  without the rule 2052 has 106. What went is mostly the east bank, which never had streets (the lost buildings stood 84 m from a road, half of
  them further). Mercy Rise loses 18 the same way. It wants streets on the east bank, not a longer distance. Left as submitted for comparison.
- In 2052 the roads of the north-east corner join the rest nowhere: the broken highway cuts the junction itself. Side streets hid this before.
  It is off the loop.
- The water's edge is low under bridges, and someone coming down a levee can leap it below Mercy Rise's bridge and the lift bridge. Older than
  the street patch.
- Some landmarks stand up to 60 m from their mark on the atlas, to keep off its roads.
- Outside the square and not built: the port, the western and eastern edges, the coast.
- How long the avatar is hidden behind buildings has not been measured.
