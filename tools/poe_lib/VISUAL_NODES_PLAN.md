# PoE graphs as native VisualShader nodes: implementation plan

Status: plan only, nothing built. Lab/reference library, nothing ships.

Decision this plan carries out: the authoring layer is Godot's own VisualShader. A generator
reads the registry headers and writes one `VisualShaderNodeCustom` script per ported graph, so
each PoE graph shows up in the Add Node menu. No custom material resource, no custom Inspector
editor. Text `.gdshader` materials keep working unchanged (the nodes call the same `poeg_*`
functions from the same include files).

Source citations are to Godot 4.4.1 at `D:/godot_4.4.1_custom/godot`:
`VS` = `scene/resources/visual_shader.cpp`, `VSP` = `scene/resources/visual_shader_particle_nodes.cpp`,
`ED` = `editor/plugins/visual_shader_editor_plugin.cpp`, `ST` = `servers/rendering/shader_types.cpp`,
`PP` = `servers/rendering/shader_preprocessor.cpp`.

---

## 0. What the engine gives us (facts the design rests on)

| Fact | Where |
|---|---|
| Port types: float, int, uint, vec2, vec3, vec4, bool, transform (mat4), sampler. No arrays, no structs. | VS:459 |
| A custom node's only "properties" are dropdowns (`_get_property_count/_name/_options/_default_index`); the selection is saved on the node and read with `get_option_index(i)`. | VS:492-573, VS:777, ED:858-895 |
| `_get_code(input_vars, output_vars, mode, type)` is wrapped in `{ }`; output variables are declared before it (`simple_decl = false`). The node id is not passed. | VS:615-644, VS:820 |
| `_get_global_code(mode)` is emitted once per script per shader (deduplicated by class), with no node id. So a node cannot declare a uniform per instance. | VS:646-657, VS:2005-2019, VS:2544 |
| A sampler input port receives the connected parameter node's uniform name as its variable; unconnected it is an empty string. | VS:2054-2068 |
| Other port types are cast automatically between vector sizes. | VS:2070-2240 |
| Unconnected ports with a default become a local `n_in<id>p<port>` written with `%.5f`. A port with no default gives an empty string. | VS:2244-2298 |
| Only nodes reachable from the Output node are written. | VS:1968-1985 |
| Render modes come from the VisualShader's own mode/flag settings, built from the engine's render mode list. | VS:2550-2590, ST:419-422 |
| Final text order: render_mode, parameter uniforms, varyings, custom global code, GlobalExpression nodes, functions. | VS:2934-2938 |
| `#include` of a path already included is skipped by the preprocessor itself. Edits to an include recompile dependents. | PP:735-743, `scene/resources/shader.cpp`:91-130 |
| Adding a custom node to a VisualShader calls `update_ports()`, so nodes also work when a graph is built or loaded outside the editor. | VS:964 |
| The Add Node menu lists every global class deriving from `VisualShaderNodeCustom`, instantiates it, and hides it when `_is_available(mode, type)` is false. Name must be an ASCII identifier. Category is split on `/` into folders and prefixed `Addons/`. | ED:2113-2145, ED:1598-1600, ED:1647-1668, ED:2346-2362 |
| Particles mode: tabs Start, Start (Custom), Process, Process (Custom), Collide. Inputs: active, attractor_force, color, custom, delta, emission_transform, index, lifetime, number, random_seed, restart, time, transform, velocity (+ collision_normal/depth in Collide). No USERDATA input or output exists in VisualShader. | VS:3233-3313, VSP:1185-1432 |
| The shader language itself has USERDATA1-6, MASS, ACTIVE, EMITTER_VELOCITY, COLLIDED, COLLISION_NORMAL, COLLISION_DEPTH in particle functions, so a custom node's code can read and write them directly. | ST:339-402 |
| Start/Process output nodes rebuild TRANSFORM from position/scale/rotation ports; the two Custom tabs write `CUSTOM`, `VELOCITY`, `COLOR`, `TRANSFORM` raw. | VSP:1339-1432 |
| Spatial: `INSTANCE_CUSTOM` exists in `vertex` only; `COLOR` is writable in vertex, read-only in fragment; `CAMERA_POSITION_WORLD`, matrices in both; `SCREEN_UV` fragment/light only. | ST:75-78, ST:103, ST:125, ST:147, ST:151 |

