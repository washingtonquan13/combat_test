# Plan: tile world roads and highway, rebuilt

Status: **draft, not approved.** Nothing in this plan has been built.

Line numbers refer to `tools/overworld_kit/build_tile_world.py` as it is
on disk on 2026-11-29. **The whole tile world is untracked in git:**
- `tools/overworld_kit/`;
- `world/tile_overworld.tscn`;
- `world/look_test/`, apart from the tracked `quarry_look` files;
- `assets/level/overworld_kit/`.

Step 0 deals with that before anything else.

## Words used here

| Word | Meaning |
|---|---|
| Graph | Roads stored as points (nodes) joined by lines (edges). A junction is a node that three or more edges share. |
| Router | Code that finds the cheapest path across the land, where "cost" is how steep, wet or overgrown a cell is. |
| Direction field | A preferred street direction stored at every point of the city. Streets are drawn by following it, the way iron filings follow a magnet. |
| Streamline | One street traced by following the direction field. |
| Block | The patch of land enclosed by roads. A lot is one building plot inside a block. |
| Deck | A raised road surface: highway, ramp or bridge. |
| Ramp foot, ramp top | Where a ramp meets the ground, and where it meets the deck. |
| Taper | The stretch where a ramp narrows into the deck's edge, so the two surfaces become one. |
| Sweep | Building a 3D mesh by sliding a cross-section (the profile) along a line. |
| Abutment | The solid end of a deck where it meets the ground. |
| Parapet | The low wall along a deck edge. |
| Pier | A column holding the deck up. |

## Why

`build_tile_world.py` makes the overworld from the 8x8 tile painting in
`world_tiles.txt`. The land, river, sites, trees and buildings are worth
keeping. The roads and the highway are not. On 2026-11-29 you said the city
roads don't make sense and look ugly, the highway is the same, and the
generation carried over from the New Orleans iteration has to go.

| Symptom | Cause in the code |
|---|---|
| Streets have no logic you can read | `city_roads` draws two warped grids of endless parallel lines, at 7° and 41° (L1441), 72 m and 116 m apart (L545). Only the parts inside a city-field threshold are kept, so roads start and end wherever the threshold cuts them. |
| Junctions look accidental | Every road is its own polyline. They are joined only when they are painted together into one `road_map.png`, so an intersection is just where two lines happen to overlap. |
| The city is a New Orleans map | Two grids meeting at a diagonal avenue are the French Quarter, Uptown and Canal Street. The viaduct with slip ramps only off avenues is I-10 over Claiborne. |
| The highway is hard to get onto | A ramp is built only where an avenue passes within 4 m under the deck, in a strongly urban spot, at least 440 m from the last ramp, and more than 200 m from the river (L1468-1470). Both sides of every ramp get a parapet. The deck parapet has no gap where a ramp joins, so the top of a ramp meets a wall. |
| The highway is not nice to walk | The deck is stacked strips (L645-649): lanes, shoulders 2 cm higher, a centre strip 30 cm higher, and dashes 5 cm higher. Broken deck ends get a deliberate slab sloping to the ground (L650-668), so the ruin looks like a ramp. |
| Country roads zigzag | Roads run tile to tile through jittered edge midpoints, then `meander` (L1528) wiggles them. They follow the 400 m grid instead of the land. |

## What you get

- **A city whose streets read.**
  - A few main roads carry you from every way into the city (country roads,
    the highway, the bridges) to downtown and to each other.
  - Smaller streets fill the land between them. They follow the river and
    the main roads, curve around downtown, and run as a grid on open
    ground.
  - Every junction is a real node, and every block is land enclosed by
    roads.
- **A highway you can use.**
  - In the city it is one elevated, walkable spine. Every ramp opens onto
    the deck through a gap in the parapet. It is a ruin: wrecks, parapet
    gaps and a collapsed span.
  - In the country it runs at ground level and meets roads with flat
    junctions.
- **Country roads that follow the land.** They go around hills and cross the
  river where crossing is easy. The painted tiles stay as the waypoints they
  must pass through.
- **A guarantee of reachability.** The generator proves that every deck,
  ramp and site can be walked to. A new probe in Godot then walks the real
  avatar up every ramp.

## Decisions taken ("best likely outcome")

You asked me to choose. These are my choices; change any of them.

