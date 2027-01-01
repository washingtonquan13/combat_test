# CACAO

AMD FidelityFX CACAO (ambient occlusion, MIT, commit 0ddca95) as a Godot 4.4 `CompositorEffect`, Forward+. It takes the place of Godot's own SSAO: same Environment settings, same place in the materials. No engine change, no change to a material. In the game `systems/light_system/contact_shadows.gd` hands it the camera on screen.

```gdscript
var cacao := preload("res://addons/cacao/cacao_effect.gd").new()
cacao.switch_on(camera)     # camera: the Camera3D on screen
cacao.switch_off()          # Godot's SSAO is back
```

It follows `ssao_enabled`, radius, intensity, power, detail, horizon, sharpness, light affect and AO channel affect of the Environment in use. `quality`, `half_size`, `adaptive`, `blur`, `fade` start as the project's settings for Godot's SSAO and mean the same.

## How it gets into the materials

Godot asks twice a frame whether SSAO is on: first to know whether to work it out, later to know whether materials shall read it. The effect answers no the first time, writes AMD's result into the texture Godot would have used (`rb_ssao/final`) and answers yes the second time. Between frames the renderer is told no again; the Environment resource is never written.

## Beside Godot's SSAO

Both descend from Intel's ASSAO. Dev PC, 1920 x 1080, medium quality, two blur passes, all passes, 31 December 2026:

| ms | Godot | CACAO |
| --- | --- | --- |
| half size (the game's setting) | 0.08 to 0.23 | 0.24 to 0.27 |
| full size | 0.44 to 0.57 | 0.43 to 0.48 |

CACAO keeps fine contact darkness at the game camera's distance, and its half size has no dot pattern in leaves. Godot moves the point it looks from 1 % of the distance towards the camera (16 cm at 16 m), CACAO 0.08 %, so with a radius of 0.3 m hardly anything is left of Godot's. In the finished picture the two differ by about 0.2 of 255 levels on average.

Both darken Emberlight's light, which is already darker in the same places: with a radius of 1.4 m the wide part is counted twice. 0.3 to 0.4 m leaves mostly contact darkness.

## Faults

- Whoever sets an SSAO property on the Environment while this is on gets Godot's SSAO instead for that one frame.
- One camera at a time. Other views of the same world have no occlusion meanwhile.
- The second answer goes to the renderer in the middle of a frame. The project renders on the main thread; not tried with a render thread of its own.
- A new camera needs its own `switch_on`; shaders and textures are kept for it. Tried in the game: another camera and its end, a moving camera, window size, another area and back, with and without Emberlight.
- Transparent things take no occlusion, as with Godot's SSAO.

## Shaders

`src/` holds AMD's HLSL with the three changes that `src/build_shaders.py` makes and lists; `shaders/` what comes out. Normals worked out from depth are left out, as Godot has normals. Comparison with Godot's SSAO: `tools/_probe/cacao.gd` (not in git).
