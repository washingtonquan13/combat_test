# Overworld greybox: how abstract should the map be?

Status 2026-12-28: three greyboxes built, the user's choice awaited. Nothing here is in the game; the live overworld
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
`tools/overworld_lab/greybox_walk.tscn`; 1, 2, 3 swap the version where you stand.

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