1. **Highway role: an elevated spine through the city, at ground level in
   the country.** It is a landmark you see from everywhere and a different
   kind of place to fight on. Being raised gives it ruin set-pieces: a
   collapsed span, a wreck pile-up, a sniper's deck.
2. **City feel: a hierarchy of main roads plus a direction field.** This is
   the most likely way to look planned without copying any real city's
   map.
3. **Fewer, bigger blocks.** Neighbouring streets are about 140 m apart in
   one direction and 100 m apart in the other, against 72 x 116 m today.
   That is about 1.7 times the block area, which leaves room for lots and
   reads better from a camera 40-130 m away.
4. **Encounters stay on the ground for now.** Decks are not places random
   encounters can spawn. That comes with the chaser navmesh work, not
   here.

## Changes to the approved `overworld_regions.md` (need your OK)

1. **Order.** That plan puts roads in Phase 4, after the town gate (Phases
   1-3). This plan builds the generated roads and `RoadSweep` first. It
   does not touch `kit_surface.gdshader`, which regions Phase 2 owns.
2. **Procedural junctions at map scale.** Phase 4.1 makes junctions, ramps
   and the collapsed span into modelled kit pieces. Here they are generated
   from the graph, because each one sits at its own angle and height.
   Hand-modelled pieces stay available for authored corners.
3. **Kerbs.** Generated streets get a kerb as a shader edge. `RoadPath` in
   authored corners, such as the gate's approach road, still sweeps real
   kerbs as Phase 4.1 says.
4. **Material.** The tile world's pieces use `map_surface.gdshader` (flat
   colour), not `kit_surface`. Decks get their own shader,
   `tile_deck.gdshader`. It has the same flat-colour look as
   `map_surface`, plus the camera cutaway from `city_deck.gdshader`. UV.y
   is the across-profile position (0 at one edge, 1 at the other), which it
   uses to draw lane markings. No other shader changes, so no existing
   piece starts showing markings.
5. **Procedural lots.** That plan says the generated city boxes stay only
   as far backdrop until block vignettes replace them. This plan spends
   hours on procedural lots. The lots are the slots vignettes will later
   drop into: the boxes stay placeholders, and the lot layout outlives
   them.
6. **Hand zones are new to the tile world.** They follow the pattern of
   Morrow's `HAND_ZONES` (regions Phase 0, `morrow_layout.py`), but are a
   separate input.

`RoadSweep` and its profiles are the sweep `RoadPath` uses in Phase 4.1, so
there is one sweep and one set of profiles.

## Architecture

The generator is split into three stages, so the 2D layout can use shapely
and scipy. Those are installed in system Python (shapely 2.2, scipy 1.18).
Blender's Python has only numpy.

1. **`tile_land.py`, new: the land and its fields, in numpy only.**
   - It holds the land, fields, river and site code (`fields`, `land`,
     `tile_field`, `find_sites`, the river's `Graph`, `meander`,
     `run_off`), taken unchanged out of `build_tile_world.py`.
   - It also holds the crater and cut choice (`BLASTS`, `CUTS`, `gone`,
     `dig`). `tile_layout.py` applies those to road z before writing it,
     and Blender applies the same craters to the ground.
   - Both of the other stages import it. Given the same painting, both get
     the same land.
2. **`tile_layout.py`, new, run with `python -I`: every 2D decision.**
   - Routing, the highway, interchanges, streets, blocks, lots, piers and
     parapets.
   - It writes `tile_world/roads.json` and `tile_world/lots.json`.
   - It draws nothing.
3. **`build_tile_world.py`, Blender: the 3D side.**
   - It reads the two JSON files and conforms the ground.
   - It builds the buildings, sites, trees and wrecks.
   - It paints `road_map.png` and writes `dressing.bin`.
   - It draws no road meshes.

In Godot, after import and `make_pieces.gd`, a new tool script,
`tools/kits/make_road_decks.gd`, sweeps the decks from `roads.json`. It
only draws: every position, height, pier and parapet comes from the JSON.

Rebuild order, as it will be written into `docs/systems/overworld_kit.md`:
1. `tile_layout.py`;
2. Blender;
3. import;
4. `make_pieces.gd`;
5. `make_road_decks.gd`;
6. `make_tile_dressing.gd`, windowed;
7. the door and spawn check (Step F).

## Design

### Inputs: a marks file

The two-character tile format stays. A new file,
`tools/overworld_kit/world_marks.json`, holds everything that doesn't fit
in it. Every entry is optional.

