# PoE graph registry header (spec v1)

Every `poeg_*` function in `poe_graphs.gdshaderinc` carries a structured comment block
directly above it. `gen_visual_nodes.py` reads these blocks and writes one native
`VisualShaderNodeCustom` per graph (see `VISUAL_NODES_PLAN.md`); nothing else describes a
graph. The .gdshaderinc text stays the single source of truth: the generator never reads
PoE files.

Lab/reference only: PoE-derived shader code never ships.

## Format

One tag per line, each line starting `// @`. The block ends at the function signature.
Free-text comment lines (`// ...` without `@`) may sit between tags and are ignored.

```
// @graph   general/alphaoperations/alphafade_bias.fxgraph
// @stage   PreLighting_Final
// @slot    inout albedo AlbedoColor
// @engine  vtx_alpha VertexAlpha
// @param   alpha_range vec2 0.0,1.0 "00. Alpha Range"
// @param   values_over_range vec2 1.0,0.0 "01. Values Over Range"
// @param   threshold float 0.75 "- Threshold"
// @status  unverified
void poeg_alphafade_bias(inout vec4 albedo, float vtx_alpha, vec2 alpha_range,
		vec2 values_over_range, float threshold) { ... }
```

### Tags

| Tag | Count | Form | Meaning |
|---|---|---|---|
| `@graph` | 1 | path under `graphs/` | The .fxgraph this ports. Function name is `poeg_<file stem lowercase>`; a clash gets a suffix (`_legacy`, `_<folder>`), recorded here. |
| `@stage` | 1+ | space-separated PoE stages | Stages the graph has nodes in. Picks the VisualShader tab(s) the node is offered in (plan section 3). |
| `@slot` | 0+ | `in\|out\|inout <param> <PoESlot>` | Pipeline slot the graph reads/writes. `PoESlot` from the slot table below. |
| `@engine` | 0+ | `<param> <EngineInput>` | Engine value the graph reads, from the engine table below. The generator supplies it. |
| `@param` | 0+ | `<param> <type> <default> "<PoE name>"` | A `custom_parameter` from the .fxgraph, in file order. Default is the .fxgraph value. The quoted name is the PoE label shown in the editor. |
| `@texture` | 0+ | `<param> <hints> "<PoE name>"` | A sampler parameter. `hints` are the Godot uniform hints, comma-joined, no spaces: e.g. `source_color,filter_linear_mipmap,repeat_enable`. |
| `@header` | 0+ | `<key>=<value>` | Graph header override (`blend=additive`, `lighting=disabled`, `alphatest=0.5`, `depth_write=off`, `cull=disabled`). Becomes a `render_mode` entry. |
| `@status` | 1 | `unverified` or `verified <lab>` | `verified` only after a lab render matched with the graph in use. |

### Parameter order rule

The signature lists parameters in tag order: `@slot`s, then `@engine`s, then `@param`s and
`@texture`s in .fxgraph file order. Each tag's `<param>` name must equal the signature
name at that position. The generator checks this and refuses a mismatch.

### Types

| Type | Default form | Uniform |
|---|---|---|
| `float` | `0.75` | `uniform float` |
| `vec2/vec3/vec4` | `0.0,1.0` | `uniform vecN` |
| `color3/color4` | `1.0,0.5,0.0` | `uniform vecN : source_color` |
| `bool` | `true` | `uniform bool` |
| `int{a,b,c}` | `b` | `uniform int`, editor shows a dropdown with the PoE option names in order |
| `curve` | `k0;k1;...` each key `x,y,in,out` (domain 0..1) | `sampler2D name`: a native CurveTexture, read with `poe_curvetex(name, x)`; `PLOOKUP_T` for 4-curve lookups. The default keys build the node's default Curve |

## Slot table (PoE name -> param name, GLSL type)

