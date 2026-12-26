# Emberlight (bounced light and reflections)

**Files:** `systems/light_system/ember_world.gd`; the add-on `addons/emberlight/` (passes, reflections, its own README) and `addons/emberlight_map/` (the library with the map of the room)
**Autoloads owned:** none. GameSettings makes and frees the one node.

## Purpose
A test, off by default. Where it is on, light that comes back from walls and floors replaces the area's flat ambient light, and smooth surfaces mirror the room. It works in areas whose id starts with one of `AREAS` (the shelter). It does not own lamps, materials or environments: it reads them.

## State it owns (source of truth)
| State | Where | Persisted? (save key) |
|---|---|---|
| OFF, LOW (bounced light) or HIGH (reflections too) | `GameSettings.global_illumination` (settings.md) | `[display] global_illumination` in settings.cfg, default OFF |
| `ambient_floor` (1.0): how much of the flat ambient stays where no other light comes. 1: an unlit room is as dark as without Emberlight. It gives way where light arrives | ember_world.gd | no |

## Derived / cached state
- **The map:** every solid mesh of the area as triangles with one colour a surface (`_place_geometry`), made when it starts. A piece whose transform changes (a door, a dragged crate) is handed over anew each frame and put back after `SETTLE` seconds at rest. A freed node is taken out.
- **People:** the nearest `MAX_PEOPLE` visible units, one capsule a limb read from their bones each frame (`LIMBS`), one mean colour a body.
- **Lamps:** read every frame from the area's OmniLight3Ds, so a lamp that dims, moves or goes out is followed. The nearest `MAX_LAMPS`.
- **Shaders:** a changed copy of each material's shader, kept for the session once made (`_made`), so switching and travelling do not compile them again.

## Public surface
- **Calls in:** GameSettings `_apply_global_illumination`; going between LOW and HIGH makes the node anew.
- **Signals in:** WorldManager `world_focused` (start), `world_loading` (let go); SceneTree `node_added` (materials of new things, only while on).
- **Signals out:** none. `left_out` lists the materials that could not take part, and why.

## How the materials take part
No material, resource or node is changed. `RenderingServer.material_set_shader` puts the changed copy behind the material's RID: the same code plus one call at the end of `fragment()`. Its values stay where they are, and changes the game makes to them still arrive. When Emberlight lets go the original goes back. A StandardMaterial3D does not say which shader it uses; Godot hands it to any node in the group `_native_shader_source_visualizer` (`_shader_of`), one a frame.

Left out: unshaded and see-through shaders (hair, X-ray, path lines, sight darkness). See-through surfaces cannot use a light worked out for what is behind them.

## Assumptions and invariants
- Any part missing or failing (library, script, include, shader, video memory) only leaves it off, with one warning. It asks the card for `ROOM_NEEDED` MB first, because the engine itself goes down when an upload finds no memory.
- How much it shows depends on how light the surfaces are. The shelter's walls use `world/shelter/shelter_wall.tres` (light, 12-24): with it lit parts are 7-13 % brighter, against 4-6 % with the old dark grid.
- The picture is kept before see-through things are drawn: SightMask's darkness is one of them and would otherwise count as dark walls.
- No SDFGI, VoxelGI or reflection probes in the same area.

## Lifecycle
Off: no node, no passes, no changed shader. On: starts a few frames after an area gets the focus, frees everything when another area loads. Nothing of it is in a save.

## Known issues
| # | Issue | Evidence | Status |
|---|---|---|---|
| EMB-1 | Only OmniLight3D and at most 16 of them. No spot lights, no DirectionalLight3D yet. B7 has 22 lamps; the farthest are left out. | `_lamps` | NEW |
| EMB-2 | Meshes that join after the start (dropped loot, spawned props) take light but are not in the map. | `_place_geometry` | NEW |
| EMB-3 | A StandardMaterial3D that switches a feature on or off meanwhile gets Godot's own shader back until the area is entered again. | `_take` | NEW |
| EMB-4 | With the whole machine out of memory the engine can still go down while it starts. | `_room_on_the_card` | NEW |
| EMB-5 | Once the game went down while Emberlight was switched off and on again at once, with another program drawing on the same card. Fourteen repeats did not bring it back; cause unknown, short memory suspected. | — | NOT REPRODUCED |
| EMB-6 | When there is too little video memory it stays off although the setting says Low or High; only the console says so. | `_give_up` | NEW |
| EMB-7 | Untried with pits. | `_hang_on`, `_changed`, `_in_a_pit` | FIXED: the camera's own passes run after these, the shader copies write depth, and what is in a pit is neither in the map nor among the moving things. A pit's bounced light is the light at its mouth, fading with depth (pits.md) |

## Tests
None of its own; every_script_parses covers the scripts. It needs a graphics card, so headless runs never make it.