- `downtown`: x and y. Default: the city tile nearest the middle.
- `interchange`: points along the highway, each `force` or `forbid`.
- `hand_zones`: polygons where the generator does not route roads, place
  buildings or trees, conform the ground, or dig craters.

### The road network as data

One graph replaces the separate polylines.

- **Nodes** carry `x, y, z`, a kind and an `elevated` flag. The kind is one
  of: junction, end, entry, ramp foot, ramp top, abutment.
- **Edges** carry:
  - a class: `highway`, `ramp`, `main`, `street`, `alley` or `track`;
  - a centreline sampled every 4 m, with its final z;
  - a width and a sidewalk width;
  - a damage state: `intact`, `broken` or `cut`;
  - a structure: `ground`, `deck` or `bridge`.

  `alley` is called that so it doesn't clash with `town_lanes`.
- **Footprints and furniture** sit beside the graph:
  - every pier, with its position and height;
  - every taper outline;
  - every parapet run, with its start, end and height.

  So Blender knows each footprint, and the reachability check sees each
  wall.
- **Z is final.** Godot sweeps the samples exactly as given and does not
  re-spline them. Wrecks and the ground conform use the same samples, so a
  wreck on a deck sits on the deck.

### Step A: the highway's line, then bridges, then roads

The order matters, because each result feeds the next.

1. **The highway's line.**
   - It is routed first, through the painted `=` and `#` tiles.
   - Water doesn't block it, because it crosses on a deck.
   - It uses a heavy turning cost, then a minimum radius of 250 m, so it
     reads as one smooth sweep.
   - This replaces `Graph("h")` and its `meander` call.
2. **Bridges.**
   - A first pass routes every main road and country road with water
     treated as passable but expensive.
   - Wherever those routes cross the river, a bridge point is placed at the
     narrowest, straightest stretch within 150 m.
   - The city gets 1-3 bridges, and each painted `+` tile in the country
     gets one.
3. **Main roads.**
   - Waypoints:
     - the city's entries, where the country roads and the highway's line
       reach the city's edge;
     - downtown;
     - each city site;
     - the bridge points.
   - The roads are then routed for real, with water impassable except at
     bridges.
4. **Country roads.**
   - The same router, outside the city, with the painted tiles as waypoints
     in order. This replaces `Graph("r")`, the jittered edge points, and
     the `meander` call on rural roads.
   - A road next to a site still runs to that site.
   - A road that would dead-end still joins the nearest road, now at a
     node.

**The router.**
- A* on a coarse 12.8 m grid (251 x 251), searched only in a corridor
  around the straight line between waypoints, in plain Python with heapq.
- The turning cost puts heading in the search state: 8 headings × the
  corridor's cells, roughly 100-400 k states per leg.
- Costs:
  - slope, squared;
  - water (as above);
  - forest: mild;
  - a turning cost;
  - a discount for running along a road already routed, so routes share
    roads instead of running in parallel.
- Grade is capped at 12%. Where no path keeps under it, the router takes
  the least-steep path and names the leg.
- Phase 1 measures the time against a budget of 60 s for all legs. If it is
  over, the corridor narrows. Paths are then simplified and splined with a
  minimum radius (60 m main, 40 m country) and sampled every 4 m.

### Step B: the highway's height, interchanges, piers

This step runs in Phase 1, straight after the highway's line. Every later
step sees the deck, ramp, taper and pier footprints.

- **Height.** All z values here are absolute; the water is at -7 m and city
  ground at about +6 m (`land()`, L514-515).
  - In the city the deck stands at the higher of these two:
    - the ground smoothed over 150 m, plus 8 m;
    - a **city deck floor of z = +14 m**.

    So over ordinary city ground the deck is about 8 m up. Across the river
    valley it stays level at +14, about 21 m above the water, instead of
    sagging 7 m into it.
  - In the country the highway is at grade. Between the two it climbs about
    8 m at 5%, which takes about 160 m. The climb ends before the city's
    first junction; it runs over embankment that is fenced off, or over
    piers.
  - The grade is capped at 5% on the deck and 6% on ramps.
- **The profile.** From the centre out:

  | Part | Width |
  |---|---|
  | Painted median | 1.0 m |
  | Inner shoulders | 2 × 0.75 m |
  | Lanes | 4 × 3.5 m |
  | Outer shoulders | 2 × 2.0 m |
  | Parapets | 2 × 0.4 m |
  | **Total** | **21.3 m** |

  It is one flat walkable surface, with the markings drawn by the shader.
