# Classic isometric fog of war, light radius and line of sight: Infinity Engine, Diablo 1/2, Nox, Fallout 1/2, Arcanum

Scope note: most facts below come from reading the source of open reimplementations: GemRB (Infinity Engine), devilutionX (Diablo 1), OpenNox (Nox, decompiled), fallout2-ce (Fallout 2, decompiled), and arcanum-ce (Arcanum, decompiled). These are faithful ports or decompilations, not the original source. Function names are the port's names, and decompiled names such as `sub_4989A0` carry the original binary addresses. Where a reimplementation might differ from the original, this is flagged.

## Infinity Engine (Baldur's Gate 1/2, Icewind Dale, Planescape: Torment): explored bitmap, search map, LOS, unseen vs unexplored, doors and interiors

### Takeaway
The Infinity Engine keeps two grid states per area. The first is a persistent "explored" bitmask saved in the area file. The second is a "visible now" bitmap that is cleared and recomputed from every party member's vision. Sight is a fixed table of Bresenham rays cast over the 16x12-pixel search map. Only `SIDEWALL` (walls) and `NO_SEE` cells block sight, and closed opaque doors are rewritten as `SIDEWALL`. Rendering has three states: unexplored is opaque black, explored-but-not-visible is half-transparent black, and visible has no fog. Edges are smoothed with a "fogowar" sprite set. Building interiors are separate areas, each with its own ARE and explored mask.

### Cited Findings
**Persistent explored mask (file format)**
- The ARE header holds "Size of explored bitmask" at offset 0x009c and its offset at 0x00a0. Each bit covers one 32x32-pixel cell, where set means explored and clear means unexplored. "All games but BG1 and PST have one more row and column" than the tilemap implies. — [IESDP ARE v1.0](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/are_v1.htm)
- Each area ships with companion bitmaps: ARxxxxSR.BMP (search map), ARxxxxLM.BMP (light map) and ARxxxxHT.BMP (height map). — [IESDP ARE v1.0](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/are_v1.htm)
- GemRB packs these per cell into one `TileProps` word. The header comment says "tileProps contains the searchmap, the lightmap, the heightmap, and the material map", with `searchMapMask = 0xff000000` and `searchMapShift = 24`. — [GemRB TileProps.h](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/TileProps.h)
- A search map cell is 16x12 world pixels: `SEARCHMAP_TILE_WIDTH = 16`, `SEARCHMAP_TILE_HEIGHT = 12`, `SEARCHMAP_TILE_DIAGONAL = 20`. — [GemRB Region.h](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Region.h)

**Per-cell sight and movement flags**
- In GemRB, `enum class PathMapFlags : uint8_t` has these values: `IMPASSABLE = 0`, `PASSABLE = 1`, `TRAVEL = 2`, `NO_SEE = 4`, `SIDEWALL = 8`, `DOOR_OPAQUE = 16`, `DOOR_IMPASSABLE = 32`, `PC = 64`, `NPC = 128`. — [GemRB TileProps.h](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/TileProps.h)
- The PathFinder fixup rewrites flags as follows: `TRAVEL` implies `PASSABLE`, while `DOOR_IMPASSABLE` and `ACTOR` clear `PASSABLE`. `DOOR_OPAQUE` replaces the cell with `SIDEWALL` (`if (f & DOOR_OPAQUE) f = PathMapFlags::SIDEWALL;`). A closed opaque door therefore blocks sight exactly like a wall. — [GemRB PathFinder.h](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/PathFinder.h)
- The `IsVisibleLOS` header comment says `SIDEWALL` blocks line of sight and `IMPASSABLE` does not. Impassable ground such as water or pits is see-through. `GetAllActorsInRadius` applies this LOS test unless `GA_NO_LOS` is passed. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp)
- ARE door flags include bit 9, "don't block line of sight". Doors carry separate impeded-cell lists for the open and closed states, given as search-map coordinates. — [IESDP ARE v1.0](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/are_v1.htm)

