# Camera

**Files:** `systems/camera_system/` — camera_director.gd (75), crpg_camera.gd (766), wall_cutaway.gd (wall cutaway, one per CRPGCamera), screen_outlines.gd + outline_composite.gdshader (screen-space outlines, one per CRPGCamera), xray_silhouettes.gd (307; undocumented, owned per CRPGCamera, shares the `material_overlay` convention with the cinematic silhouette beat), overworld_camera.gd (152)
**Autoloads owned:** CameraDirector (project.godot:27)

## Purpose
CameraDirector does three things:
- remembers which Camera3D is "the tactical one"
- hands the view to cinematic cameras and back (camera_director.gd:65-75)
- answers `has_control()`: may the 3D camera, selection and ground clicks take input (:55-58)

CRPGCamera is the BG3-style orbit camera in areas (crpg_camera.gd:1-62). Outside a fight it follows the selected unit; WASD lets go and pans freely; a new selection or Home (`camera_center`) picks it up again, centred. A move order does not: the view stays where the player panned it. In a fight it follows whoever's turn it is, and WASD pans on a `max_pan_radius` leash. Q/E or a middle-mouse drag turns it. Zoom runs 5-25 m in 2 m notches, with pitch tied to zoom from 30° to 55°. There is no tactical top-down mode.