- **Interchange candidates.**
  - Every main-road crossing under the elevated deck is a candidate, minus
    crossings within 120 m of a river bank or inside a `forbid` mark.
  - Each end of the elevated section is an at-grade junction, not an
    interchange.
- **Interchange shape.** Each interchange is two slip ramps, one on each
  side of the deck, just outside its footprint.
  - **Feet.** Each ramp foot sits beside the crossing main road and joins
    it at a node, about 15 m from the deck's edge.
  - **Direction.** The two ramps climb in opposite directions along the
    deck: one runs forward along the highway, the other back.
  - **Length.** Each ramp's length is (deck z − foot z) / 0.06, plus a
    30 m taper. For the usual 8 m climb that is about 163 m. Because the
    two ramps climb in opposite directions from the crossing, one
    interchange takes about 2 × 163 ≈ 326 m of deck, centred on the
    crossing.
  - **Walls.** A ramp has a parapet on its outer side only. It also has a
    parapet on its deck side, until the ramp is within 0.5 m of the deck's
    height. That is the drop-probe rule below, so there is never an open
    drop between ramp and deck.
- **Fit and spacing.**
  - A candidate is rejected if its ramps would cross the river exclusion,
    another ramp, or the deck's end. It is also rejected if a ramp would
    land on any main or country road other than its own foot link, or pass
    over one with under 5 m of clearance.
  - Ramp feet are at least 250 m apart along the deck.
  - Where two candidates clash, the one with `force`, or on the more
    important road, wins.
  - A main road whose crossing was rejected passes under the deck with no
    ramp.
- **Parapets, decided in `tile_layout.py`.**
  - This is the rule `tools/blockout/decks_mesh.py` uses. A probe steps
    along every deck edge and looks outward. A parapet stands wherever
    there is no walkable surface within reach whose z is within 0.5 m.
  - The parapet's height follows the drop: it grows to its full 1.1 m once
    the drop reaches 3 m. So a ramp's parapet grows out of its foot, and the
    gap where a ramp joins appears by construction.
  - The runs are written to `roads.json`.
- **Piers.**
  - Piers are placed after Step C, so they can keep off streets.
  - They stand about 30 m apart, each free to shift up to 8 m.
  - Each one is written to `roads.json` with its footprint.
- **Ruin.**
  - **The collapsed span** goes only where the reachability check shows
    each side is still reached by its own interchange. If the city ends up
    with fewer than two interchanges, there is no collapse.
  - **Broken deck ends** are a sheer drop with a ragged edge, never a
    slope.
  - **Bridges.** One river bridge may be cut, as today, but only through the
    same check.
  - **Wrecks, rubble and parapet gaps** come after the layout and never
    break reachability.

### Step C: streets from a direction field

The method is Chen, Esch, Wonka, Müller and Zhang, "Interactive Procedural
Street Modeling" (SIGGRAPH 2008). It is written fresh, and no code is copied
from any implementation.

- **The field.** A direction field on the 6.4 m grid, blended from simple
  fields:
  - **grid:** one angle per city district, taken from the main roads that
    bound it;
  - **radial:** around downtown;
  - **boundary:** along the river bank and along every main road, so
    streets run parallel and perpendicular to them.

  Each part of the city follows whatever is nearest. Where the blend
  cancels out, the field has no direction. A street that reaches such a
  point stops and snaps, as below.
- **Tracing.**
  - Streets are seeded from the main roads and the ramp feet, outward.
  - Streets along the field's main direction are spaced 140 m apart, and
    streets across it 100 m apart.
  - **Stops.** A street stops when it comes within half that spacing of
    another street of the **same family** (one running the same way). That
    is the separation test from Chen et al. A street running the other way
    does not stop it: it runs on into it and is cut there in the planar
    graph. It also stops at:
    - the city edge;
    - water;
    - a hand zone;
    - a ramp's footprint;
    - the deck's footprint, unless the street crosses under the deck at
      60° or more.
  - **Snapping.** A stopped street first runs on along its own direction
    for up to half the spacing (50-70 m), looking for a road to meet. If it
    finds none, it snaps to the nearest road within 25 m. Either way it ends
    in a junction, not a dead end. A snap meeting the road at under 30° is
    refused, and the street stops short; the dangling-end trim then decides
    whether it stays.
  - **Alleys.** A third, sparse pass places alleys inside the largest
    blocks only.
