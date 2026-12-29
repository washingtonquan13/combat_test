# Overworld greybox: how abstract should the map be?

Status 2026-12-28: four greyboxes and a trial camera built, the user's choice awaited. Nothing here is in the game; the live overworld
is unchanged (`docs/systems/overworld_kit.md`).

## Agreed with the user (2026-12-28)

- Terrain3D stays. Geography is measured in seconds of travel between interesting places.
- Three kinds of road to begin with: elevated interstate, main road, survivor path.
- Scale is settled before any materials, detail or decoration.
- Five stages: layout, greybox, concept art over it, build, populate.
- Barriers leave room for later ways across. Settlements and territory wait. Chasers' way-finding and the length of a
  chase are to be fixed.
- The setting of the test is a flooded American coast. The Forgotten Shore, the harpy civilisation and the fallen colony
  are provisional until the user confirms them; nothing here depends on them.

## The test

`tools/overworld_lab/greybox.py` draws one layout (a 2 km square, a 2,365 m route, 49 s at the avatar's 48 m/s) three ways:

| | A moderate | B miniature | C diorama |
|---|---|---|---|
| Buildings in the city | 234 | 50 | 8 neighbourhoods, each one silhouette on a plinth |
| Homes | 158 | 40 | 20 |
| Trees | 3,491 single | 939 clumps | 197 canopies |
| Main road, interstate | 12 m, 24 m | 20 m, 36 m | 30 m, 52 m |
| Land height | x1 | x2 | x3, in steps |
| Great tower's side | 38 m | 58 m | 92 m |

Route, places, camera, avatar, light and fog are the same in all three, the last four being the live overworld's.
Rebuild: `python -I tools/overworld_lab/greybox.py tools/overworld_lab/built` (the output is not in git). Walk it: run
`tools/overworld_lab/greybox_walk.tscn`; 1 to 4 swap the version where you stand, 5 the trial
camera and today's.

## Measured

Share of the route with none of five landmarks in sight, and seconds the great tower is in sight:

| | A | B | C |
|---|---|---|---|
| Today: 60 degrees down, haze by 420 m | 37%, 8 s | 38%, 8 s | 36%, 8.5 s |
| 45 degrees, same haze | 31%, 9 s | 30%, 9.5 s | 26%, 10.5 s |
| 60 degrees, clear to 1,000 m | 37%, 8 s | 38%, 8 s | 36%, 8.5 s |
| 45 degrees, clear to 1,000 m | 0%, 19 s | 0%, 20.5 s | 0%, 21.5 s |

- Landmark size hardly changes how early one sees it. Camera tilt and haze do, and only together.
- At 60 degrees down, height is wasted: relief reads through cliffs, steps and shadow, buildings through roofs and footprint.
- The avatar stands behind something 1%, 4% and 4% of the route; masses south of the route are kept low for this.
- "In sight" means inside the picture and within that distance. It does not test whether something stands in front.

## Second round: D, and the trial camera

Asked by the user to part composition from scale. D has B's sizes, road widths and trees; C's eight composed districts at
0.68 of their size; 182 ordinary buildings between them on A's street grid, each taking after its district and staying
below it; every landmark enlarged by itself; land three times as high, worn by simulated rain instead of cut in steps.
So B against D shows composition, C against D shows scale. It is no clean test: D also has more relief than B, more
buildings than C and larger landmarks than B.

The trial camera (`VIEWS` in `greybox_walk.gd`) looks 45 degrees down from the same 160 m, with haze from 250 to 1,600 m
and shadows to 900 m.

Measured with rays that buildings, land and trees all stop, every half second of the route, the mean of the four ways the
camera can be turned. A landmark counts when two of nine points on it show:

| | A trial | B trial | C trial | D trial | C today | D today |
|---|---|---|---|---|---|---|
| No landmark to be seen | 15% | 17% | 20% | 14% | 47% | 45% |
| Avatar hidden | 5% | 6% | 6% | 4% | 4% | 4% |
| Chaser 51 m off hidden | 8% | 3% | 4% | 6% | 1% | 3% |
| Chaser 102 m off hidden | 9% | 6% | 5% | 8% | 3% | 5% |
| Chaser 102 m off outside the picture | 12% | 12% | 12% | 12% | 12% | 13% |

Looking north, the great tower shows for this much of the time it is in the picture: A 8.5 of 18 s, B 9.5 of 19 s,
C 13 of 20 s, D 17 of 19 s.

- Placement decides whether a landmark shows: in A and B ordinary buildings hide the tower half the time.
- The trial camera cuts the part of the route without a landmark to about a third, and hides the avatar no more often.
- Chasers are hidden about twice as often with it. A chaser that appears behind the party is outside the picture an
  eighth of the time with either camera.
- C with its masses kept lower for the 45 degree camera (SLOPE .95, not kept) sees the tower 18 of 20 s: C and D are then
  level. D's gain over C is in how it looks, not in what it lets one see.
- `spawn_metres()` ties how far off a chaser appears to where the haze begins, so this haze would move it from 102 m to
  212 m unless that is set apart.
- Not measured: frame time.

## Third round: D and the trial camera approved for further experiment

Approved by the user 2026-12-28, still in the laboratory only. Aim: miniature realism, after SMT IV's overworld and Path of
Exile 2's Atlas, in post-apocalyptic America. Not every empty space is to be filled.

- **Southern landmark:** a freighter the flood left leaning in a pond by the settlement.
- **Between bridge and city:** a deserted checkpoint, the line of cars it stopped, an aeroplane down in the field. The
  slopes round them stay empty, and so does the land south of the river and north of the city.
- **City edge:** houses thin out, then bare floors, then trees among them, along an edge that wanders.
- **Interstate:** a ramp down to the main road on either side of it; signs; in the west it runs
  into a tunnel.
- **Keys:** 6 changes the icon size (5, 6.5, 8), 7 sends an enemy.

With the trial camera, turned north / 90 / 180 / 270 degrees: no landmark to be seen 0 / 19 / 25 / 0% of the route (mean 11%, was
14%), avatar hidden 4 / 4 / 4 / 3%, chaser 102 m off hidden 9 / 11 / 10 / 11% (mean 10%, was 8%).

**Icon size.** At 5 the party is as big as a wrecked car and is lost among them; 6.5 stands clear of them; 8 is as tall as a
house. 6.5 is the suggestion.

**Enemies apart from the haze.** `ENEMY_APPEARS` 102 m, `ENEMY_CLEAR_TO` 300 m, `ENEMY_GONE_AT` 450 m, none read from the
haze. An enemy is put where the player sees it come: at 98 of 98 places tried on the route there is such a spot at 102 m.
The live map still ties the two together (`spawn_metres()`).

**Cost, preliminary.** Milliseconds of graphics work a frame at 1920x1080 on the RX 5700 XT, today's camera and haze
against the trial's:

| | Today | Trial |
|---|---|---|
| Greybox D, nine places (with the roads below) | 2.8 to 3.6 | 2.9 to 3.5 |
| Live overworld: town | 4.86 | 5.42 |
| city | 3.76 | 4.48 |
| forest | 7.93 | 8.94 |
| highway | 3.86 | 4.64 |

The live map is the better guide (`live_cost.tscn`), having real buildings and trees: 12 to 20% more. Processor time and
zooming out were not measured, and a finished D will cost more than its greybox.

## Roads, built anew

The user rejected the roads of the third round: strips laid over one another, which met neither the land nor each other,
and a main road that looked painted on. It was the method already rejected on 2026-11-29. It is gone from the laboratory.

- **One outline, one surface.** Every road on one level is joined into one shape, its inner corners rounded, and built as
  one piece (`joined()`, `Shapes.sheet()`). Main road, city streets and the feet of the ramps are one shape; the
  interstate and the heads of the ramps are the other. A ramp changes from one to the other where its piers give way to a bank.
- **The land comes to the road** (`earth()`): cut or banked to its edge, with a shoulder that runs on into the ground.
- **Walls** on ramps follow the kerb, sink over the last 46 m and end in it.
- **City streets** lie on a 44 m grid, off the districts' own ground and out of the water; one that leads nowhere is taken away.
- Kerbs and lines are drawn only (`paint.bin`) and stop nobody.

Tested by walking (`climb=D`, `line=cross`, `route=X`): up one ramp, along the interstate and down the other; on and off
the main road from the grass; the whole route in A, B, C and D. Ramps are at most 14% steep.

With the trial camera, mean of four ways: avatar hidden 6%, chaser 102 m off hidden 8%, no landmark 10%. The rounds before
put the avatar at the height of the bare land; it now stands on the road.

The live map (`tools/overworld_kit/build_tile_world.py`) still has its old roads.

## Fifth round: structure before art (outside review, 2026-12-28)

Agreed with the user, in this order, all in the laboratory:

1. Done: the faults below.
2. Land and settlement shaped together, in small steps, each judged from above and from the game camera. What people did
   to the land (levees, canals, drained fields, raised roads) and what its collapse did count as much as nature. A pond
   may lie alone where that is believable. The supernatural may shape the layout; its places are the user's to fill.
3. Blocks sized by what the district is for, not all larger; D's density stays. Buildings face the street with a setback.
   No parcel system. The blocks' ground, now a hollow inside the raised streets, comes level.
4. Concept art after that. Then chasers' way-finding; splitting the tool into parts waits for a second region.

It is an artist's RPG map, not a city simulation.

Mended in D:

- A building's whole outline, turned and with its eaves, keeps off paving, trail, districts and other buildings. Before,
  8 of 223 stood on a road, 16 with their eaves. One that does not fit is moved up to 6 m before it is given up.
- The survivors' trail keeps to the streets in town and goes round one block where a fallen building bars the way.
- The bridge's banks end in abutments. The shoulder had hung in the air at the settlement's end.
- Every build of D ends in a line `checks:` that names buildings on roads or in one another, loose pieces of road, land
  through a road and hanging shoulders. Tried with the old faults put back: each of those tried was reported.

The route is now 2,417 m, 50 s, so D no longer compares metre for metre with A, B and C. Trial camera, mean of four
ways: avatar hidden 4%, chaser 102 m off hidden 7%, no landmark 11%.

### River, levees and marsh (first part of the land, approved 2026-12-28)

In D only; the land of A and C is byte for byte what it was, and B shares their code.

- **River** (`BENDS`): wide swings on a low plain that opens towards the sea; an old bend (`OXBOW`) lies by itself.
- **Levees:** 9 m, 82 m from the middle of the river, a crest one can walk; the main road goes over them. One break
  (`BREACH`) is what drowned the neighbourhood. 16 of its houses stood in the break or on dry land and are gone.
- **Marsh:** along the coast south of the interstate and north of the city: hardly above water, cut by creeks, then islands.

Tested by walking: route, ramps, on and off the road, and the northern levee end to end across the main road
(`climb=D line=levee`). Trial camera, mean of four ways: avatar hidden 3%, chaser 102 m off hidden 7%, no landmark 9%.

Open: the western hills are still the old rounded ridges; a few square notches in the river's bank; nothing yet stops the
party walking into the water. Next: canal, drained fields and high ground, then the city's blocks. No supernatural place has been
chosen.