---

## 1. Registry tag -> node mapping

Port order = function signature order (slots, engine inputs, params + textures in file order),
so the generator never reorders anything.

| Registry item | Node side | Emitted code |
|---|---|---|
| `@slot` `in` | input port, no default | variable as given |
| `@slot` `out` | output port | the output variable |
| `@slot` `inout` | one input port + one output port, same name | `out = in;` then the call takes `out` (the input may be an expression, so it must be copied first) |
| `@engine` | input port, no default | wired: the wire. Unwired: the node writes the built-in itself (table below). If that built-in does not exist in the current function, it writes `POE_UNWIRED_<name>`, so the compile error names the port that must be wired |
| `@param` float/vec/bool | input port with the header default | wired: the wire. Unwired: see "defaults" below |
| `@param` `color3`/`color4` | vec3 / vec4 port | wired from a native ColorParameter node (it already emits `source_color`, VS nodes :5871). Unwired: literal converted sRGB -> linear with `Color.srgb_to_linear()`, matching what a `source_color` uniform default does in the text shaders |
| `@param` `int{a,b,c}` | dropdown property on the node | integer literal from `get_option_index(i)` |
| `@param` `int` (plain) | int port with default | literal / wire |
| `@texture` | sampler port, fed by a native Texture2DParameter node (filter, repeat, colour/depth source are that node's own settings) | the uniform name, passed straight to the `sampler2D` argument |
| `@param` `curve` | sampler port ("curve keys"), see 1.3 | reads 10 texels into a local `vec4 k[10]` and passes `k` |

### 1.1 Defaults and precision

The engine writes unconnected defaults with five decimals (VS:2244-2298). That is not exact
enough for a port that must match the text shaders. The base class therefore ignores the
engine's `n_in...` temporary: when an input variable starts with `n_in`, `_get_code` writes its
own literal from `get_input_port_default_value(i)` with nine significant digits (round-trips a
32-bit float). The author still edits the value in the node's inline field; only the emitted
text changes.

A parameter becomes a material parameter (a `.mat` override, a per-instance value) by wiring a
native `*Parameter` node into the port. That is plain VisualShader and needs nothing from us.

### 1.2 Engine inputs: what the node writes when the port is left unwired

| Registry name | spatial vertex | spatial fragment | particles |
|---|---|---|---|
| `time` | `POE_T` | `POE_T` | `POE_T` |
| `vtx_color` / `vtx_alpha` | `COLOR` | must be wired (varying) for particles' vertex-stage value; plain `COLOR` otherwise | - |
| `random_seed` | `INSTANCE_CUSTOM.x` | must be wired (varying) | from the state node (5.2) |
| `particle_phase` | `INSTANCE_CUSTOM.y` | must be wired (varying) | from the state node |
| `node_id_hash` | float port with default 0; the author gives each node its own value | same | same |
| `camera_pos` | `CAMERA_POSITION_WORLD` | `CAMERA_POSITION_WORLD` | must be wired |
| `screen_uv` | must be wired | `SCREEN_UV` | - |
| `scene_depth` | sampler port: Texture2DParameter with source "Depth" | same | - |
| `model`, `view`, `projection`, `inv_projection` | `MODEL_MATRIX` etc. | same | - |
| `world_normal`, `world_pos` (as engine reads) | must be wired | must be wired (varying from the vertex glue) | - |

"Must be wired" from vertex to fragment uses native varyings (VaryingSetter / VaryingGetter
nodes), which is also the native answer for PoE's `VertexTmpN` scratch slots. `PixelTmpN`
scratch slots inside one tab are just wires.

Any frame conversion the registry table states for an engine input (`poe_g2p` and friends) is
written by the node in the unwired case only. A wired value is taken as already in the frame
the registry states for that parameter.

### 1.3 Curves

**Decided 12-17 (user): option C, Godot CurveTexture, native first.** Graph functions take
`sampler2D` and call `poe_curvetex` (poe_nodes); existing ports converted with
`convert_curves.py`. Exact `poe_curve8` stays for the labs. Revisit only if a curve visibly
suffers (hard steps). The table below is the original analysis.

PoE curves are `uniform vec4 name[10]` evaluated analytically by `poe_curve8`
(`poe_nodes.gdshaderinc` 112-116). The graph functions take `vec4 c[10]`. A port cannot carry
an array and a node cannot own a uniform, so one of these is needed:

| Option | Exact evaluation | Per node instance | Native wiring | Cost |
|---|---|---|---|---|
| A. Key texture (recommended): sampler port fed by a Texture2DParameter holding a 10x1 RGBA float image, one texel per key. The node does 10 `texelFetch` into `vec4 k[10]` and calls the unchanged function | yes, same float32 keys, same `poe_curve8` | yes | yes | 10 fetches per curve per pixel; curve values are a texture resource, not ten vectors |
| B. Fixed pool `uniform vec4 poe_curve_0..15[10]` declared in an include; dropdown on the node picks a slot | yes, identical to the text path | no: slots are shared and unnamed, cap of 16 | no | slot bookkeeping by hand |
| C. Godot CurveTexture | no (baked lookup) | yes | yes | rejected: loses the analytic evaluation |

With A, the key image is written by whatever sets the material today (the lab scripts already
hold the ten `Vector4`s; they build an `ImageTexture` from `FORMAT_RGBAF` data instead of
calling `set_shader_parameter` with an array). One helper, about 10 lines, in
`tools/poe_lib/poe_curve_keys.gd`. `PLOOKUP` graphs take four curve ports.

---

## 2. How the function body gets in

`_get_global_code(mode)` returns only includes:

```
#ifndef POE_PARTICLES        // particles mode only
#define POE_PARTICLES
#endif
#include "res://tools/poe_lib/poe_nodes.gdshaderinc"
#include "res://tools/poe_lib/graphs/<batch>.gdshaderinc"
```

- Two nodes including the same file is safe twice over: the preprocessor skips a path it has
  already included (PP:735-743) and the files carry `#ifndef` guards as well.
- `poe_nodes.gdshaderinc` declares `time_override` and `synced_seed` itself, so stills can
  still freeze time on a VisualShader material with `set_shader_parameter`.
- The includes land after the parameter uniforms and before any GlobalExpression node
  (VS:2934-2938). Nothing in the graph files refers to material uniforms, so order is fine.
- `_get_code` writes, for a graph with an inout slot and a curve:
  ```
  albedo_out = albedo_in;
  vec4 k0[10]; for (int i = 0; i < 10; i++) k0[i] = texelFetch(<curve sampler>, ivec2(i, 0), 0);
  poeg_mask_fresnelstatic(albedo_out, <world_pos>, <world_normal>, <camera_pos>, k0, <literal or wire>);
  ```
- Known Godot limit that stays: one sampler hint set per function. Two instances of one graph
  node wired to textures with different filter/repeat settings fail to compile. The required
  hints from `@texture` go into the port name tooltip and node description.

---

## 3. Stages -> tabs

A node is offered in a tab by `_is_available(mode, type)` from the graph's `@stage` list:

| PoE stages | Mode / tab |
|---|---|
| VertexInit, Animation, LocalTransform*, WorldTransform*, VertexOutput | spatial / Vertex |
| PixelInit, UVSetup*, Texturing*, PreLighting* | spatial / Fragment |
| empty stage list | spatial / Vertex and Fragment |
| Lighting*, LightingEnd, CustomLighting, PostLighting, FogStage_Calc, PixelOutput* | spatial / Fragment, description says "runs before Godot lighting; exact only on unshaded materials". 46 graphs. Godot has no hook after lighting, so there is nothing better to map to |
| ParticlesEmitInit, ParticlesEmit, ParticlesEmitCalc | particles / Start (Custom) |
| ParticlesLifetime*, ParticlesUpdateInit, ParticlesUpdate, ParticlesPhysic*, ParticlesIntegrate*, ParticlesPostIntegrate, ParticlesCollision | particles / Process (Custom) |

A graph listing stages from both spatial families is offered in both tabs. That matches how
the labs already use them (for example `basiccolour` is VertexInit + Texturing_Init and is
called in `fragment()`, with the vertex colour arriving as a varying).

What cannot be one node:

- A single function cannot straddle two Godot functions. Where a graph writes slots in both
  families (vertex + pixel, or emit + update), it must be ported as two functions with the
  same `@graph` and a stage subset each: `poeg_<name>_vs` / `_ps`, or `poeg_<name>_emit` /
  `_update`. In the particle batches this is 13 of 168 graphs (list in 5.5). For the material
  batches the generator reports any function whose written slots belong to both families
  instead of generating a node for it; the count is known after the first generator run.
- Stage order. PoE sorts a material's graph pieces by stage; a VisualShader runs them in wire
  order, and nothing native checks it. The stage list goes at the front of each node's
  description so the author can see it. No lint is planned.
- One call per graph. A multi-stage PoE graph has its stage pieces interleaved with other
  graphs' pieces; a single function runs them back to back. This is already how registry v1
  works for the text materials and is not changed here.

---

## 4. `@header` overrides

Blend mode, depth draw, cull, unshaded, alpha test and the particle flags are VisualShader's
own mode and flag settings, written into `render_mode` by the engine (VS:2550-2590). Nothing
to generate. The node description lists the graph's `@header` lines so the author sets them
once on the shader. PoE's `IsBlendMode*` compile switches have no equivalent: a graph that
branches on them takes the blend mode as an `int{...}` dropdown param.

---

## 5. Particle graphs

### 5.1 Shape of the mapping

PoE runs one compute pass per particle per frame: engine graph `update_base` reads the
particle into `ParticlesUpdate::*` slots, artist graphs edit the slots, `spawn` applies the
`Spawn*` slots on the spawn frame, `integrate` moves the particle, and the result is written
back. Godot runs `start()` on spawn and `process()` every frame.

- Port agents keep doing exactly what they do for material graphs: one pure function per
  graph, slots as parameters. They never touch `TRANSFORM`, `CUSTOM` or `USERDATA`.
- Emission count, timing and lifetime are Godot's own (GPUParticles3D amount, lifetime,
  explosiveness, `RESTART`). PoE's emission-mode engine graphs (`lifetime_pps`, `emit_once`,
  ...) are not ported.