- **The planar graph.**
  - All roads are cut where they cross, and each crossing becomes a node.
  - Nodes closer than 12 m are merged.
  - An edge under 20 m between two junctions is collapsed (its two nodes
    merge).
  - Dangling ends under 40 m are trimmed.
  - Every street that passes under the deck must have at least 5 m of
    clearance, and there are no piers in it.

### Step D: blocks and lots

- **Blocks.** Blocks are the regions the planar graph encloses (shapely's
  `polygonize`).
  - Each one is shrunk inward by half the road width plus the sidewalk.
  - Then these are subtracted:
    - the deck, ramp, taper and pier footprints, plus 4 m;
    - the river and its bank margin;
    - sites;
    - hand zones.
  - Finally each block is clipped to the city mask.
- **Lots.**
  - Each block is split recursively across its long side (Vanegas et al.,
    2012) until lots reach the size the building kind wants.
  - Lots touching a street keep their frontage.
  - Interior slivers become yards, car parks or rubble.
- **Buildings in the city.**
  - `spec()`, `building()` and `damage_at` stay.
  - Each building sits in its lot, faces the lot's street edge, and fills
    the lot to a setback.
  - This replaces the 17,000 random tries (L950) and `grid_yaw`.
- **Buildings outside the city.** The street-front pass in `build_city`
  stays for country roads and tracks, so roadside farms and shacks still
  appear.
- **The `Lots` raster stays.**
  - `build_town`, `build_mast`, `build_power`, `build_stones` and
    `build_growth` use it (L1610-1633).
  - The new lots, decks, ramps, tapers and piers are stamped into it, so
    trees stay off them.
- **Wrecks** are placed along edges by class. They take their direction
  and z from the samples. `main`, `street`, `alley` and `track` get entries
  in the `surface` and wreck `base` tables.

### Step E: the ground and the meshes

- **The ground conform stays, at the road's exact z.**
  - Today the ground is pulled to 0.25 m below the road (L1581). Painting
    then hides the strip where the road is painted (L609-613), so a 0.25 m
    step appears only where paint ends and a strip begins.
  - In the new version, ground roads are paint only and conform at exactly
    their z, so there is no step.
  - Ramps, tapers and decks are excluded from the conform. Without that,
    the ground would rise under the low end of a ramp.
- **Pads.**
  - The ground under every ramp foot and abutment is flattened to the
    foot's z, out to at least 2 cells (12.8 m) past it.
  - Pads, ramps and hand zones are excluded from crater digging. Craters
    are chosen in `tile_layout.py` (see Architecture), so the road z it
    writes already includes them.
  - The Godot ground is built from this height field (`dressing.bin`), so
    the pad carries through.
- **The Blender `roads` piece goes, in Phase 4 only.** Until then the
  adapter keeps it (see "Between phases"). When the new decks land, Blender
  stops writing a `roads` piece. The stale `roads.tscn` is deleted **in the
  same commit as the scene swap**, never before, because
  `tile_overworld.tscn` loads it until then. The look bench
  (`tile_world_look.gd`) instances every scene in `tile_world/`, so stills
  after the swap show only the new decks.
- **Decks in Godot.**
  - `make_road_decks.gd` writes `tile_world/roads_decks.tscn`: a mesh and a
    trimesh collision per deck run, plus piers and parapets, all drawn from
    the JSON.
  - `RoadSweep` takes a list of samples and a `RoadProfile` resource
    (widths, thickness, parapet). Runs that meet share the cut plane and
    the z on it. That is the rule that kept the New Orleans decks
    agreeing at joins.
- **The scene.**
  - `world/tile_overworld.tscn` is hand-owned and instances `roads.tscn`
    under `Ground` (L16, L77).
  - One edit replaces that with `roads_decks.tscn` under a new `Decks`
    node. That node is **not** under `Ground`, so encounters never spawn on
    a deck: `_spawn_spot` accepts any `Ground` hit, and chasers move flat.
  - I make that edit only with your OK.
- **Camera cutaway.**
  - At a 60° pitch, the avatar walking under a 21 m deck would vanish.
  - `tile_deck.gdshader` carries the cutaway from `city_deck.gdshader`, and
    the tile world's `deck_cutaway_radius` (0 today, `tile_overworld.tscn`
    L68) is set above 0.
  - This is checked in a still taken under the deck.