**Character mode (2026-12-11, Neverwinter Nights 2's Character Mode).** V (`camera_character_mode`) toggles it (`set_character_mode`, crpg_camera.gd:483). It binds to the unit already followed, else the selected unit here; with neither it does nothing. The pivot sits at `character_pivot_fraction` (0.85) of `Unit.height`, 4 m away (`character_min/max_distance` 2-5 m, 0.5 m wheel notches). A middle-mouse drag turns yaw and pitch (drag up, look up), from `character_pitch_down` 55° below the horizon to `character_pitch_up` 65° above it. Entering keeps the yaw, so the view dollies in rather than swinging. Leaving restores the normal target distance (so its pitch) and yaw from before. Selection and turn rules are the normal ones: a new selection rebinds, a turn in a fight binds the acting unit. **WASD does nothing in character mode** (:787): panning would let go of the unit, and a close view of nobody is no view; Q/E, Home and the wheel still work. The mode cannot outlive its unit: every path that nulls `focus_target` (the unit freed, a fight ending, a pan) goes through its setter, which leaves character mode the way V does (normal distance and yaw back) before freezing the anchor. So a fight ending drops back to the normal view; a selection change only switches units and stays in the mode. OverworldCamera is a fixed-pitch follow camera, with a tactical top-down toggle, for the overworld (overworld_camera.gd:1-16).

It is NOT responsible for:
- which world is visible (WorldManager / ResidentWorld.set_focused)
- shot composition in cutscenes (cinematic_camera.gd)

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Registered tactical camera (single slot) | camera_director.gd:26 | no |
| CRPG follow target (BOUND when set) | crpg_camera.gd:83 `focus_target`, mode derived at :249-250 | no |
| CRPG yaw/pitch/distance/anchor, target and current values | crpg_camera.gd:211-233 | no |
| Character mode on/off, and the normal target distance and yaw it restores | crpg_camera.gd:262 `character_mode`, `_normal_distance`, `_normal_yaw` | no |
| Whether a turn in this world has bound the camera since the last fight ended | crpg_camera.gd:244 `_fight_here` | no |
| Overworld yaw, tactical toggle, blend, range | overworld_camera.gd:41-48, :33 | no |

## Derived / cached state
- Pitch is derived from distance (`_calculate_pitch_for_distance`), except in character mode, where the drag sets it and the physics step only clamps it (crpg_camera.gd:571).
- The anchor's height over its target is `_pivot_offset` (:629): `focus_offset` normally, the unit's head in character mode. The eased anchor glides between the two on a toggle.
- The camera is placed, never eased, on its orbit every physics frame: `_eased_anchor` minus the view direction times the eased distance (:480-530). Only yaw, pitch, distance and the anchor ease, so a fast turn can't cut a chord through a hill.
- A new focus glides the eased anchor in a straight line. In the open it eases up onto whatever ground it passes over; under rock it is set back on top (`_keep_anchor_above_ground`).
- **In the open nothing solid moves the camera (2026-12-27).** `_open_place`: walls, houses and tall props in the way fade (WallCutaway); only the ground raises it. `_open_ground_lift` takes the ground at 32 points up to 8 m round the camera, each counting less the further it is (`lift_slope`, 1.5 m up per metre along), so a turn or pan towards a cliff climbs before it gets there and never steps; and 7 points down the view line, so it swings up (to `lift_max_pitch` at most) to see over a hill. Raised, it keeps the chosen distance.
- **Close** (`_close_place`: character mode, or rock over the anchor): a sweep draws it in (`_pull_in`; at once in character mode, eased in a cave) and `_ground_lift` / `_room_above` keep it between floor and ceiling. `_required_pull_in` tells rising ground from walls as before.
- `_closeness` blends the two, so an overhang the anchor crosses for a frame moves nothing. Last of all the camera is put no lower than `collision_shape_radius` over the ground under it.
- **What is ground** (`_ground_height`, by `WallCutaway.kind_of`): terrain first; else a FLOOR (a wide slab under 0.6 m thick) not above the camera; else the lowest BARE collider (one with no mesh of its own). A THING (anything else with a mesh: wall, house, crate) never is, so panning does not climb over crates either. The kind is kept on the body as meta.
- Free-roam panning writes the ground height into the true anchor (`_follow_ground`, :706), searching down from the lowest ceiling over it, so it can't ratchet.
- `CameraDirector._tactical_camera` caches "the focused world's camera". It is valid only because WorldManager re-registers on every `_focus` (world_manager.gd:569-572) and unregisters in `_leave_focused` (:375-378).

## Public surface
- **Calls in**
  - `register_tactical_camera`: crpg_camera.gd:254 (self, in `_ready`), world_manager.gd:569
  - `unregister_tactical_camera`: world_manager.gd:378
  - `activate_cinematic_camera` / `deactivate_cinematic_camera`: cinematic_camera.gd:248, :113
  - `has_control`:
    - crpg_camera.gd:436, :470
    - ground_click_target.gd:280, :839
    - drag_select_box.gd:51
  - `OverworldCamera.snap_to_target`: overworld.gd. `get_yaw`, `is_tactical`, `view_scale`, `tactical_blend` (overworld_camera.gd:117-134): read by OverworldAvatar and the overworld presentation.
- **Signals out:** none.
- **Signals in (CRPGCamera)**
  - `CombatManager.turn_started` → `_on_turn_started` (:255, :327)
  - `CombatManager.combat_ended_in_world` → `_on_combat_ended` (:256, :339): only for this world's fight; unbinds, then re-follows the selection, deferred, because SelectionManager restores the pre-fight selection on the same signal
  - `WorldManager.world_loaded` → `_on_world_loaded` (:260, :354), which hands on to `_on_world_focused`, guarded by `world.is_ancestor_of(self)`
  - `WorldManager.world_focused` → `_on_world_focused` (:263, :361-368): the same framing on travel back into a resident world
  - `SelectionManager.selection_changed` → `_on_selection_changed` (:264, :380): follows the first selected unit in this camera's own World3D (`_selected_here`, :387), unless it is in a fight
- **Input (CRPGCamera)**
  - `camera_rotate_left/right` (Q/E), or a middle-mouse drag (:440). The drag is read by button mask, because an InputMap action can't express a drag.
  - `camera_pan_*` (WASD), `camera_zoom_in/out` (wheel)
  - `camera_center` (Home, :445), in the project.godot input map
  - `camera_character_mode` (V, :516), in the project.godot input map and `GameSettings.ACTIONS`. In character mode the middle-mouse drag also pitches.

## Depends on
- GameMode: `current_mode` in `has_control` (camera_director.gd:58) and in the overworld gates (overworld_camera.gd:79, :95)
- InteractionMenu: `is_open` (camera_director.gd:56)
- PartyManager: `leader`, the fallback focus on load when nothing in this world is selected (crpg_camera.gd:366-367), only if the leader is in this world
- SelectionManager: `selected_units` and `selection_changed` (crpg_camera.gd:264, :387-397)
- Unit: `movement_started` (unit.gd:522, emitted once per move from unit_movement.gd `_begin_route`) and `in_combat()`
- UIStack: `can_open()` gates the middle-mouse drag, Home, zoom, WASD and Q/E (crpg_camera.gd:441, :447, :453, :473, :661)
- CombatManager: the global relayed signals (combat_manager.gd:383-385, :400)
- Physics: ray at `_ready` (crpg_camera.gd:300); sphere sweep and rest info in `_required_pull_in` (:565, :571); rays in `_required_ground_lift` (:594), `_ceiling_over` (:606), `_is_ground_along` (:618), `_keep_anchor_above_ground` (:641, :650) and `_follow_ground` (:713, :718)

## Assumptions and invariants
- **One tactical camera at a time** (camera_director.gd:26). This is a "one focused world" assumption, kept true by WorldManager's re-register on focus. Self-registration in `_ready` (crpg_camera.gd:254) is redundant, and it is briefly wrong during `_enter_world`: the new camera registers on `add_child` (world_manager.gd:757), before the old world is unfocused at `_focus` (:768).
- **`has_control()` is global, not per world.** CRPGCameras in UNFOCUSED resident worlds keep processing (resident_world.gd:83-85), so `_process` reads `Input` only on the camera registered as `_tactical_camera` (crpg_camera.gd:469-474). FIXED 2026-11-30 (C2).
- **CombatManager's `turn_started` is an unfiltered relay of every encounter** (combat_manager.gd:383-385, :400). CRPGCamera follows a turn only for a unit in its own World3D (`_is_here`), and leaves a fight only on `combat_ended_in_world` for its own world after such a turn (`_fight_here`) (crpg_camera.gd:327-348). Two fights in the same world at once would share that flag.
- **OverworldCamera assumes CRPGCamera is never resident at the same time** (overworld_camera.gd:12-14, "freed before this loads"). STALE: residency keeps arenas alive. There is no conflict in practice because each camera gates on mode.
- **Screen-space outlines (2026-12-06).** screen_outlines.gd, one per CRPGCamera (`_setup_outlines`), draws every outline UnitOutline marks (the area-target outline, PropDrag's ghost; unit.md has the marking). A SubViewport sharing the world, its camera copied from this one at `frame_pre_draw` (as the x-ray's depth camera is), sees only `UnitOutline.MASK_BIT` and renders the mask at full resolution; a full-screen quad on `ScreenOutlines.COMPOSITE_BIT` (layer 22; this camera adds it to its `cull_mask`, no other camera has it) draws the line from that mask. Both run only while this camera is current and a lit mesh shows in its world (`UnitOutline.any_shown`), so a cutscene camera shows no outline.
- **Kept to the rooms (2026-12-28).** `keep_to` names a level's `BuriedEdge` (shelter_kit.md); while set, a pan in either mode puts the anchor back at the nearest point inside a room, so it slides along the walls. Following a unit is not limited. Empty = no limit, as in the open.
- **Wall cutaway (BG3, 2026-12-01).** Bodies in the `camera_cutaway` group (WallCutaway.GROUP) fade while they stand between the camera and a party member in its world, or the anchor it orbits (an enemy on its turn, a free pan), and come back once they don't: wall_cutaway.gd, one per CRPGCamera (`_setup_cutaway`). Each physics frame a body-sized box runs from the camera to each member, stopping 0.6 m short; the box is shortened further by half its height times the pitch's sine, so a wall just behind a unit never counts. Every tagged body it overlaps eases its meshes' `transparency` from their authored value to 1 at 5/s. A camera that is not current (a cutscene's is live) fades nothing. A faded body is in `camera_cutaway_faded` (WallCutaway.SEE_THROUGH), and the click router (ground_click_target.gd `_raycast_past_units`) casts past it to the floor or unit behind. It is recomputed every frame, so it holds at any yaw. Faded walls keep their collision. The camera's own sweeps leave tagged bodies out (`_excluded_units`), so they never pull it in. Untagged level geometry still pulls it in and is shown through only by the x-ray. Tagged today: the shelter's walls and ceilings. Ceilings go together: while a member or the anchor is under one, every `Ceiling` in the world fades. A `ShelterWall` takes with it the room faces and open door leaves on its line (shelter_kit.md). Since 2026-12-27 a static body needs no tag: one with a mesh of its own at least `HIDES_FROM` (1.5 m) tall fades too, except a WalkInBuilding, which hides its own roof. A ridge between a lifted camera and its anchor can still hide the view; x-ray covers units only. Roofs hide only in walk-in buildings (WalkInBuilding; HouseWest today).
- **X-ray silhouettes** (xray_silhouettes.gd, one per CRPGCamera): the hidden part of a party member, or of an enemy in the party's fight, is tinted. The level is drawn once (12-31). Our engine marks, in the stencil, each pixel where a unit or a see-through plant is what is seen, by render layer (project setting `rendering/stencil/marked_layers`: `Unit.RENDER_LAYER`, `Space.ALL_LOOKS`, `SEE_THROUGH_LAYER`). The tint skips marked pixels, draws where the main picture's depth is nearer than the body by `occlusion_bias`, and marks what it draws, so a pixel is tinted once. The shader uses Godot 4.5's `stencil_mode` (godot_patches/stencil_1_godot_4.5.patch); the marking by layer is ours (stencil_2_marked_layers.patch) and must come along to a newer Godot. Cost: the tint itself is under what can be measured (quarry and 18-person raid), but the marking, which is always on, costs about 1 ms of GPU in the quarry (35.4 to 36.4), likely the plants; so the quarry gained nothing over the cropped second view, the raid did. Limit: only the frontmost thing is known, so a bush in front of a wall covers the tint of whoever is behind that wall.
- **Selection is global, the camera is per world.** `_selected_here` only follows a selected unit inside this camera's World3D.
- **Pits (pits.md).** The camera never goes down one. `CRPGCamera.place_of(thing)` says where something is for the view: for one in a pit, the ground over it, so the anchor stays at the mouth with the clearances and ceilings of whole ground. The orbit, a new focus and the wall cutaway's aim all use it. The ground keeps its depth over a pit, so the x-ray is told the open mouths (at most 8, `_tell_mouths`) and does not count the ground there as hiding; the pits' own render layers are marked, so their walls never hide either.
- **Known limits in the open:** an area whose hills are bare colliders under other bare colliders takes the lowest; tree crowns have no body, so leaves in the way do not fade; the x-ray covers a unit behind terrain too steep to see over.

