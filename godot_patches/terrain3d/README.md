# Terrain3D patches

Our `addons/terrain_3d` is Terrain3D 1.1.0 (tag `v1.1.0-stable`) with these three patches, its `bin` built against godot-cpp 4.4 (commit `b0e3b1e`).

- `godot_4_4.patch`: lets 1.1 run on Godot 4.4. Not needed from 4.5 on.
- `bake_displacement.patch`: `Terrain3D.bake_displacement(region_location)` and the signal `displacement_baked(region_location, offsets)`. They tell how far the ground is drawn from its stored heights. The addon's own displacement shader is run over the region, so there is no second copy of the formula. Nothing in the game uses it since 2026-12-31; leave it out at the next build unless something does by then.
- `editor_info_panel.patch`: script only, `src/ui.gd`. The plugin adds its info panel as a fifth child of the box that holds the editor's four 3D views; Godot 4.4.1 counts those children in an array of four, and our own build of the editor aborts. The panel goes inside the first view instead.

Build, in a clone of https://github.com/TokisanGames/Terrain3D with its godot-cpp submodule at the commit above:

    git checkout v1.1.0-stable
    git apply <here>/godot_4_4.patch <here>/bake_displacement.patch <here>/editor_info_panel.patch
    scons platform=windows target=editor
    scons platform=windows target=template_release

Then, with the Godot editor closed, copy the two DLLs from `project/addons/terrain_3d/bin` and `ui.gd` from `project/addons/terrain_3d/src`.
