# Terrain3D patches

Our `addons/terrain_3d/bin` is Terrain3D 1.1.0 (tag `v1.1.0-stable`) with these two patches, built against godot-cpp 4.4 (commit `b0e3b1e`).

- `godot_4_4.patch`: lets 1.1 run on Godot 4.4. Not needed from 4.5 on.
- `bake_displacement.patch`: `Terrain3D.bake_displacement(region_location)` and the signal `displacement_baked(region_location, offsets)`. They tell how far the ground is drawn from its stored heights. The addon's own displacement shader is run over the region, so there is no second copy of the formula. Drop it if the addon gets such a call of its own.

Build, in a clone of https://github.com/TokisanGames/Terrain3D with its godot-cpp submodule at the commit above:

    git checkout v1.1.0-stable
    git apply <here>/godot_4_4.patch <here>/bake_displacement.patch
    scons platform=windows target=editor
    scons platform=windows target=template_release

Then copy the two DLLs from `project/addons/terrain_3d/bin` with the Godot editor closed.
