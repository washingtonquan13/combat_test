# Emberlight map

The compiled part of Emberlight: AMD Brixelizer distance fields of the place, people as capsules. Source in `src/native`; `src/build.bat` builds it with AMD's code from `../brixelizer/src/ffx` and a built godot-cpp 4.4 (set `GODOT_CPP`).

> The game loads it when Emberlight is switched on, see `docs/systems/emberlight.md`.

AMD FidelityFX, MIT: `LICENSE_AMD_FidelityFX.txt`. godot-cpp, MIT.

`src/ffx_changed/ffx_brixelizer.cpp` is AMD's file with one change of ours, marked "Emberlight:". The library and the shaders in `addons/emberlight` belong together: copy both or neither.