## Lifecycle
- CameraDirector lives for the session.
- Each area .tscn instantiates its own camera.
- On focus, WorldManager registers it and calls `make_current` (world_manager.gd:569-572). On leaving focus, it unregisters it (:375-378).
- On `world_loaded` for its own world, or `world_focused` on travel back into it, CRPGCamera glides to the selected unit there, else `PartyManager.leader`, and keeps following it (crpg_camera.gd:354-368); the leader only if it is in this world.
- Exploring: it follows the selected unit. WASD unbinds; a new selection or Home binds again, centred; a move order does not (:370-432, :675-682).
- Combat: every turn start in this world binds `focus_target` to the acting unit. The end of that fight unbinds it and goes back to following the selection (:327-348).
- A focus target leaving the tree (travel, death, an expired summon, a reparent) is let go where it stood, via its `tree_exiting` (:83-117, :399). Without that, a freed target would make the anchor read its relative offset as absolute and glide to the origin.
- Cutscene: a cinematic camera takes `make_current`, then `deactivate` returns to the registered tactical camera (camera_director.gd:65-75).
- Dialogue, menus and FACILITY: `has_control` is false, so there is no orbit input.
- Save/load: nothing is persisted; the camera refocuses on load via `world_loaded`.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| C1 | Every CRPGCamera follows every encounter's turns. `turn_started` is a global relay, so a camera whose world has no fight binds `focus_target` to a unit in ANOTHER World3D and swings to that unit's coordinates. Likewise, any fight ending unbinds every camera, including one following an ongoing fight in its own world. | crpg_camera.gd:255-256, :327-348; combat_manager.gd:383-385, :400 | FIXED 2026-11-30 for CRPGCamera: turns are followed only for units in its own World3D, and only its own world's fight ending (`combat_ended_in_world`) lets go. |
| C2 | Hidden resident CRPGCameras kept consuming WASD/Q/E. `has_control()` reads the focused world's mode, and an unfocused world still processes, so its camera drifted off while you played elsewhere. | resident_world.gd:83-85; crpg_camera.gd:469-474, :734-740; camera_director.gd:55-58 | FIXED 2026-11-30: `_process` reads input only on the registered `_tactical_camera` (crpg_camera.gd:469-474). |
| C3 | No refocus when re-entering a resident world. Re-entry skips instantiation (world_manager.gd:699-710), and `_ready` and the ancestor-matched `world_loaded` handler leave the camera where it was. The camera did not listen to `world_focused`. | crpg_camera.gd:260-263, :354-368; world_manager.gd:95 | FIXED 2026-11-30: `world_focused` → `_on_world_focused` (crpg_camera.gd:263, :361-368). |
| C4 | `_on_world_loaded` falls back to the global `PartyManager.leader` when nothing in its world is selected, even when the leader's group is in another area (a split party). The ancestor guard scopes the camera, but not the fallback. | crpg_camera.gd:361-368; world_manager.gd:436 | FIXED 2026-11-30: the leader fallback needs `_is_here` (crpg_camera.gd:366-367). |
| C5 | Stale comments. CameraDirector says it is re-registered "by WorldManager.load_world()" (actually `_focus`), and overworld_camera claims crpg_camera "is freed before this loads". | camera_director.gd:28-33; overworld_camera.gd:12-14; world_manager.gd:569-572 | NEW; review 11-15: still open, see WLD-15 (also camera_director.gd:29-34, :39-41) |
| C7 | Character mode, clicking up: the mouse ray (ground_click_target.gd `_raycast_past_units`, bodies only) misses the shelter's `Ceiling` (an Area3D on layer 22, ceiling.gd), so a click on it passes through to the sky and does nothing. A click on open sky does nothing, silently. A click on a real roof or cave ceiling (a StaticBody) becomes a move answer at a downward-facing point: a refused "Can't move there", or a route to whatever nav cell is nearest; a crawler is sent to cling to it (`surface_normal`), which may be wanted. | ground_click_target.gd:606-616, :1205-1225; ceiling.gd | NEW 2026-12-11, not fixed (scoped out) |
| C8 | Character mode, roofs: WalkInBuilding hides its roof (shadows only) whenever a party member is inside, whatever the camera does, so looking up indoors in HouseWest shows open sky over the walls, with the roof's shadow still falling. | walk_in_building.gd:15-24 | NEW 2026-12-11, not fixed |
| C9 | Character mode, cutaway: the shelter's Ceiling is tagged for the cutaway and the camera's sweeps never meet it, so nothing keeps the camera under it. Pitched down far enough (pivot 1.7 m + up to 4.1 m) the camera rises through the ceiling slab, which then fades; pitched up it drops back under and the ceiling turns solid. Dragging across that height pops the ceiling and briefly clips the near plane through the 0.2 m slab. Walls behind a close camera fade as in normal mode. | wall_cutaway.gd:140-187; ceiling.gd; crpg_camera.gd `_room_above` (Area3D unseen) | NEW 2026-12-11, not fixed |
| C10 | Character mode, missing ceilings: only the shelter floors, fusion_chamber and spider_cave author ceilings. Every other interior (inn, camp, test areas, walk-in buildings with the roof hidden) is open on top, so looking up shows sky, or an underground level's background colour. Also likely, not verified: at the horizon the far view shows grass and terrain LOD built for a downward view, and at 65° up close behind a unit its own body can fill the frame (units are excluded from the sweeps). | world/*.tscn (grep `ceiling`) | NEW 2026-12-11, not fixed |
| C6 | Untagged walls had no fade, so they pulled the camera close, and any solid thing grazed by the sweep made it jump (up to 23 m in one frame in the inn). | probe: `tools/_probe/camera` (local) | FIXED 2026-12-27: nothing solid moves the camera in the open. Quarry: jumps while panning 61 to 2, while turning 36 to 2, never under the floor. |
| C11 | The near rim of a 4 m pit hides whoever stands at its bottom at the normal pitch; only their x-ray silhouette shows (pits.md PIT-9). | crpg_camera.gd `place_of` | OPEN |