**Sight computation**
- Vision uses a precomputed table, `Explore::Init()` in GemRB. `MaxVisibility = 30`. The perimeter of a radius-30 circle is computed with a midpoint-circle loop over 8 octants (`AddLOS(x,y)`, `AddLOS(-x,y)`, ...). For each perimeter point, a ray of 30 steps is stored in `VisibilityMasks[i][slot]` using integer interpolation `(dest * i + Max/2) / Max`. When `LargeFog` is on, each point is offset by +1. — [GemRB GameData.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/GameData.cpp), [GemRB GameData.h](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/GameData.h)
- `Map::ExploreMapChunk(pos, range, los, ...)` walks every perimeter ray up to `range`, clamped to `MaxVisibility`. Each cell is classified with `GetBlockedTile`. `NO_SEE` sets `block`. `SIDEWALL` sets `sidewall`, and the first non-wall cell after a wall then sets `block`. A `Pass` counter starts at 2, so the ray reveals the blocking cell plus one more before stopping, and walls themselves get revealed. On outdoor, non-city areas, `DOOR_IMPASSABLE` sets `fogOnly`, which explores the cell without marking it visible. The source calls this a heuristic. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp)
- `ExploreTile(fogP, fogOnly)` sets `ExploredBitmap[p] = true`, and also sets `VisibleBitmap[p] = true` unless `fogOnly` is set. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp)
- `Map::UpdateFog()` runs `VisibleBitmap.fill(0)`, except in cutscene mode, so PST's `ExploreMapChunk` script action persists. For every actor it skips those with `IE_EXPLORE == 0`, `STATE_CANTSEE`, or no animations. It then calls `ExploreMapChunk(actor->SMPos, visualRange + circleSize, los=1)`. Blind actors get range 2. The same pass triggers nearby spawn points. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp)
- Visual range: `Scriptable::VOODOO_VISUAL_RANGE = 28`, in search-map cells. In PST, and for non-actors, everyone uses that value. Otherwise the range is the actor's `IE_VISUALRANGE` stat. — [GemRB Scriptable.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Scriptable/Scriptable.cpp)
- The fog grid is finer than the 64x64 background tile grid. `FogMapSize()` uses `CELL_RATIO = 2` fog cells per background tile, plus `LargeFog`. `LargeFog = !HasFeature(SMALL_FOG)`. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp), [GemRB GameData.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/GameData.cpp)

**What is hidden**
- In `DrawMap`, actors draw only if `IsExplored(pos)`, and within that they also need `IsVisible`. Birds (`DNJ_BIRD`) and corpses (`IF_REALLYDIED`) are exempt from the `IsVisible` check. Area animations flagged `NotInFog` need `IsVisible`, and others only need `IsExplored`. `GetCursor` returns `IE_CURSOR_INVALID` over unexplored points. Script activity and autopause (`SetPriority`, `HandleAutopauseForVisible`) are gated on `IsVisible`. — [GemRB Map.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/Map.cpp)

