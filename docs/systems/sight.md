# Sight (darkness and fog of war)

**Files:** `systems/sight_system/` — sight_mask.gd, sight_tags.gd, sight_visibility.gdshader (65), sight_memory.gdshader, sight_darken.gdshader (91)
**Autoloads owned:** none

## Purpose
An experiment: the party sees only what it could really see. A `SightMask` node placed in an area's scene darkens everything outside the party's line of sight and hides units the party can't see. Indoors (B7, `world/shelter/b7.tscn`) it does both. Outdoors (`world/goblin_quarry.tscn`) it has `darken_floor` off and only hides units, as Larian's games do: the flat grid can't say what a hillside hides, LineOfSight can. F7 cycles four modes while playing:

| Mode | Lit | Out of sight | Never seen |
|---|---|---|---|
| OFF | everything | — | — |
| DIABLO | a soft `light_radius` (9 m) circle per member, cut by walls | black | black |
| NOX | hard line of sight to `sight_range` (30 m) | dimmed (0.72) | dimmed (0.72) |
| FOG | hard line of sight to `sight_range` | dimmed (0.5) | black |

It is NOT responsible for:
- lights, shadows or exposure (the level's own lights still light the scene; this only darkens over the top)
- whether enemies notice the party (detection.md)
- the wall cutaway or x-ray silhouettes (camera.md)

## How it works
1. **Occluder grid.** The node's `center` and `size` give a footprint in world XZ, cut into `CELL` (0.25 m) cells. Each cell asks physics for StaticBody3D colliders in a cell-sized box at the node's height + `EYE_HEIGHT` (1.5 m) (`_bake`). A box, not a point, because door leaves are thinner than a cell. Stored as `_cells` and as an R8 texture.
2. **Sight pass** (sight_visibility.gdshader, a SubViewport one texel per cell). Every texel marches to each party member in half-cell steps. A wall texel first steps out of its own wall (at most `MAX_WALL_CELLS`, 3, so a prop against a wall stays dark), so a wall's top is lit from the side that sees it; a floor texel gets no such allowance. Re-rendered only when a member's cell changes.
3. **State pass** (sight_memory.gdshader). Two SubViewports take turns, each drawn from the other's last frame and this frame's sight (`_draw_state`). R is lit, moving toward sight by `FADE` (0.5 s) end to end, so cells fade in as they come into view and out as they leave. B is seen-ever, set once a cell is half lit and never cleared. G is B as drawn, fading in the same way. Drawn every frame while anything may still be changing (`_settle`, `FADE` + 0.2 s after each sight render), then left alone. Sight renders the frame a member changes cell, so a member walking without stopping is remembered all along the way. A state drawn the same frame as sight may read the sight before; the next frame catches up. The first draw starts from `_seed_image` instead of the other viewport, which holds only its clear colour. Units don't fade: they appear and vanish at once.
4. **Darken pass** (sight_darken.gdshader). A full-screen quad drawn last. It rebuilds each pixel's world position from the depth buffer and pushes it 0.3 m along the surface normal: a wall's blocked cells can reach a cell past its face, so the push takes a wall face out to the floor in front of it. Lit (R) and seen (G) are then filtered by hand, blending only cells of the point's own kind, so a wall lit from one side never bleeds onto the dark floor behind it. The kind comes from the surface, not the cell: a wall top faces up and stands more than 1.2 m over `floor_y` (the node's height); everything else (floor, wall faces, low props) blends floor cells. The floor at a wall's foot stands inside the wall's fattened cells, so judging by the cell would light it from the far side. A point with no cell of its kind nearby is unseen. Then it blends black by lit and seen.
5. **Units.** Every 0.1 s, each non-party unit in this world is shown only if a living member within range (DIABLO uses 0.85 × `light_radius`) can see it by `LineOfSight.can_see`, with detection's `OBSTRUCTION_MASK`. That is the trace targeting and detection use (`has_clear_shot`), sight-blocking clouds included, plus the sight tags below. Untagged, a unit drawn is a unit the party could target. The grid is not used for units: it only paints the floor, so a head over a low crate may show above dark floor. A hidden unit can't be picked by the mouse (`ground_click_target.gd` `_unit_under_mouse` skips units not visible in the tree) and draws no sight cone (`sight_cone_indicator.gd` `_observers`).