### Review 2026-11-15 (HEAD 14cb4ad9)
| id | Issue | Evidence | Cause | Sustainable fix | Root | Size | Status |
|---|---|---|---|---|---|---|---|
| WLD-15 | Rows C1-C5 were unchanged at review (C1-C4 fixed 2026-11-30). New: xray_silhouettes.gd (one per CRPGCamera, guarded by `_camera.current`, correct per world) shares only a convention with the cinematic silhouette beat: do not touch a `material_overlay` that is not yours. A third user of `material_overlay` would break both. | crpg_camera.gd:246, :307, :313-314; camera_director.gd:55-58, :29-34, :39-41; overworld_camera.gd:12-14; xray_silhouettes.gd:148, :225, :291-295 | The camera binds to global relays and the global leader instead of its own world. The overlay convention has no owner. | The camera asks `WorldManager.area_of(self)` or its own World3D and ignores turns and endings from other worlds; it listens to `world_focused`. Give CharacterModel one small overlay stack before a third `material_overlay` user appears. | R1 | S each | KNOWN (C1-C5) |

## Tests
- tests/cinematic/test_the_seam.gd:65 (has_control during a cutscene)
- tests/interaction/test_intent_has_one_owner.gd:189, :345
- tests/world/test_the_cathedral_is_a_room_not_a_menu.gd:150
- tests/world/test_the_tactical_view_clears_the_haze.gd (overworld tactical view)
- tests/interaction/test_the_camera_stays_above_ground.gd (turned round on a 40° slope it stays above the ground and is lifted, not pulled in; under a roof it stays below it; a wall does not move it and turning past a pillar never jumps; a new focus over a ridge never takes it into the ridge; a glide to a unit indoors ends inside, not on the roof)
- tests/interaction/test_the_camera_follows_the_selection.gd (selecting binds it; after a WASD-style unbind a move order leaves it unbound; a new selection moves it, centred; a selection in another world does not; a turn here binds it and a selection mid-fight does not take it; another world's fight ending does not let go, this world's goes back to the selection; a followed unit freed is let go where it stood)

- tests/interaction/test_the_camera_character_mode.gd (in the fixture world, through `_unhandled_input`: a middle-drag cannot lift the normal view above the horizon; V is refused while a blocking screen is open; V binds the selected unit; a drag looks up 60° over open ground without being lifted out of it; V again restores the normal distance and the yaw from before the drag, and pitch follows zoom; the bound unit freed leaves the mode and WASD pans again)

Gaps: nothing covers the middle-mouse drag, Home, the no-unbind leash in a fight, travel back into a resident world (C3), or input to unfocused cameras (C2).