### Step F: checks

- **Reachability, in `tile_layout.py`.**
  - It builds a walk graph:
    - ground-road nodes and deck nodes;
    - an edge wherever two surfaces meet with a step under 0.1 m and no
      parapet between them.
  - Grade is checked on decks (5% cap) and ramps (6% cap) only, the same
    caps Step B uses. Ground roads are
    checked for steps, not grade: the avatar has no grade limit, and the
    mast hill is steep by design.
  - A breadth-first search from the start position fails loudly, naming
    the node, if any deck, ramp or site can't be reached.
  - The collapse, the cut bridge and the ruin are all placed through it.
- **Doors and spawns.** A Godot tool script runs after each rebuild.
  - It reads the hand-owned scene's five doors, `Start` and `Inn/SafeSpot`.
  - It fails if any of them is inside a building footprint, sits on a slope
    over 10°, or is more than 30 m from a road, and it lists each one to
    move. "A road" means any graph edge or any `town_lanes` lane, so the
    walled-town doors, `Start` and the Inn are measured to their lanes.
  - It is step 7 of the rebuild order.
  - Doors that belong at a building, such as CathedralSteps, are checked
    for a building within 15 m instead.
  - `Districts` areas are not checked.
- **The walk probe, in Godot.** This is a new probe in `tools/_probe/`.
  - It spawns the overworld avatar at each ramp foot, walks it to the top,
    and asserts that it arrives within 0.2 m of the deck z.
  - It also walks the avatar across every deck join, off every pad edge,
    and along each ramp's deck-side parapet to prove the avatar can't fall
    off.
  - It runs headless.

## What changes in `build_tile_world.py`

- **Moved to `tile_land.py`, unchanged:**
  - `fields`, `land`, `tile_field` and `find_sites`;
  - the `Graph` class, `edge_point` and `JITTER` (the river's `"v"` entry,
    and the ±60 m hub jitter, which the river uses);
  - `meander`, `run_off`, `thin`, and the noise helpers.
- **Deleted:**
  - **Old route graphs:** `Graph("h")` and `Graph("r")`, their site links,
    and the `"h"`/`"r"` `JITTER` entries. They go with their callers, so
    nothing calls `edge_point` with them.
  - **`city_roads` in full:** the two grids, their angles, `Q`, the
    spacings, the avenue pattern, the warp, the diagonal and the clip.
  - **`build_roads`**, along with:
    - the stacked strips, parapets and piers;
    - the avenue-crossing ramp finder;
    - the broken-end slab (`reach`);
    - the `dz` stacking.
  - **Country-road joins:** the rural-road tee and mouth widening.
  - **In `build_city`:** the 17,000-try city fill and `grid_yaw`.
  - **Views:** the `diagonal_160m` view, which reads `Q`.
- **Kept in Blender:**
  - buildings, sites, trees, wrecks, the `Lots` raster;
  - ground colours, `write_dressing`, the apron;
  - `paint_roads` (now from the graph, with junction corners painted from
    nodes);
  - the ground conform (now at exact z).

**Between phases.** In Phases 1-3 the old Blender road code still draws
the roads, fed by a thin adapter. The adapter turns the new graph back into
the old lists (`highways`, `rural`, `HS`, `bridges`, and the city road
list) with the old kind names:

| New class | Old kind |
|---|---|
| `highway` | `hwy` |
| `ramp` | `ramp` |
| `main` | `ave` |
| `street`, `alley` | `street` |
| `track` | `rural` |

So every old reader keeps working unchanged until its own phase replaces
it:
- the `surface` and wreck `base` tables (L603, L967);
- the front-pass filter (L926, L933);
- the paint filter (L1605);
- the orphan-road union-find (L1569);
- `build_apron`'s causeway (L1387, L1635);
- the views (L1642-1660).

The old highway is drawn along the new line, at the new heights. The old
avenue-ramp finder is deleted in Phase 1, and the new ramps are drawn
through the adapter as old `ramp` strips. They are walkable for looking,
not for the walk probe. Phase 4 deletes the adapter along with the old road
code.

## Phases

- **Commits.** Each phase is one or more scoped commits. The
  `docs/systems/overworld_kit.md` updates go in the same commit.