6. **Sight tags** (sight_tags.gd), groups a designer puts on props when the colliders would say it wrong. Both the grid bake and `can_see` honour them, so floor and units agree.
   - `sight_see_through`, on a collider or any node above it: it doesn't block sight (bars, a grate, glass). Shots and movement are still blocked.
   - `sight_blocks`, on any Node3D: its drawn box (merged VisualInstance3D AABBs) blocks sight, collider or not (a curtain, a hedge). It counts as at least 2.5 m tall from its bottom, so a low hedge hides a man behind it. Shots still pass.

7. **Outdoors** (`darken_floor` off): nothing is baked, no viewports or darken quad are built and doors aren't watched; only step 5 runs. The mode still matters: OFF hides nothing, DIABLO's reach is the light radius, NOX and FOG reach `sight_range`.
8. **Cinematics.** While `CinematicDirector.is_active()` no unit is hidden: every unit this node hid is shown at once and checked again 0.1 s after the scene ends. A stand-in hangs under its unit, so hiding the unit would hide the actor. The floor keeps drawing.
9. **Stacked floors.** Sight is flat, so a level with floors above each other gets one node per floor, each at its floor's height with `band_height` set to the distance to the next floor up. Each node then counts only the members standing in its band (`on_my_floor`: from `BAND_BELOW` (0.5 m) under its height to `band_height` over it), darkens only surfaces in that band (the darken pass discards the rest), and hides or shows only units in that band; a unit it hid that leaves the band is shown again for the other floor's node to judge. Eyes are still every living member, so a member upstairs can spot a unit downstairs through a stairwell when `can_see` allows. `band_height` 0 means no limit above or below: the only floor in the level. F7 switches every node in the world together.
10. **Saving memory.** With `persistent_id` set (B7: `sight`), WorldManager saves the node like any persistent entity. `save_state` reads the seen channel (B) back from the front state viewport, one byte per cell, deflated (B7: about 250 bytes), with the grid size; nothing is saved when nothing has been seen or `darken_floor` is off. `load_state` runs before `_ready` and holds the memory until `_ready` fills `_seed_image` from it, so the first draw starts from it already faded in. A memory saved for a different grid size is dropped.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Mode | sight_mask.gd `mode` | no (B7 and goblin_quarry default to FOG) |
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
- **Input:** F7 (`_unhandled_input`), with one toast, switching every `sight_masks` node in the same world.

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

## Lifecycle
Built in `_ready`; bakes after two physics frames. Memory is saved with the area and restored on load and travel when `persistent_id` is set; otherwise it starts empty each time. On exit every unit it hid is shown again.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| SIGHT-1 | Hidden units keep their collision, so they may still be picked by the mouse | ground_click_target.gd `_unit_under_mouse` | FIXED |
| SIGHT-2 | Markers that follow units are not checked against hidden units | sight_cone_indicator.gd `_observers` (the only marker drawn for non-party units) | FIXED |
| SIGHT-3 | Memory is not saved; FOG forgets an area on travel or load | sight_mask.gd `save_state` / `load_state` | FIXED |
| SIGHT-4 | Only SlidingDoors re-bake; other moving blockers leave stale cells | sight_mask.gd `_on_door_moved` | NEW |
| SIGHT-5 | Sight tags change only what the party sees; detection and targeting still use the shot rule, so an enemy behind tagged glass can't notice the party who sees it | detection_manager.gd uses `has_clear_shot` | NEW |

## Tests
None. Checked by a probe that shoots every mode in B7.