| PoESlot | param | type |
|---|---|---|
| UV | `uv` | vec2 |
| VertexUV | `vtx_uv` | vec2 |
| AlbedoColor (alpha in .a) | `albedo` | vec4 |
| EmissiveColor | `emissive` | vec3 |
| Normal / TBN normal | `tbn_normal` | vec3 |
| Glossiness | `glossiness` | float |
| SubsurfaceColor | `subsurface` | vec3 |
| Translucency | `translucency` | float |
| FrontScattering | `front_scattering` | float |
| VertexPosition | `vtx_pos` | vec3 |
| VertexNormal | `vtx_normal` | vec3 |
| VertexColor | `vtx_color` | vec4 |
| WorldPosition | `world_pos` | vec3 |
| ViewPosition | `view_pos` | vec3 |
| Depth (custom) | `depth` | float |
| BlurOffset | `blur_offset` | vec2 |
| PixelTmpN / VertexTmpN | `pixel_tmpN` / `vtx_tmpN` | vec4 |
| SpecularColor | `specular_color` | vec3 |
| SpecularPower | `specular_power` | float |
| Indirect.w (ambient occlusion) | `ambient_occlusion` | float |

A graph-local intermediate that two graphs pass between stages (e.g. `collapse_field`)
uses a PixelTmp slot.

## Engine input table

| EngineInput | param | Godot source (generator) |
|---|---|---|
| Time | `time` | `TIME` |
| VertexAlpha | `vtx_alpha` | `COLOR.a` (vertex) / varying |
| VertexColor | `vtx_color` | `COLOR` |
| RandomSeed | `random_seed` | `INSTANCE_CUSTOM.x` / particle seed varying |
| NodeIDHash | `node_id_hash` | `uniform float node_hash` |
| ParticlePhase | `particle_phase` | `INSTANCE_CUSTOM.y` (lifetime fraction) |
| WorldNormal | `world_normal` | `NORMAL` -> world |
| CameraPosition | `camera_pos` | `CAMERA_POSITION_WORLD` |
| ScreenUV | `screen_uv` | `SCREEN_UV` |
| SceneDepth | `depth_texture` | `hint_depth_texture` uniform |
| Model | `model` | `MODEL_MATRIX` |
| Projection / InvProjection / View | `proj` / `inv_proj` / `view` | `PROJECTION_MATRIX` / `INV_PROJECTION_MATRIX` / `VIEW_MATRIX` |

Engine textures (ground, override maps) are `@engine <param> <Name>` with a `sampler2D` param.
`@stage` lists PoE stage names space-separated. An `int{...}` default is the option name.

New engine inputs are added to this table first, then used.

## Particle slots and engine inputs (from VISUAL_NODES_PLAN.md section 5)

Paste under "Slot table". Slots are `inout` unless the graph only reads (`in`) or only writes
(`out`), same rule as today. PoE units and frame (cm, -Z up, seconds).

| PoE slot (`ParticlesUpdate::`) | Param | Type |
|---|---|---|
| Position | `p_pos` | vec3 |
| Velocity | `p_vel` | vec3 |
| KinematicVelocity | `p_kin_vel` | vec3 |
| AngularVelocity | `p_ang_vel` | vec3 |
| KinematicAngularVelocity | `p_kin_ang_vel` | vec3 |
| Acceleration | `p_accel` | vec3 |
| Rotation | `p_rot` | vec4 (quaternion xyzw) |
| Scale | `p_scale` | vec3 |
| UniformScale | `p_uscale` | float |
| Size | `p_size` | float |
| InverseMass | `p_inv_mass` | float |
| InverseTensor | `p_inv_tensor` | vec3 |
| Color | `p_color` | vec4 |
| ParticlePhase | `p_phase` | float |
| ParticlePhaseDelta | `p_phase_delta` | float |
| ParticlePhaseIndex | `p_phase_index` | uint |
| ParticleDuration | `p_duration` | float |
| ParticleUpdateSpeed | `p_update_speed` | float |
| ParticleSeed | `p_seed` | float |
| CustomData | `p_custom` | float |
| CustomFlag0..3 | `p_flag0`..`p_flag3` | bool |
| AlongDirection | `p_along` | vec3 |
| BoneEmitter, BoneIndex, BoneFrac | `p_bone_on`, `p_bone_index`, `p_bone_frac` | bool, uint, float |
| MeshEmitter | `p_mesh_on` | bool |
| EmitterUVs | `p_emitter_uv` | vec2 |
| BoxSize | `p_box_size` | vec3 |
| IsAlive, IsSpawned, IsRespawned, IsNewEmitter | `p_alive`, `p_spawned`, `p_respawned`, `p_new_emitter` | bool |
| IsCulled, IsCulledThisFrame, IsDynamicCulled, TriggerDynamicCulling | `p_culled`, `p_culled_now`, `p_dyn_culled`, `p_dyn_cull_trigger` | bool |
| EmitterPhase | `e_phase` | float |
| EmitterPosition, EmitterVelocity, EmitterSize | `e_pos`, `e_vel`, `e_size` | vec3 |
| PositionOnShape | `e_shape_pos` | vec3 |
| FrameFrac | `frame_frac` | float |
| SpawnPosition, SpawnDirection, SpawnVelocity, SpawnAngularVelocity | `s_pos`, `s_dir`, `s_vel`, `s_ang_vel` | vec3 |
| SpawnRotation | `s_rot` | vec4 |
| SpawnScale | `s_scale` | vec3 |
| SpawnSize, SpawnMass | `s_size`, `s_mass` | float |
| SpawnColor | `s_color` | vec4 |
| SpawnInverseTensor | `s_inv_tensor` | vec3 |
| SpawnEmitterUVs | `s_emitter_uv` | vec2 |
| SpawnBoneEmitter, SpawnBoneIndex, SpawnBoneFrac, SpawnMeshEmitter | `s_bone_on`, `s_bone_index`, `s_bone_frac`, `s_mesh_on` | bool, uint, float, bool |
| VertexGroupID, Connection | `p_group_vtx`, `p_connection` | uint |

