# Sight (darkness and fog of war)

**Files:** `systems/sight_system/` — sight_mask.gd, sight_tags.gd, sight_visibility.gdshader (65), sight_memory.gdshader, sight_darken.gdshader (91), vision_cones.gd, vision_cone_depth.gdshader, vision_cone_tint.gdshader
**Autoloads owned:** none

## Purpose
**Fog of war is off since 2026-12-28** (the user's call: it caused trouble, and BG3 has none in the world, only on its map). Both areas have their `SightMask` on OFF: nothing is darkened, units out of sight are drawn, and the node only hides invisible non-party units. To turn it back on in an area, set `mode` to FOG, and in B7 `darken_floor` too. What follows describes it when on; the sneak cones and sight tags below are in use either way.

The party sees only what it could really see. A `SightMask` node placed in an area's scene darkens everything outside the party's line of sight and hides units the party can't see. Indoors (B7, `world/shelter/b7.tscn`) it does both. Outdoors (`world/goblin_quarry.tscn`) it has `darken_floor` off and only hides units, as Larian's games do: the flat grid can't say what a hillside hides, LineOfSight can. The modes (set `mode` on the node):

| Mode | Lit | Out of sight | Never seen |
|---|---|---|---|
| OFF (the game) | everything | — | — |
| DIABLO | a soft `light_radius` (9 m) circle per member, cut by walls | black | black |
| NOX | hard line of sight to `sight_range` (30 m) | dimmed (0.72) | dimmed (0.72) |
| FOG | hard line of sight to `sight_range` | dimmed (0.5) | black |

It is NOT responsible for:
- lights, shadows or exposure (the level's own lights still light the scene; this only darkens over the top)
- whether enemies notice the party (detection.md)
- the wall cutaway or x-ray silhouettes (camera.md)

## How it works
1. **Occluder grid.** The node's `center` and `size` give a footprint in world XZ, cut into `CELL` (0.25 m) cells. Each cell asks physics for StaticBody3D colliders in a cell-sized box at the node's height + `EYE_HEIGHT` (1.5 m) (`_bake`). A box, not a point, because door leaves are thinner than a cell. Stored as `_cells` and as an R8 texture.
2. **Sight pass** (sight_visibility.gdshader, a SubViewport one texel per cell). Eight points spread over each texel walk the grid cell by cell to each party member (`sees`, `seen_share`), so a cell on the edge of sight is partly seen and the edge runs straight instead of in 25 cm steps. A wall texel first steps out of its own wall (at most `MAX_WALL_CELLS`, 3, so a prop against a wall stays dark), so a wall's top is lit from the side that sees it; a floor texel gets no such allowance. Re-rendered only when a member's cell changes.
3. **State pass** (sight_memory.gdshader). Two SubViewports take turns, each drawn from the other's last frame and this frame's sight (`_draw_state`). R is lit, moving toward sight by `FADE` (0.5 s) end to end, so cells fade in as they come into view and out as they leave. B is seen-ever, the most of the cell that was ever in sight, never lowered. G is B as drawn, fading in the same way. Drawn every frame while anything may still be changing (`_settle`, `FADE` + 0.2 s after each sight render), then left alone. Sight renders the frame a member changes cell, so a member walking without stopping is remembered all along the way. A state drawn the same frame as sight may read the sight before; the next frame catches up. The first draw starts from `_seed_image` instead of the other viewport, which holds only its clear colour. Units don't fade: they appear and vanish at once.
4. **Darken pass** (sight_darken.gdshader). A full-screen quad drawn last. It rebuilds each pixel's world position from the depth buffer and pushes it 0.3 m along the surface normal: a wall's blocked cells can reach a cell past its face, so the push takes a wall face out to the floor in front of it. Lit (R) and seen (G) are then filtered by hand, blending only cells of the point's own kind, so a wall lit from one side never bleeds onto the dark floor behind it. A floor point with only wall cells round it (the strip between a wall panel and the front of its pillars, which the collider fills) takes the nearest floor cell within `STRIP` (2) cells, which is on its own side of the wall (`sample_beside`; until 2026-12-27 it went black). The kind comes from the surface, not the cell: a wall top faces up and stands more than 1.2 m over `floor_y` (the node's height); everything else (floor, wall faces, low props) blends floor cells, and so does a high surface facing up with no wall cell near it (a person's shoulders or scalp; until 2026-12-23 these went black). The floor at a wall's foot stands inside the wall's fattened cells, so judging by the cell would light it from the far side. A point with no cell of its kind nearby is unseen. Then it blends black by lit and seen.
5. **Units.** Every 0.1 s, each non-party unit in this world is shown only if a living member within range (DIABLO uses 0.85 × `light_radius`) can see it by `LineOfSight.can_see`, with detection's `OBSTRUCTION_MASK`. That is the trace detection uses (`can_see_from`, detection_manager.gd `_spots`), sight-blocking clouds included, plus the sight tags below; targeting uses the shot rule (`has_clear_shot`), so a unit seen past a movable crate may still have no clear shot. The grid is not used for units: it only paints the floor, so a head over a low crate may show above dark floor. A hidden unit can't be picked by the mouse (`ground_click_target.gd` `_unit_under_mouse` skips units not visible in the tree) and gets no eye in the sneak cones (`vision_cones.gd` `_observers`); nor does a sleeper (`Unit.is_asleep()`), which sees nothing.

6. **Sight tags** (sight_tags.gd), groups a designer puts on props when the colliders would say it wrong. Both the grid bake and `can_see` honour them, so floor and units agree.
   - `sight_see_through`, on a collider or any node above it: it doesn't block sight (bars, a grate, glass). Shots and movement are still blocked. Every MovableProp tags itself in `_ready` (`SightTags.mark_see_through`): BG3's crates, barrels and boxes never block an eye, even stacked into a wall. `mark_see_through` also puts the prop's meshes on render layer 14 (`EYES_SKIP_LAYER`), which the sneak-cone eye cameras cull, so the cones agree. Any InteractableProp with `see_through` set tags itself the same way in `_ready`; every chest has it set (`chest.tscn`, `loot_chest.tscn`, `locked_chest.tscn`): BG3's chests never block an eye either.
   - `sight_blocks`, on any Node3D: its drawn box (merged VisualInstance3D AABBs) blocks sight, collider or not (a curtain, a hedge). It counts as at least 2.5 m tall from its bottom, so a low hedge hides a man behind it. Shots still pass.

7. **Outdoors** (`darken_floor` off): nothing is baked, no viewports or darken quad are built and doors aren't watched; only step 5 runs. The mode still matters: OFF hides only invisible units, DIABLO's reach is the light radius, NOX and FOG reach `sight_range`.
8. **Cinematics.** While `CinematicDirector.is_active()` no unit is hidden: every unit this node hid is shown at once and checked again 0.1 s after the scene ends. A stand-in hangs under its unit, so hiding the unit would hide the actor. The floor keeps drawing.
9. **Stacked floors.** Sight is flat, so a level with floors above each other gets one node per floor, each at its floor's height with `band_height` set to the distance to the next floor up. Each node then counts only the members standing in its band (`on_my_floor`: from `BAND_BELOW` (0.5 m) under its height to `band_height` over it), darkens only surfaces in that band (the darken pass discards the rest), and hides or shows only units in that band; a unit it hid that leaves the band is shown again for the other floor's node to judge. Eyes are still every living member, so a member upstairs can spot a unit downstairs through a stairwell when `can_see` allows. `band_height` 0 means no limit above or below: the only floor in the level.
10. **Saving memory.** With `persistent_id` set (B7: `sight`), WorldManager saves the node like any persistent entity. `save_state` reads the seen channel (B) back from the front state viewport, one byte per cell, deflated (B7: about 250 bytes), with the grid size; nothing is saved when nothing has been seen or `darken_floor` is off. `load_state` runs before `_ready` and holds the memory until `_ready` fills `_seed_image` from it, so the first draw starts from it already faded in. A memory saved for a different grid size is dropped.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Mode | sight_mask.gd `mode` | no (OFF, the default; FOG until 2026-12-28) |
| Occluder cells | sight_mask.gd:51 `_cells`, :52 `_image` | no (re-baked on load) |
| Seen-before memory | the two state SubViewports (`_state_viewports`, `_front` drawn last), channel B | yes, when `persistent_id` is set (AreaState `<area>/<persistent_id>`: `grid`, `seen`) |
| Lit and fade (R, G) | the same viewports | no (restored memory comes back already faded in) |
| Units this node hid | sight_mask.gd:63 `_hidden` | no |

## Derived / cached state
- The occluder grid caches physics. It is re-baked whole once after two physics frames, and in a ±1.6 m box around a `SlidingDoor` when it emits `opened` or `closed` (`_on_door_moved`). Anything else that moves (props, other doors) is not re-asked.
- `_last_members` caches member cells to skip re-rendering.
- A unit's `visible` is written by this node for units it hid, and only those are restored (`_reveal_all`, on OFF and on exit).

## Public surface
- **Calls in:** `on_my_floor(y)`; `save_state()` / `load_state(state)` from WorldManager. Placed in a scene; exports `mode`, `darken_floor`, `persistent_id`, `center`, `size`, `light_radius`, `sight_range`, `band_height`. Nodes join the `sight_masks` group.
- **Signals in:** `SlidingDoor.opened` / `closed` for every door in this node's world.
- **Input:** none. (The F7 mode switch was removed 4 Dec, when FOG was chosen.)

## Depends on
- `PartyManager.members` (`_member_cells`)
- `CinematicDirector.is_active` (`_process`)
- `UnitQuery.all_units` and `LineOfSight.can_see` (`_update_units`)
- `SightTags` groups (`_bake`, `can_see`)
- physics `intersect_shape` on the area's World3D (`_bake`)
- WorldManager's persistent-node contract and AreaState (saving memory)

## Assumptions and invariants
- Sight is 2D at one eye height: one floor per node, stacked floors need a node each with `band_height` set. Anything over 1.5 m blocks (tall furniture blocks sight); anything under it does not.
- A member is on a floor by height alone; on a ramp or stair between bands they count for whichever band their feet are in.
- Viewports clear to the project's default grey. The state's first draw starts from the seed, not the other viewport, and ignores sight until sight has drawn once (`sight_ready`).
- The state is 8 bits a channel, so the fade step is at least 2/255 a frame; above ~250 fps the fade gets shorter than `FADE`.
- At most 8 members are considered (`MAX_MEMBERS`).
- Units and the floor answer to different rules (LineOfSight vs the grid); they agree for walls and doors at eye height and can differ at low cover.
- **Pits (pits.md):** a member in a pit counts at its mouth, on the floor the mouth is in, and lights only the mouth. Units in and out of a pit see each other through the mouth, by `LineOfSight.can_see`. The bake leaves out pits' walls, and a `sight_blocks` prop that is in a pit hides nothing outside. An NPC in a pit has no sneak cone.

## Sneak cones (vision_cones.gd)
BG3's "Show Sneak Cones": while the player holds `show_sneak_cones` (Z; BG3 uses Shift, but Shift is Add to selection here; rebindable under Party in settings), or while a selected unit in this world sneaks (BG3 shows them then too, `_selected_sneaking`), the floor where a nearby NPC would see a body turns red, all NPCs merged into one contiguous area, cut by real geometry and by sight-blocking clouds. The node is `Indicators/VisionCones` in MainRoot, so it rides into whichever world is on screen.
- **Who gets an eye:** living NPCs in this world, not player-controlled, shown (not hidden by the darkness above), nearest the party first, at most 8. Shows only in plain exploration (`GameMode.EXPLORATION`): not in a fight, cutscene, dialogue, terminal, trade or loot screen.
- **Eyes** (shadow-map method). Each eye is a SubViewport camera at the NPC's EYE anchor, facing its flat `visual_forward()`, `vision_cone_degrees` + 20 across (wider than the cone, so the tilted picture still covers it at eye level), tilted 20 degrees down. A full-screen quad that only that camera draws (vision_cone_depth.gdshader) writes distance / `max_sight_range` per pixel. Left out of the eye cameras, as physics line of sight leaves them out: units (bodies cast no cone shadow) and the x-ray see-through layer (grass, ferns, bushes), and layer 14 (`SightTags.EYES_SKIP_LAYER`: movable props and `see_through` props such as the chests, which detection looks past).
- **Clouds** (`_copy_clouds`, `_stand_in_layer`). Sight-blocking clouds have no solid geometry, so the eyes get stand-ins: one unshaded 0.25 m cube per cloud cube, copied from the same grid LineOfSight reads (`SurfaceManager.clouds_of`, the grid `blocks_sight` walks), in two MultiMeshes on render layers 17 (fog, `FOG_LAYER`) and 16 (darkness, `DARK_LAYER`). Every eye draws the fog layer; an eye whose NPC has Dark Vision drops the darkness layer, as detection lets it see through Darkness. Their shader (`vision_cone_stand_in.gdshader`) throws every vertex away unless the camera drawing it stands at one of the eye cameras (`_tell_stand_ins_the_eyes` passes their positions after each render), so no other camera can draw them whatever its cull mask; the player's camera and the x-ray depth camera also cull both layers. They are copied again when `CloudGrid.version` changes (any cube added or removed), and every eye is then queued for a fresh picture; until its turn comes in the budget (about 4 ticks for 8 eyes), an eye's last picture, taken without the change, stays on screen.
- **Tint** (vision_cone_tint.gdshader). One full-screen quad for the player's camera rebuilds each pixel's world position and normal. Only floor-like pixels (normal at least 0.6 up) are painted, as in BG3, so walls and the bodies standing in a cone stay clean. A pixel is red if, for any eye, it is within `max_sight_range` of the NPC's body and inside the flat half-angle `vision_cone_degrees / 2` measured from the body (detection_manager.gd `_spots` and `_within_cone` measure from the body too), and the point `lift` above it (pushed 0.08 m along the normal first) is no farther from the eye than that eye's stored depth. That point is a body's chest, where detection's sight ray aims first: so floor behind a waist-high crate stays red when a standing chest would show over it. `lift` is the first selected unit's chest height (lower while it crouches), snapped to 0.25 m; 1.25 m with nobody selected. Outside an eye's picture nothing is painted. The tint sits on render layer 18, which the eye cameras and the x-ray depth camera (xray_silhouettes.gd) both cull, and draws at priority 90, under the darkness (100), so it never shows floor the party hasn't seen.
- **Cost.** An eye render is about 1.3 ms on the dev PC whatever its size; the tint about 0.2 ms. An eye re-renders only when its NPC's body moves (0.02 m) or turns (0.5 degrees), not its eye anchor (a head bone sways while idle), or gains or loses Dark Vision, or when its picture is 2 s old (doors), at most 2 per physics tick (and no more than 4 in one frame after a hitch), so the cost follows the tick rate, not the frame rate. The tint reads the matrices each picture was taken with, so an old picture is still read correctly. When the cones come on (the key is pressed, or a selected unit starts sneaking), pictures that no longer match are dropped rather than shown while the budget catches up.
- **What it is not.** It draws where an NPC could see a body, from detection's range and half-angle. It does not show what an NPC has noticed (detection.md), and it does not change with light. It tests one point (the chest); detection also tries the head and other points when the chest is blocked, so a body whose head shows over cover can be spotted on unpainted floor.

## Lifecycle
Built in `_ready`; bakes after two physics frames. Memory is saved with the area and restored on load and travel when `persistent_id` is set; otherwise it starts empty each time. On exit every unit it hid is shown again.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| SIGHT-1 | Hidden units keep their collision, so they may still be picked by the mouse | ground_click_target.gd `_unit_under_mouse` | FIXED |
| SIGHT-2 | Markers that follow units are not checked against hidden units | vision_cones.gd `_observers` (the only marker drawn for non-party units) | FIXED |
| SIGHT-3 | Memory is not saved; FOG forgets an area on travel or load | sight_mask.gd `save_state` / `load_state` | FIXED |
| SIGHT-4 | Only SlidingDoors re-bake; other moving blockers leave stale cells | sight_mask.gd `_on_door_moved` | NEW |
| SIGHT-5 | Sight tags change only what the party sees; detection and targeting still use the shot rule, so an enemy behind tagged glass can't notice the party who sees it | detection_manager.gd `_spots` uses `LineOfSight.can_see_from` with `_sight_blockers` | FIXED |
| SIGHT-6 | A wall the camera cutaway has faded draws in the transparent pass, so it is missing from the eyes' pictures: cones show through it while its collider still blocks detection | vision_cone_depth.gdshader reads the opaque depth; wall_cutaway.gd fades by `transparency` | NEW |
| SIGHT-7 | Sight-blocking clouds block detection (OBSTRUCTION_MASK) but not the cones | vision_cones.gd `_copy_clouds`: cloud cubes drawn into the eyes as stand-ins | FIXED |
| SIGHT-8 | The near circle behind an NPC (outside its eye picture) is painted through walls; detection still needs line of sight there | near circle removed from detection and the tint (BG3 has none) | FIXED |

| SIGHT-9 | Shoulders, chests and scalps over 1.2 m faced up, counted as wall tops, found no wall cell and were painted black, in play and in conversation | sight_darken.gdshader `sample_same_kind` falls back to `sample_floor` | FIXED |

## Tests
`tests/detection/test_invisible.gd`: with OFF, a unit out of sight is drawn and an invisible one is not. The other modes are checked by a probe that shoots every mode in B7; the sneak cones by a local probe, tools/_probe/vision_cone_probe.tscn (git-ignored), which counts eye renders per frame and per physics tick and saves pictures.