- **Looks.** In Phases 1-3 the look is worked out on 2D plots from
  `tile_layout.py`: PNGs of streets, blocks and lots over the land.
- **Stills.** Every phase ends with one full rebuild, then a fixed set of
  stills from `tile_world_look.gd`.

| Phase | Work | Done when | Estimate |
|---|---|---|---|
| 0 | **Baseline.** You decide whether the untracked tile world gets committed first. Then: pin one Blender version (4.3 or 5.2); rebuild twice and confirm both runs are identical; record hashes of `tile_world.glb`, `road_map.png` and `dressing.bin`; fix the view set (city overhead, whole map, two highway obliques, one interchange close-up, one under the deck). Split out `tile_land.py`; write the old roads into `roads.json` without changing them. | After the split, all three hashes match the baseline. | 4-6 h |
| 1 | Marks file, router, highway line, the Step B layout (heights, interchanges, ramp, taper and pier footprints, parapet runs, the crater move), bridges, main roads, country roads; junction corners painted; the adapter. Router timed. | 2D plots, then stills: country roads follow valleys; the city has only its main roads; interchanges fit; routing under 60 s. | 14-17 h |
| 2 | Direction field, streets, planar graph. `city_roads` deleted. | Plots, then stills. A graph check finds no crossing that isn't a node and no dead end under 40 m. | 12-16 h |
| 3 | Blocks and lots; city buildings into lots; the door and spawn check. | Stills. Every city building fronts a street; nothing sits on a road; the door check passes or lists the doors to move. | 8-10 h |
| 4 | Pads. `RoadSweep`, profiles, `make_road_decks.gd` and `tile_deck.gdshader`. The scene swap and `roads.tscn` deletion in one commit (with your OK). Old road code and adapter deleted. | Stills of the deck, every interchange, and under the deck. The walk probe passes everywhere. | 15-20 h |
| 5 | The reachability check, plus the collapse, cut bridge and ruin placed through it. | The check and the walk probe pass. You play it. | 5-7 h |

**Total: about 58-76 hours.** Phase 2 is the least certain part: the field
has to be tuned until it looks planned rather than random.

## Verification

- **You judge the look.** Stills go to you at the end of each phase. A cold
  critic reviews them first.
- **Machine checks.** Each check is sabotage-tested once: break the rule,
  confirm it goes red.

  | Phase | Check |
  |---|---|
  | 0 | Matching hashes |
  | 2 | Graph check |
  | 3 | Nothing on a road; door and spawn check |
  | 4-5 | Walk probe |
  | 5 | Reachability |

- **No gameplay tests through the Godot MCP.**
- **You play the result.**

## Risks

1. **The field looks random.** Mitigated by building the main roads first
   and tuning on 2D plots.
2. **The router is slow.** Mitigated by the coarse grid and the corridor,
   and timed in Phase 1.
3. **Interchanges don't fit.**
   - Along the highway the city is about 1.2 km, with the river in the
     middle. After the 120 m bank exclusions, each side has about 450 m of
     deck, and about 160 m of each side's outer end is the approach climb.
     That leaves roughly 290 m of level deck per side, against about 326 m
     for one interchange (two 163 m ramps).
   - So it is tight. The ramps can start on the approach climb, where the
     deck is lower and the ramps shorter, and that is what the fit test
     tries first. The likely result is one interchange per side, plus the
     at-grade ends. Worst case, only one interchange fits in total.
   - If that happens, the choice is yours: a shorter bank exclusion, a
     lower deck (about 6 m up), or ramps that climb the same way (a
     one-direction interchange, which needs only about 163 m of deck).
4. **The sweep cracks at joins.** Shared cut planes, and the walk probe
   crosses every join.
5. **Hand-placed things move.** The door check lists every door and
   position that moves. Saves made on the old map may put the party inside
   a new building. The overworld is still in development, so that is
   accepted.
6. **It clashes with uncommitted work.** None of the tile world is in git,
   and `docs/systems/overworld_kit.md`, `data/areas/overworld.tres` and the
   overworld docs have uncommitted edits I didn't make. Nothing starts until
   you say whose that work is and whether it gets committed first.

## Not in this plan

- Encounter chasers on a navmesh, spawning on decks, despawning, packs, and
  NPC avatars.
- Hand-drawn `RoadPath` in authored corners (overworld_regions Phase 4.1),
  which reuses `RoadSweep`.
- Kerb geometry at map scale, street furniture and signage.