- Storage is owned by three hand-written nodes in `tools/poe_lib/vs_nodes/_state/` (ports of
  PoE's `update_base`, `spawn` and `integrate` engine graphs, not invented behaviour):
  - **PoE Spawn Write** (Start (Custom)): takes the `Spawn*` slots, writes the particle state.
  - **PoE State Read** (Process (Custom)): outputs every stored slot in PoE units and frame.
  - **PoE State Write** (Process (Custom)): takes the slots back, integrates (semi-implicit
    Euler, `nodes/gpuparticles.ffx` ~7422), advances the phase, writes the state.
  Each exposes a `transform` output that is wired to the Output node's Transform port; that
  is what makes it reachable (VS:1968). Everything else (`VELOCITY`, `COLOR`, `CUSTOM`,
  `USERDATA1-6`, `ACTIVE`) is assigned inside the node's code, because VisualShader has no
  USERDATA ports.
- The shader uses `disable_velocity` and `disable_force` (native flags), as the labs do, so
  motion is the ported integration only.
- Units and frame: state is stored in Godot metres, +Y up. The state nodes convert with
  `poe_g2p` / `poe_p2g` at the boundary, so wires between PoE nodes are PoE cm, -Z up.

### 5.2 State layout (fixed, v1)

Visible to the draw material:

| Godot | Holds |
|---|---|
| `TRANSFORM` origin | Position |
| `TRANSFORM` basis | Rotation x Scale x UniformScale, columns = PoE +X, PoE -Z, PoE +Y in Godot axes (the labs' existing contract). A hidden or dead particle has a zero basis |
| `COLOR` | Color |
| `CUSTOM` (= `INSTANCE_CUSTOM`) | x ParticleSeed, y ParticlePhase, z CustomData, w EmitterPhase |

`CUSTOM.y` as phase is also what Godot's own process material does
(`scene/resources/particle_process_material.cpp`:934). x and y match the registry engine
table. The labs' older order (roll, phase, seed, group position) is not changed; it only
applies to their hand-written process shaders.

Process-only:

| Godot | Holds |
|---|---|
| `VELOCITY` | Velocity (dynamic) |
| `USERDATA1` | ParticleDuration, ParticlePhaseIndex, flag bits (CustomFlag0-3, IsRespawned, BoneEmitter, MeshEmitter, IsCulled; packed with `uintBitsToFloat`), Size |
| `USERDATA2` | Rotation quaternion |
| `USERDATA3` | Scale xyz, UniformScale |
| `USERDATA4` | AngularVelocity xyz, InverseMass |
| `USERDATA5` | KinematicVelocity xyz, BoneFrac |
| `USERDATA6` | AlongDirection xyz, BoneIndex |

No room in v1 (used by 4 graphs or fewer each): KinematicAngularVelocity, InverseTensor,
EmitterUVs, BoxSize, ParticleUpdateSpeed, Connection, VertexGroupID. Graphs using them still
port as functions; the value just does not persist between frames until a layout v2 is asked
for.

### 5.3 REGISTRY.md extension: particle slot table (for the particle port agents)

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

### 5.4 What cannot map (port agents: mark `@status unverified-partial`, keep the function compiling, take the missing value as an `in` param)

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

### 5.5 Graphs to port as `_emit` + `_update` pairs

`liquid_drip`, `liquid_splash`, `conditions/condition_collision`, `conditions/elapsedfromcondition`,
`groups/syncedspawn`, `physics/spawnwithnocollision`, `lightning_balllightning/custom_3dlight_lifetime`,
`lightning_balllightning/custom_release`, `sandgolemancer/custom_vortexforce`, and legacy
`ashes`, `blooddrop`, `sparks`, `waterdrop`. Of the other 155: 59 are emit only, 51 update
only, 45 are draw-material graphs.

---

## 6. Menu

- Class: `Poeg<CamelName>` (`class_name` must be unique; function names already are).
- `_get_name()`: the function name without `poeg_` (must be an ASCII identifier, ED:1598).
- `_get_category()`: `PoE/<graph folder under metadata/effects/graphs>`, for example
  `PoE/general/particlerandomseed`; graphs outside that root use their own path. The editor
  shows it under `Addons/` (ED:1647-1668) with nested folders (ED:2346).
- `_get_description()`: stages, `@graph` path, `@status`, `@header` lines, required texture
  hints, and each param's PoE label.
- The shared base class returns false from `_is_available`, so it never appears itself.

---

## 7. Generator

- `tools/poe_lib/gen_visual_nodes.py` (plain Python, no Godot needed; run with `python -I`).
- Input: `tools/poe_lib/poe_graphs.gdshaderinc` and `tools/poe_lib/graphs/*.gdshaderinc`.
  For each `// @graph` block it reads the tags and the function signature that follows.
- Validation, per graph, with a report line on failure and no node written:
  1. signature parameter names, order, types and `in/out/inout` equal the tags in order;
  2. every type is in the type table; every `@stage` is a known stage;
  3. written slots do not span two Godot functions (section 3);
  4. no duplicate function or class name;
  5. `curve` and `sampler2D` params are `in`.
- Output: `tools/poe_lib/vs_nodes/<batch>/<name>.gd`, each about 10 lines:
  `@tool`, `class_name`, `extends PoeGraphNode`, and one `const SPEC := {...}` dictionary
  (function, include path, category, description, stages, ports, dropdowns).
- One hand-written base, `tools/poe_lib/vs_nodes/poe_graph_node.gd` (`PoeGraphNode extends
  VisualShaderNodeCustom`), implements every virtual from `SPEC`. Its `_init()` also seeds the
  port defaults so graphs built from script behave like ones built in the editor.
- Rerun after each batch lands: idempotent, rewrites only changed files, deletes scripts whose
  graph is gone, prints counts (generated / skipped with reason / partial status). The editor
  picks new classes up on its next filesystem scan.
- Compile check: `shader_check.gd` gets a second mode that, for every generated node, builds a
  one-node VisualShader (all ports left at default, dummy texture parameters on sampler
  ports) and reports compile errors. This also covers Godot rules the header check cannot see.

Risk to measure in step 2, not assumed: 555 global classes, all loaded and instantiated on
each menu rebuild (ED:2113-2145). If the Add Node popup becomes slow, the only fallback that
keeps the menu is fewer classes, which would need the user's say.

---

## 8. Proof step

Material: `tools/holy_lab/sorcerer_beam/shaders/impact_glow.gdshader` (four graphs:
`basiccolour`, `luminancealpha`, `col_rgb_mult`, `perparticle_alphamulti`, from batches
texturing_01, 03, 05; no curves). Then `main_beam.gdshader` (11 graphs, 6 curves, one vertex
graph) to prove curves and the vertex tab.

Everything in `tools/poe_lib/vs_proof/`:

1. `ref_impact_glow.gdshader`: the lab shader with its graph include switched from the lab
   staging file to the canonical batch files. Needed because the lab file and the canonical
   files define the same function names and cannot both be included. This is the "text
   version" of the comparison.
2. `build_impact_glow.gd`: builds the VisualShader from script (add nodes, connect, set render
   modes) and saves `impact_glow.tres`, so no editor session is needed. The lab's vertex glue
   (`SB_BEGIN` / `SB_END`, varyings) is reused unchanged: a native GlobalExpression node
   includes the glue file, a native Expression node in the Vertex tab runs the two macros, and
   an Expression node in the Fragment tab exposes `v_vc` and `v_cus` on ports. Every `@param`
   is wired to a Parameter node with the lab's uniform name, so both versions compute from
   uniforms. If an Expression node refuses the macros, the fallback is one hand-written glue
   node in the proof folder.
3. `vs_proof.gd`: one scene, two SubViewports of the same size, same camera, same MultiMesh
   quad set (fixed instance colours and custom data, so no particle simulation is involved),
   material A = text, material B = VisualShader, same parameters, `time_override` fixed.
   Reads both images back, prints max absolute difference and count of differing pixels,
   saves `a.png`, `b.png`, `diff.png` and the VisualShader's generated `code` as text. Passes
   on max difference 0.
4. The user runs it with the patched editor build (not headless), for example
   `godot.windows.editor.x86_64.console.exe --path <project> --position 1960,40 --resolution 640x360 --script res://tools/poe_lib/vs_proof/vs_proof.gd`.
5. One thing only the user can confirm: open `impact_glow.tres` in the editor and see the
   nodes, their ports and the `Addons/PoE/...` menu entries.

If the difference is not 0, the saved generated code is diffed by eye against the text shader;
the expected culprits are a literal versus a uniform, or statement order.

---

## 9. What else maps natively, and what does not

Maps with nothing to build:

| PoE | Godot |
|---|---|
| `.mat` parameter overrides | ShaderMaterial parameters on native Parameter nodes |
| per-object overrides (Dynamic*, Epk*) | the Parameter node's "instance" qualifier, or a material parameter set by script |
| header overrides (blend, depth, cull, lighting off) | VisualShader modes and flags |
| vertex -> pixel scratch slots | native varyings |
| pixel scratch slots | wires |
| shader groups Material / ParticlesRender vs ParticlesUpdate / ParticlesPhysics | a spatial VisualShader (draw material) and a particles VisualShader (process material) on the same GPUParticles3D |
| emission count, rate, lifetime, local/world space | GPUParticles3D properties |
| depth and screen textures | Texture2DParameter source setting |
| edit an include, dependents recompile | native include tracking |
| trails / ribbons | GPUParticles3D trails where the PoE effect is a simple trail; PoE chain graphs (`chaintotrail`) stay unmapped |

Does not map (beyond 5.4): stages after lighting, stage-order checking, `IsBlendMode*`
compile switches, per-node-instance uniforms (hence the curve question), node id hash (a
port value set by hand), a material as an ordered list with enable toggles (a VisualShader is
a wire graph; reordering means rewiring).

---

## Steps and effort

Agent working time; Godot runs are the user's and are listed separately.

| # | Step | Output | Effort |
|---|---|---|---|
| 1 | Add the particle tables of 5.3-5.5 and the split rule of section 3 to `REGISTRY.md` / `PORT_BRIEF.md`; unblock the 9 particle batches | docs | 0.5 h |
| 2 | `PoeGraphNode` base class + generator + validation, run on the batches already landed | `vs_nodes/`, report | 4-5 h |
| 3 | Compile-check mode in `shader_check.gd`; user runs it once; fix what it finds | clean report | 1-2 h + 1 user run |
| 4 | Proof on `impact_glow` (section 8) | diff 0 | 2-3 h + 1 user run + 1 editor look |
| 5 | Curve transport (after the user picks) + proof on `main_beam` | diff 0 | 2-3 h + 1 user run |
| 6 | Particle state nodes (Spawn Write, State Read, State Write) ported from `update_base`, `spawn`, `integrate`; `poe_particles.gdshaderinc` | 3 nodes | 6-8 h |
| 7 | Particle proof: one lab emitter (suggest the beam's simplest spark emitter) rebuilt as a particles VisualShader, stills compared against the lab's hand-written process shader | stills | 3-4 h + user runs. Not pixel-identical by construction (different spawn timing); judged by eye |
| 8 | Rerun generator + compile check after each remaining batch | nodes for all 555 | 10 min per batch |

Steps 2-5 do not depend on the particle batches. Step 6 can start once two or three particle
batches have landed, so the state nodes are checked against real ported functions.

---

## Decisions (12-17, user: "Use godot native options first")

- Curves: CurveTexture (1.3).
- Particle spawn timing: Godot owns it (5.1). PoE emission clock ported per effect only if one
  visibly needs it.

## Open questions for the user (answered above)

1. **Curves.** Recommended: key texture (1.3 A), exact evaluation, each curve a named
   texture parameter. Alternative: a fixed pool of 16 shared array uniforms picked by
   dropdown. A Godot CurveTexture would be the most native but is a baked lookup, so it is
   left out unless wanted.
2. **Particle emission.** This plan lets Godot own spawn timing and lifetime and ports only
   what PoE graphs do to a particle. The labs' process shaders instead reproduce PoE's own
   emission clock. Keeping PoE's clock would mean running everything in the Process tab and
   porting the emission-mode engine graphs too (about one more day). The port agents' work is
   the same either way except for the 13 split graphs.
