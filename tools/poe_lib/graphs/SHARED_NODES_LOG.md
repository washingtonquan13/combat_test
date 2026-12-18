# Shared nodes log (2026-12-17)

Helper nodes that were defined in more than one batch moved to `tools/poe_lib/poe_nodes_shared.gdshaderinc`.
Each node there has its own guard, `POE_NODE_<FUNCNAME_UPPER>`. This log lists the copies that differed in
meaning, which version was kept, and the call sites that changed. The PoE `.ffx` node source decided every case.

## Copies that differed in meaning (kept version first)

| Node | Kept | Wrong copy, and how it was wrong |
|---|---|---|
| NormalTexToTbn | prelight_01 `(x, y, scale)` | texturing_03 `(x, y)` left out the node's `Scale` uniform (PoE default 1). The three texturing_03 calls now pass `1.0`. |
| TileGroundUVs | prelight_01 `vec2 tiling` | texturing_03 used `float tiling`, but PoE `tile_ground_tiling` is a float2 object uniform. The `poeg_mask_animated_particle` parameter is now `vec2`. texturing_01's `poeg_data_groundcolor` and `poeg_data_groundglossiness` also changed to `vec2` to match. |
| MaterialOverrideNormal | texturing_03 `(sampler2D, uv, mode)`, which samples inside the node as PoE does | prelight_01 took a texel that was already sampled. The bodies were otherwise the same. The three prelight_01 calls were updated. |
| PerlinNoise31 | uv_01 structure with `normalize(poe_hash3i(ivec3(cell)) - 0.5)` | texturing_03 hashed the float bits of the corner with `poe_hs`. PoE uses `hash3u3fStable(uint3(cell))`, an integer-cell hash, so texturing_03's noise was a different pattern. uv_01 used `/(len + 1e-5)` where PoE uses `normalize`, which is almost the same. |
| Noise31 | `poe_vn` from poe_nodes (PoE vnoise31) | texturing_03 hashed float bits with `poe_hs`, which is wrong. Nothing called it. |
| Hex node (EvolvingNoise21/23) | uv_01 body, with `roundEven` | uv_01 used `round`. HLSL `round` rounds half to even, so the GLSL match is `roundEven`. prelight_01 already used `roundEven`. |
| EvolvingNoise21 | uv_01 `poe_evolvingnoise21` | prelight_01 `poe_evolving_noise21` was the same maths under another name, with its own grid helpers (`poe_grid_to_skewed`, `poe_skewed_to_grid`, now removed). |
| FieldSample | texturing_03 `poe_field_sample`, renamed `poe_fieldsample`, using `texture()` | PoE SampleTextureField samples with the normal mipmapped sampler and uses mip 0 only for the texel size. texturing_03 used `textureLod(..., 0)`. |
| SelectChannel | `uint` index, as in PoE and particles_01 | texturing_02 took an `int` index. Its two calls now pass `uint(texture_channel)`. |

## Cosmetic differences (one copy kept)

- Power and Divide: the copies in prelight_01, texturing_01 and texturing_02 were identical.
- RampNorm: texturing_02 and texturing_03 differed only in parameter names.
- GradToNormalYFix existed three times: texturing_02 under `POE_NODE_FIELDOPS`, texturing_03 under
  `POE_NODE_GRADTONORMALYFIX`, and prelight_01 as `poe_grad_to_normal_yfix`. Because the guards differed,
  zz_all got a redefinition error.
- Field ops existed twice under one guard but with different names: texturing_02 `poe_fieldmul` etc. and
  texturing_03 `poe_field_mul` etc. With texturing_02 included first, texturing_03's calls were undefined.
  The kept names are texturing_02's, with no underscore.
- normal2: prelight_01 `poe_normal_to_grad` and `poe_grad_to_normal` are now `poe_normaltograd` and `poe_gradtonormal`.
- These were in one file but are generic, so they moved unchanged: CombineWorldNormals, GetGroundTBN,
  material override albedo/spec, HSV/GrayScale, SampleInputTriplanar, CombineTbnNormals,
  FieldToTbnNormalYFix, WorleyNoise31, EvolvingNoise23 and the lin node.

## Guards renamed to match the function name

- prelight_01: `POE_NODE_FIELDGROUP` is now `POE_NODE_FIELDGROUP_FRAME`.
- texturing_02: `POE_NODE_PXLMASK` is split into `POE_NODE_PXLMASK_CUR` and `POE_NODE_PXLMASK_OP`.
- uv_01: `POE_NODE_MUDDLEBASE` is now `POE_NODE_MUDDLE_BASE`, and `POE_NODE_MUDDLETSEL` is now `POE_NODE_MUDDLE_TSEL`.

## Still open (files owned by other agents, not edited)

These are open as of `python -I guard_diff.py`:

- prelight_02:
  - `poe_rampnorm` under `POE_NODE_RAMPNORM` has a body without the mirror, which is wrong.
  - `poe_combine_tbn`, `poe_combine_world_normals` and `poe_evolving23` sit inside guards
    (`POE_NODE_COMBINETBNNORMALS`, `POE_NODE_COMBINEWORLDNORMALS`, `POE_NODE_EVOLVINGNOISE23`) that the shared
    file already defines. Once both are included, those blocks are skipped and the functions are undefined.
  - It has its own normal/grad copies (`POE_NODE_NORMALGRAD`), its own `poe_ntex2tbn` and its own `poe_ground_tbn`.
  - `poe_tile_ground_uv` takes a `float` tiling, which is wrong.
  - `poe_randdirincone` duplicates particles_01 `poe_randomdirectionincone`.
- vertex_01: has its own `poe_perlinnoise31` and `poe_evolvingnoise21` with different bodies under the shared
  guards. If shared is included first, vertex_01's helpers in those blocks (`poe_perlinnoise31_g`,
  `poe_evolvingnoise21_node`, `poe_evolvingnoise21_term`) are skipped.
- particles_01: its Power, Divide and SelectChannel are identical to the shared ones and use the same guards,
  so they are harmless (reported as WARN only).
