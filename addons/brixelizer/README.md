# Brixelizer GI in Godot 4.4.1, without changing the engine

> Not switched on. The empty file `.gdignore` in this folder keeps Godot from loading it; delete it to try the add-on.
> Copied 2026-12-24 from a separate test project. `test/` holds its room and measuring scripts (their paths still point at that project).
> "project/", "ext/", "tools/" and "out/" below mean that project; the pictures and films are not kept here.

AMD's Brixelizer and Brixelizer GI (FidelityFX SDK 1.1.4, MIT licence) running as a GDExtension, in a small test room beside Godot's own SDFGI.

- `out/compare.jpg`: four cameras, seven versions
- `out/moving.mp4`: 10 s, moving lamp and box; the lamp goes off at 6.5 s

## Short answer

It runs without an engine patch. In this room it is **not a clear improvement**. It has cleaner edges and corners and leaks far less light through thin walls. It is also too bright until turned down, costs about twice as much, and reacts very slowly: when the lamp goes off, the room stays lit for seconds.

## What works

- The distance fields match the room, including the 1 cm tent sheets.
- Bounced light reaches the materials in the same frame. Nothing in the engine was changed.
- No black smudge or pale line at the foot of the tent, and no light or dark lines along wall edges. SDFGI shows these at both cell sizes.
- The dark corridor behind the 5 cm wall: average leaked light 0.0004 as is and 0.0001 turned down (0.2 m), against 0.0108 for SDFGI at 0.2 m and 0.0003 at 0.1 m. SDFGI's brightest leak is over ten times brighter than Brixelizer's. A faint orange glow remains with Brixelizer.
- With nothing moving, the picture is steady (at most 3 of 255 levels over 2 seconds, lamp off, one camera).

## What is wrong

- **Too bright as it comes.** 2.0 to 2.2 times the correct bounced light at 0.2 m, 2.4 to 2.9 times at 0.1 m. Turned down to 0.7 it is 1.0 to 1.1 times. That number was fitted to this room and may not suit another. SDFGI, not tuned, is 0.85 to 0.96 (0.2 m) and 0.70 to 0.96 (0.1 m).
- **No closer to the correct picture overall.** Average error with Brixelizer at 0.7: 40 %, 42 %, 25 % in the three lit views. SDFGI at 0.1 m: 34 %, 44 %, 43 %. The colour is more orange than the reference.
- **Slow.** After the lamp goes off, the bounced light takes about 6 seconds to halve (1920x1080, 60 pictures a second, turned down to 0.7). SDFGI has made about 80 % of its change in half a second. AMD's code averages over 64 samples in several places one after the other. Trying the first stage without its averaging did not help.
- **The moving box has dark, blotchy sides.** Godot writes its motion information after the point where this runs, so only camera movement is known. That is the likely cause; it was not proved.
- **It only learns light from what has been on screen.** A lit area the camera has not seen gives no light. Starting in the corridor, no light from the room arrived at all.

AMD's own sample program was not run, so a fault in this port cannot be ruled out for the brightness, the slowness or the blotches.

## Cost (RX 5700 XT, 1920x1080, main view)

| | Extra GPU time, nothing moving | One box moving | Extra video memory |
|---|---|---|---|
| SDFGI 0.2 m | 1.0 ms | 1.1 ms | 414 MB |
| SDFGI 0.1 m | 1.3 ms | 1.3 ms | 414 MB |
| Brixelizer 0.2 m | 2.4 ms | 2.6 ms | 529 MB |
| Brixelizer 0.1 m | 2.6 ms | 2.9 ms | 529 MB |

Of the Brixelizer time, the distance fields take 0.2 ms with nothing moving and 0.4 to 0.6 ms with the box moving. The light takes 2.0 to 2.2 ms. It works at half resolution (AMD's sample setting); at full resolution the light takes 5.6 ms. This is a tiny room: the game has far more geometry, which was not measured.

## How the comparison was made

- Same cameras, exposure, lamp, sun and sky. Ambient light and sky reflections are off in every version, so everything that is not direct light is bounced light.
- SDFGI has occlusion on, energy 1, and reads the sky. Brixelizer reads a small copy of the same sky.
- The reference is a path tracer written for this room: 8 bounces, 500 samples, slightly noisy.
- All materials are matt. Glossy reflections run and cost about 0.2 ms more, but one test picture showed no clear difference, so they are not judged.
- In the film the box receives SDFGI light but does not block or bounce it (Godot's dynamic setting). In Brixelizer it does both.

## What the game would need without a patch

- **A scene list.** Godot does not hand out its mesh data on the GPU, so each mesh that takes part needs a second copy, added and removed as areas load.
- **Every material changed.** Each shader must read the bounced light and write it to `IRRADIANCE`. Built-in StandardMaterial3D materials would have to become shader materials.
- **Terrain.** Terrain3D builds its ground in its shader, so a separate mesh would have to be made from the height data.
- **People.** Skinned bodies would receive light but not block or bounce it, unless given simple stand-in shapes such as capsules.
- **Day and night sky.** A small sky picture, redrawn as the time changes. The slow reaction matters less there than for lamps, spells and explosions.
- **See-through things and particles** get no correct light, because the result only covers the solid surface behind them.

## What a patch would save

- The material changes: the engine could add the light itself, as it does for SDFGI.
- The second copy of the meshes.
- Motion information early enough for moving things.

A patch would **not** by itself fix the slowness, the brightness, or light being learned only from the screen. Those come from the method, or from a fault still to be found.

## Files

- `ext/src`: the extension. `ext/ffx`: AMD's code; the C++ is unmodified, the shaders are patched by `tools/build_shaders.py`.
- `project`: the test project; options are listed at the top of `room/room.gd`. `tools/run.sh` runs it.
- `LICENSE_AMD_FidelityFX.txt`: AMD's licence.