**Rendering**
- In `FogRenderer::DrawFog`, unexplored cells are filled with `FillFog(..., OPAQUE_FOG)`, which draws a black rectangle. Explored-but-not-visible cells get `FillFog(..., TRANSPARENT_FOG)` and edge sprites through `DrawExploredCell`. Visible cells only draw edges through `DrawVisibleCell`. The vertex path uses `{0,0,0,255}`, or `{0,0,0,128}` with `HALFTRANS`, which makes the "remembered" state 50% black. — [GemRB FogRenderer.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/FogRenderer.cpp)
- Edge smoothing uses the original `fogowar` BAM: frame 0 for horizontal edges, frame 1 for vertical edges and frame 2 for corners, with flips for the other directions. A geometry path builds a 4-triangle fan per cell with per-vertex alpha. `DrawFogSmoothing` handles diagonal neighbours. — [GemRB FogRenderer.cpp](https://raw.githubusercontent.com/gemrb/gemrb/master/gemrb/core/FogRenderer.cpp)

**Indoors**
- Area type flags (offset 0x0048) include Outdoor, Day/night, Weather, City, Forest, Dungeon, Extended night and Can-rest-indoors. There is no explicit "indoors" bit. — [IESDP ARE v1.0](https://gibberlings3.github.io/iesdp/file_formats/ie_formats/are_v1.htm)

### Inferences
- Building interiors are separate ARE files reached through travel regions, so each has its own explored bitmask and fog state. Exterior fog cannot "see into" a house. This follows from the per-ARE explored mask, but the travel-trigger mechanics were not fetched.
- The "see one cell past the wall" rule (`Pass = 2`) exists so the wall face itself is revealed. A 3D version needs an equivalent so blocking geometry is lit at its boundary.
- The fog grid (2 per 64-pixel tile, so 32-pixel cells) is coarser than the 16x12 sight grid. Sight is computed on the search map and rendered on a coarser, smoothed grid.
- The original Bioware engine source is closed. The GemRB behaviour, such as the `fogOnly` door heuristic, may differ from the original in details.

### Gaps
- The search map colour index → flag table, i.e. which of the 16 palette colours are walls versus impassable, was not obtained. The IESDP BMP page does not document it.
- How often `UpdateFog` runs (every tick or throttled) was not confirmed, because the call sites were not fetched.
- No developer interview on the original Infinity Engine fog was found.

## Diablo 1: light radius, dungeon tile grid, LOS for lighting (devilutionX)

### Takeaway
Diablo 1 runs two separate systems on the 112x112 dungeon tile grid. Vision is Bresenham rays from a 23x15 one-quadrant table, mirrored 4 ways, which set `Visible`, `Lit` and `Explored` flags and stop at `BlockLight` tiles. Lighting stamps precomputed radial falloff cones with sub-tile offsets into a per-tile light-level array, taking the brightest value where lights overlap. In the current source the lighting stamp itself does not test for walls. Occlusion comes from the vision pass.

### Cited Findings
- `DoVision` in `vision.cpp` uses `VisionRays[23][15]`, which the source comment describes as covering "one quadrant (0°-90°) of a circle". The rays are generated with Bresenham and mirrored through `Quadrants[] = {{1,1},{-1,1},{1,-1},{-1,-1}}`. `RayLenAdj[23] = {0,0,0,0,1,1,1,2,2,2,3,4,3,2,2,2,1,1,1,0,0,0,0}` shortens near-diagonal rays "to ensure all rays lie on an accurate circle". — [devilutionX vision.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/vision.cpp)
- Each ray step proceeds as follows:
  1. Bounds check.
  2. On diagonal steps, if neither orthogonal neighbour passes light, the ray stops. This prevents seeing through diagonal wall gaps, per the inline comment.
  3. `markVisibleFn(tile)` runs before the blocking test, so the wall tile itself becomes visible.
  4. If `!passesLightFn(tile)`, the ray stops. Otherwise `markTransparentFn` is called.
  
  — [devilutionX vision.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/vision.cpp)
- `TileAllowsLight` returns false out of bounds or when the tile has `TileProperties::BlockLight`. `DoVisionFlags` sets `DungeonFlag::Explored` for the automap when automap mode ≠ `MAP_EXP_NONE`, sets `DungeonFlag::Lit` when the vision is the local player's, and always sets `DungeonFlag::Visible`. `markTransparentFn` sets `TransList[dTransVal[tile]] = true`, marking a "transparency region" (room) as seen for wall-cutaway rendering. — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- `ProcessVisionList` runs only when `UpdateVision` is set. It clears `TransList` and un-visions moved or invalid entries. `DoUnVision` clears `Visible|Lit` over a square of radius+2. It then re-runs `DoVision` for all active visions. Automap mode is `MAP_EXP_SELF` for the local player, `MAP_EXP_OTHERS` for friendly multiplayer partners, and none otherwise. `ChangeVisionXY` only records the change and sets the dirty flag. — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- `DoLighting(pos, radius, offset)`:
  - The offset is a sub-tile position in 0..7 on each axis. Negative values wrap with a tile shift.
  - The scan covers at most 15 tiles in each direction, clamped to `MAXDUNX`/`MAXDUNY`.
  - Four quadrant passes read `LightConeInterpolations[offset.x][offset.y][x][y]`. Cells with distance ≥128 are skipped. The light value is `LightFalloffs[radius][dist]`, written only if it is brighter (lower value) than the current one.
  - In `DTYPE_NEST`/`DTYPE_CRYPT` the centre keeps a dim floor value.
  
  — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- `DoLighting` does not call `TileAllowsLight`. The lighting stamp has no wall test, and none of the tables touched there encode one in the fetched code. — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- `dPreLight` holds static lighting baked at level load (`SavePreLighting`). `DoUnLight` restores `dPreLight` over radius+2 before lights are re-stamped. `ProcessLightList` skips lights on `TileProperties::Solid` tiles, with the comment "Monster hidden in a wall, don't spoil the surprise". — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- Light levels index palette remap tables. `LightTables` are colour-lookup tables, and `lighting_color_cycling` rotates entries 1..31. `InfravisionTable`, `StoneTable` and `PauseTable` are 256-entry `.trn` remaps. — [devilutionX lighting.cpp](https://raw.githubusercontent.com/diasurgical/devilutionX/master/Source/lighting.cpp)
- A fan wiki says light radius in D1 also controlled how close monsters got before reacting, which enabled a "stealth" style with negative light-radius gear. — search summary of [Diablo wiki: Light radius](https://di.diablowiki.net/Light_radius) (page returned 403 on direct fetch, so this is unverified at source).

### Inferences
- Darkness in D1 is palette-indexed per tile. Each tile's light level picks a darker palette, which gives the stepped, banded look. Total darkness outside the radius is simply the darkest table.
- The effective vision radius is capped at about 15 tiles by the ray table (15 entries per ray).
- Monster and object visibility is presumably gated on `DungeonFlag::Visible`/`Lit` in the renderer. This was not verified, because the render file was not fetched.

### Gaps
- Numeric sizes such as `NumLightRadiuses`, `MAXLIGHTS`, `MAXVISION` and the `LightFalloffs` dimensions live in `lighting_defs.hpp` and were not fetched. MAXDUNX = 112 is from memory and was not verified.
- The exact draw rule for monsters outside `Visible` tiles was not verified.

## Diablo 2: light radius, wall occlusion, automap

### Takeaway
No source code exists for Diablo 2, and no reverse-engineered engine write-up of its light or LOS algorithm was found. Modding docs confirm that D2 stores per-floor-tile flags that separately control light-radius transmission and line of sight for players, minions and monsters. Sight and light are therefore tile-flag driven, like D1, but authored per tile.

### Cited Findings
- The d2mods "Walkable flags" table lists per-tile flags. Among them are "transmit light radius" (whether the player's light radius spreads across the tile), "line of sight (players)" (whether the player can see monsters/objects behind the tile), and separate "line of sight (minions)" and "line of sight (monsters)". For example, flag 02 is light N / player-LoS N / minion-LoS Y / monster-LoS Y, and flag 04 is light Y / player-LoS Y / minion- and monster-LoS N. — [d2mods KB: Overview of Walkable Flags](https://www.d2mods.info/forum/kb/viewarticle?a=443). The extracted table for flags 05..80 was garbled, so only 00–04 are reliable.
- The same modding resources describe the automap as extended successively as you walk. The exact reveal rule is not documented. — search summary referencing d2mods/AutoMap docs ([scribd AutoMap](https://www.scribd.com/document/775854992/AutoMap)), unverified.
- A fan wiki gives a D2 base light radius of 13 with an effective cap of 18. — search summary of [Diablo wiki: Light radius](https://di.diablowiki.net/Light_radius), page 403 on fetch, unverified.

### Inferences
- D2 separates "is lit" from "can see behind", and separates player sight from monster sight per tile. This lets designers make tiles that block player view but not monster view, or the reverse. A modern version could use per-collider sight-layer masks.
- From memory and not sourced here: in D2, walls between the camera and the player are drawn translucent. Treat this as unverified.

### Gaps
- No primary or reverse-engineered source was found for D2's light-cone algorithm, its wall-occlusion method, or what is drawn for monsters outside LOS.

## Nox (Westwood, 2000): TrueSight line-of-sight darkness

### Takeaway
Nox computes a 2D visibility polygon each frame on the client, in the decompiled `Nox_xxx_drawBlack_496150`. It is centred on the viewport centre, which is the player. Occluders are the wall grid cells on screen plus the shape outlines (circle or box) of non-invisible objects and doors, sorted by angle. Regions outside the polygon are painted black, with a 10-line alpha ramp for a soft edge. Walls that face the viewer get a front/back flag, and windows within 60 px are see-through. Each drawable is shown only if the polygon test says it is visible.

### Cited Findings
- Wikipedia describes the system as "an innovative and well-received fog of war system named 'TrueSight'" that "dynamically blacks out portions of the screen which Jack cannot see from his current position". It says the vision system "has been programmed by Booth early in the development" (Mike Booth). — [Wikipedia: Nox](https://en.wikipedia.org/wiki/Nox_(video_game))
- GameSpot's review says it blacks out areas behind trees or other obstacles the character couldn't reasonably see beyond. — search summary of [GameSpot Nox review](https://www.gamespot.com/reviews/nox-review/1900-2543964/), not fetched directly.
- In OpenNox's decompiled client (`src/client/sight.go`), the per-frame pipeline is:
  1. `Nox_xxx_drawBlack_496150` calls `sightReset`, which sets `sightViewCenter` to the viewport centre plus the shake jiggle.
  2. `newFromViewport` adds the screen edges as bounds.
  3. `sub_497260` adds every on-screen drawable without `ENCHANT_INVISIBLE`. Circle-shaped objects go to `newFromDrawableCircle`, box-shaped ones to `newFromDrawableBox`, and doors to `newFromDrawableDoor`.
  4. `Nox_xxx_drawBlack_496150_E` adds wall cells.
  5. `procListZzz` runs.
  6. `Nox_xxx_drawBlack_496150_F` runs.
  
  — [OpenNox client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- Wall pass (`_E`):
  - It iterates the on-screen wall grid in a diamond checkerboard (`GridStep`).
  - Wall definitions without flag bit 1 are treated as non-occluding. They are marked visible (`Flag1`), with `FlagFront` set or cleared depending on whether the wall lies below or above the view-centre Y.
  - For occluding walls, a window wall (`FlagWindow`) within a squared distance of 3600 (60 px) of the view centre is marked visible and skipped as an occluder.
  - Otherwise `newFromWall(gx, gy, type)` creates occluder segments based on wall orientation and door state.
  
  — [OpenNox client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- Angles use a fixed-point scale with a precomputed `atan2` table of 100,000 entries (`sightAngSz = 75000`, `sightAngTableMax = 100000`). The visibility outline is stored as up to `sightPointsMax = 1024` points. Occluders are kept in an angle-sorted array (`sightArrInsert`/`sightArrFind`). — [OpenNox client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- In the `_F` pass, each visible sight object marks its wall `Field12 = 1`, `Flag1`, and `FlagFront` when its projected segment runs right-to-left. Each visible drawable (door, circle, box) gets `Field_33 = 1`. — [OpenNox client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- Object hiding (`Nox_xxx_client_4984B0_drawable`):
  - The local player is always drawn.
  - Shadow-flagged and some class objects use the `Field_33` "seen as occluder" flag.
  - Otherwise a segment from the view centre to the object is tested against the visibility polygon edges (`checkXxx`). If it does not cross the boundary, the object is drawn. If it does, the object's screen bounding box corners are tested further.
  
  — [OpenNox sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/sight.go), [client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- Soft shadow edge: `sub_498B50` draws each shadow-boundary line 10 times in black. Alpha starts at 208 and drops by 20 per line, with a 1-px offset each time. This is a cheap feathered edge. — [OpenNox client/sight.go](https://raw.githubusercontent.com/noxworld-dev/opennox/dev/src/client/sight.go)
- A blog describing a "darkness stencil array" turned up in searches. It is about the Apple II game *Nox Archaist*, not Westwood's Nox, and should not be cited for Westwood Nox. — [6502workshop June 2016](https://www.6502workshop.com/2016/06/)

### Inferences
- Nox's model is a true 2D visibility polygon, a "shadow casting from the player" approach, computed in screen space every frame. It is not tile-based and has no persistent explored memory: everything outside current sight is black, with no remembered-map state. A 3D equivalent is a top-down visibility mask (polygon or shadow-map) projected onto the world, plus per-object visibility tests.
- Because objects such as pillars and crates also cast sight shadows (`newFromDrawableCircle/Box`), Nox occlusion is not limited to walls.
- Walls get per-frame front/back flags relative to the player. This appears to drive drawing occluding walls differently (for example lowered or translucent) when they are between player and camera. The exact wall render use of `FlagFront` was not traced.

### Gaps
- No Mike Booth interview describing the algorithm was found.
- How `FlagFront` and `Flag1` change wall drawing was not traced, and neither was whether enemies outside sight still exist on the minimap.

## Fallout 1/2: roofs, egg transparency, critter visibility, tile LOS (fallout2-ce)

### Takeaway
Fallout has no fog of war or darkness mask. All on-screen critters are drawn regardless of LOS. Sight affects AI perception and, in combat, outline highlighting. Roofs hide by flood-filling the connected roof block when the player steps under it. Walls and scenery between camera and player are see-through via the "egg", a screen-space mask sprite that follows the player and blends the wall pixels it covers.

### Cited Findings
- **Roofs.** In `objectSetLocation`, when the moving object is `gDude`, the roof cell is computed as `roofX = tile % 200 / 2; roofY = tile / 200 / 2`. When the cell changes, the previous roof is restored with `tile_fill_roof(last, ..., true)` and the new one hidden with `tile_fill_roof(roofX, roofY, elev, false)`, unless the square is empty. — [fallout2-ce object.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/object.cc)
- `tile_fill_roof` is a stack-based 4-neighbour flood fill over roof squares. It sets or clears bit 0x01 (hidden) in the roof nibble `(roof & 0xF000) >> 12`. When hiding, it only spreads through squares where bits 0x01 and 0x02 are both clear, and it stops at squares with no roof. A whole connected roof hides at once. `tile_toggle_roof` and `gTileRoofIsVisible` provide a global roof toggle. — [fallout2-ce tile.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/tile.cc)
- **Egg.** `gEgg` is a hidden interface object, flagged `OBJECT_HIDDEN | OBJECT_LIGHT_THRU | OBJECT_NO_SAVE` and created from `buildFid(OBJ_TYPE_INTERFACE, 2, ...)`, that moves in lockstep with the player.
  - In the object renderer, walls and scenery (types 2/3) with no `OBJECT_TRANS_*` flag are tested with `tileIsInFrontOf` and `tileIsToRightOf` relative to the dude. Proto extended flags select the wall's orientation rule, and `OBJECT_WALL_TRANS_END` handles wall ends.
  - If the wall is in front, the overlapping rectangle is drawn with `_intensity_mask_buf_to_buf` using the egg frame as a per-pixel mask. Outside the egg rect, the wall draws normally with `_dark_trans_buf_to_buf`.
  
  — [fallout2-ce object.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/object.cc)
- **Sight blockers.** `_obj_sight_blocking_at(excludeObj, tile, elev)` returns the first non-hidden object on the hex that lacks `OBJECT_LIGHT_THRU` and is of type scenery or wall. Critters never block sight. — [fallout2-ce object.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/object.cc)
- **Shot LOS.** `_combat_is_shot_blocked` steps a straight hex path (`_make_straight_path_func(..., _obj_shoot_blocking_at)`). A non-critter obstacle blocks the shot. Critters in the line only count toward a to-hit penalty. — [fallout2-ce combat.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/combat.cc)
- **Combat outlines, not hiding.** `_combat_update_critter_outline_for_los` handles each live non-player critter as follows:
  - If the shot is not blocked, it gets a hostile or friendly outline by team.
  - If blocked, it gets outline type 32 when within `PE × 5` hexes, halved for `OBJECT_TRANS_GLASS`. Otherwise its outline is cleared.
  
  The critter sprite itself is not hidden. — [fallout2-ce combat.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/combat.cc), [obj_types.h](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/obj_types.h)
- **AI perception.** `isWithinPerception(critter, target)`:
  - If `_can_see`, the target is perceived within `PE × 5` hexes. This is halved behind glass. For the player it is quartered while sneaking, with a further −1 if Sneak > 120, or set to ⅔ in the sneaking state.
  - Otherwise there is a "hearing" radius of `PE` hexes, or `PE × 2` in combat, with the same sneak modifiers.
  
  — [fallout2-ce combat_ai.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/combat_ai.cc)
- **Seen tracking for the automap.** `obj_set_seen(tile)` marks a bit in `_obj_seen` as the player moves. `_obj_process_seen` expands it to neighbours and sets `OBJECT_SEEN` (0x40000000) on objects at the player's elevation. — [fallout2-ce object.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/object.cc), [obj_types.h](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/obj_types.h)
- **Hex lines.** `tile.cc` has `_tile_make_line` and `_tile_num_beyond` helpers, but no roof-aware LOS. — [fallout2-ce tile.cc](https://raw.githubusercontent.com/alexbatalov/fallout2-ce/main/src/tile.cc)

### Inferences
- The "seen" marking is a walked-over memory, not a vision cone. The automap shows what the player was near, not what they had LOS to. This is inferred from `obj_set_seen(tile)` being called on movement. The automap consumer was not fetched.
- Fallout's answer to occlusion is cosmetic: the roof flood fill and egg cutaway reveal the player and the room. LOS is a gameplay test for shooting and perception, not a render mask. This is a useful precedent for "show everything, but gate interaction on LOS".
- The roof flood fill hides only the roof block the player stands under, so neighbouring buildings keep their roofs.

### Gaps
- `_can_see` (the facing or arc check) was not located in the fetched files.
- The colour of outline type 32, and whether it is shown to the player, was not confirmed.
- Fallout's ambient and object light radius system (`light.cc`) was not researched.

## Arcanum (Troika, 2001): roof fade, wall cutaway, perception (arcanum-ce)

### Takeaway
Arcanum has no darkness-based fog of war in the code examined. Its visibility features are cosmetic and centred on the player. A "wallcheck" system probes 34 short rays of wall tiles around the player's 4x4-tile block and flags those walls as translucent on the left, right or both sides. It also fades the roofs above them with per-corner alpha gradients. AI sight is a perception-distance score modified by facing, invisibility, prowling and a blocking-object check.

### Cited Findings
- `wallcheck_ping` runs `roof_recalc` and `wallcheck_recalc` on the player's location when the location is dirty. `sub_438530` sets dirty only for the local PC. Map loads and teleports call `wallcheck_flush`, and a debug key toggles it with `wallcheck_set_enabled`. — [arcanum-ce wallcheck.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/wallcheck.c)
- `wallcheck_recalc(loc)`:
  - It snaps the location to a 4x4 cell, adjusted by wall rotation at the player's tile. It early-outs if the cell and sub-mask are unchanged.
  - For 22 of 34 probe entries (`stru_5A3FF0`) it lists wall objects on 3 consecutive tiles along a direction.
  - Hits flag up to 27 neighbouring offsets (`stru_5A3EA8`). Walls there are tagged left or right by rotation.
  - `sub_438570` records each wall, then sets `OWAF_TRANS_LEFT`/`OWAF_TRANS_RIGHT` (0x2/0x4) unless the wall has `OWAF_TRANS_DISALLOW` (0x1). Walls no longer flagged are restored.
  
  — [arcanum-ce wallcheck.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/wallcheck.c), [obj_flags.h](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/obj_flags.h)
- Each wall added also ref-counts its roof location (`sub_438720`). The first reference calls `roof_fade_on`. When the count drops, `roof_fade_off` runs (via `wallcheck_roof_faded_clear`). — [arcanum-ce wallcheck.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/wallcheck.c)
- In `roof_draw`, faded roof pieces are drawn with `TIG_ART_BLT_BLEND_ALPHA_LERP_BOTH`. Four per-corner alphas (`roof_full_transparency`, `roof_partial_opacity`, `roof_full_opacity`) are chosen by roof piece type (NW outside, W, N, NW inside, and so on), producing a gradient fade that is transparent toward the inside. Separately, `roof_fill_on/off` toggle a fill state, and `roof_is_covered_loc` checks coverage optionally ignoring faded roofs. — [arcanum-ce roof.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/roof.c)
- `ai_can_see(source, target)` returns a "distance excess" score, where 1000 means cannot see:
  - It returns 1000 if the observer is sleeping, blinded, stunned or unconscious.
  - It returns 1000 if the target is invisible and the observer lacks extraordinary Perception or detect-invisible.
  - It returns 1000 if the observer is not facing the target (`critter_is_facing_to`), or if the distance is over 1000.
  - Perception is reduced by the target's Prowling when concealed and converted with `ai_perception_distance`.
  - The returned excess is `dist − perception`, plus 1 if a blocking object is found between them (`sub_4ADE00`).
  
  — [arcanum-ce ai.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/ai.c)
- Object rendering checks `OF_DONTDRAW | OF_INVISIBLE` flags. No LOS-driven hide flag was found in a grep of `object.c`. — [arcanum-ce object.c](https://github.com/alexbatalov/arcanum-ce/blob/main/src/game/object.c)

### Inferences
- In Arcanum, an obstacle does not make a critter unseeable. It only adds 1 to the distance excess, which acts as a soft penalty. Facing is a hard requirement.
- Wall translucency in Arcanum is precomputed probe patterns relative to the player's cell, not true raycasts. This is a cheap "cutaway near player" approach comparable to Fallout's egg, but per-wall rather than per-pixel.

### Gaps
- No search found any Arcanum-specific documentation or interview about visibility.
- Whether Arcanum hides critters in darkness through lighting (`light.c`) was not checked.