| PoE slot (`ParticlesPhysics::`) | Param | Type |
|---|---|---|
| EnablePhysics, EnableCollision | `ph_on`, `ph_collide_on` | bool |
| Force | `ph_force` | vec3 |
| WindVelocity | `ph_wind` | vec3 |
| Gravity | `ph_gravity` | vec3 |
| AirDensity, AirResistance | `ph_air_density`, `ph_air_resistance` | float |
| Collision | three params: `ph_hit` bool, `ph_hit_normal` vec3, `ph_hit_depth` float |

| PoE slot (`ParticlesRender::`, draw material) | Param | Type | Unwired source in the draw shader |
|---|---|---|---|
| ParticlePhase / VertexParticlePhase | `particle_phase` | float | `INSTANCE_CUSTOM.y` |
| CustomData / VertexCustomData | `particle_custom` | float | `INSTANCE_CUSTOM.z` |
| EmitterPhase / VertexEmitterPhase | `emitter_phase` | float | `INSTANCE_CUSTOM.w` |
| ParticleDuration / VertexParticleDuration | `particle_duration` | float | must be wired (uniform) |
| VertexParticlePosition | `particle_pos` | vec3 | `MODEL_MATRIX[3].xyz` |
| VertexParticleScale | `particle_scale` | vec3 | lengths of the `MODEL_MATRIX` basis columns |
| VertexParticleRotation | `particle_rot` | vec4 | must be wired |
| VertexParticleVelocity | `particle_vel` | vec3 | must be wired; velocity does not reach the draw shader |
| VertexParticleHidden | `particle_hidden` | bool | - |
| EmitterUVs / VertexEmitterUVs | `emitter_uv` | vec2 | must be wired |

Pixel-stage variants read the vertex value through a varying. Render graphs with vertex and
pixel stages follow the `_vs` / `_ps` rule of section 3.

Engine-input rows to add to the engine table (all `@engine`, read-only):

| PoE node | Param(s) | Godot source |
|---|---|---|
| ReadParticleEmitterData `.seed` | `emitter_seed` float | uniform, set per emitter |
| ReadParticleEmitterData `.emitter_phase`, ReadParticleEmitterPhase | `emitter_phase` float | uniform, set per emitter |
| ReadParticleEmitterData `.delta_time` | `delta_time` float | `DELTA` |
| ReadParticleEmitterTransform `.translation`, `.rotation`, `.scale` | `emitter_pos` vec3, `emitter_rot` vec4, `emitter_scale` vec3 | from `EMISSION_TRANSFORM` |
| ReadParticleEmitterTransform `.last_translation` | `emitter_prev_pos` vec3 | `emitter_pos - EMITTER_VELOCITY * DELTA` |
| ReadParticleEmitterTransform `.last_rotation` | `emitter_prev_rot` vec4 | not kept by Godot: equals `emitter_rot` unless a uniform is fed |
| ParticleGroupID `.id`, `.group_index` | `group_member` uint, `group_index` uint | `INDEX % group_size`, `INDEX / group_size`, `uniform int poe_group_size` |
| ParticleIndex | `particle_index` uint | `INDEX` |
| SyncedRandomSeed | `synced_seed` float | existing `synced_seed` uniform |
| DynamicFloat/2/3/4, DynamicBool, EpkFloat3 | ordinary `@param` with the PoE label | a material parameter set by the driver |
| ReadParticleEmitterFlags, ReadParticleEmitterLockFlags | `@param bool` per flag read | set by the driver |

The few uniforms these need (`poe_group_size`, `emitter_seed`, `emitter_phase`) are declared
once in a new `tools/poe_lib/poe_particles.gdshaderinc`, included by the state nodes.

### What cannot map (mark `@status unverified-partial`, keep it compiling, take the missing value as an `in` param)

| PoE feature | Graphs (of 168) | Why |
|---|---|---|
| Reading other particles: BroadcastParticleGroup*, ReadParticleGroupAtIndex/Offset, chains, sort | about 10 | a Godot particle shader sees only its own particle |
| Emitter bones and mesh emitters: GetEmitterBonePosition / Prev / GroupLength / FindEmitterBoneIndex, GetMeshEmitter* | about 20 | no skeleton or mesh data in a particle shader; possible only as textures fed by a driver script, which is not planned |
| Scene colliders by id, collision plane, line of sight: IsColliderID, SceneColliders*, GetColliderByID | about 6 | Godot gives `COLLIDED`, normal and depth only, from GPUParticlesCollision nodes; no ids, no contact solver |
| Global wind field: SampleGlobalWind | 2 | no engine wind; a uniform vector stands in |
| Dynamic culling: DynamicCullingAggression, culling flags | about 7 | no equivalent; flags port as plain bools that stay false |
| Sub-frame spawn fraction (FrameFrac, ParticleSubFrameFrameFrac) | 35 read it | Godot does not expose it; the Spawn Write node passes 0. Fast-moving emitters lose PoE's in-between spawn positions |
| Emitter previous rotation, per-frame emitter slots written by emitter graphs and read later by update graphs | - | start and process are separate functions; update graphs get emitter values from State Read instead |
| Per-particle state beyond the 5.2 layout | about 10 | 24 USERDATA floats |
| PoE emission modes and Lifetime-stage graphs (5 graphs) | 5 | Godot owns spawn timing; these port as functions but have no driver |

### Graphs ported as `_emit` + `_update` pairs (or `_vs` + `_ps` for draw graphs with both stages)

`liquid_drip`, `liquid_splash`, `conditions/condition_collision`, `conditions/elapsedfromcondition`,
`groups/syncedspawn`, `physics/spawnwithnocollision`, `lightning_balllightning/custom_3dlight_lifetime`,
`lightning_balllightning/custom_release`, `sandgolemancer/custom_vortexforce`, and legacy
`ashes`, `blooddrop`, `sparks`, `waterdrop`. Of the other 155: 59 are emit only, 51 update
only, 45 are draw-material graphs.

## Godot rules every graph follows

- **One sampler hint set per function.** Godot refuses one function called with textures of
  different filter/repeat/hint. When a material holds two entries of the same graph whose
  `@texture` hints differ, it needs a renamed copy of the function per hint set.
- **No overloading, no parameter named like a global uniform** (`time_override`,
  `synced_seed`, `poe_group_size`, `emitter_seed`, `emitter_phase`).
- **Macro calls stay on one line** (Godot's preprocessor fails on multi-line macro
  arguments).
- **dFdx/dFdy** only inside `#ifndef POE_PARTICLES`.

## Lab graph files

`lab_graphs/*.gdshaderinc` are the four labs' first conversions. Some fold custom parameters
to the lab's values, so they carry no registry headers. They retire as each lab moves onto
the canonical functions here.
