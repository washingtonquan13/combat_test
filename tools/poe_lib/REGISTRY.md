# PoE graph registry header (spec v1)

Every `poeg_*` function in `poe_graphs.gdshaderinc` carries a structured comment block
directly above it. The material generator and the Inspector's "Add graph" picker read
these blocks; nothing else describes a graph. The .gdshaderinc text stays the single source
of truth: the generator never reads PoE files.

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
| `@stage` | 1+ | space-separated PoE stages | Stages the graph has nodes in. The generator sorts a material's entries by their earliest stage, then by list order. |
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
| `curve` | `k0;k1;...` each key `x,y,in,out` | `uniform vec4 name[10]` (PCURVE layout) |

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

## Generator rules that follow from Godot

- **One sampler hint set per function.** Godot refuses one function called with textures of
  different filter/repeat/hint. When a material holds two entries of the same graph whose
  `@texture` hints differ, the generator emits a renamed copy of the function per hint set.
- **No overloading, no parameter named like a global uniform.** Uniforms are generated as
  `<entry_id>_<param>`, so they never equal a parameter name.
- **Macro calls stay on one line** (Godot's preprocessor fails on multi-line macro
  arguments).
- **dFdx/dFdy** only inside `#ifndef POE_PARTICLES`.

## Lab graph files

`lab_graphs/*.gdshaderinc` are the four labs' first conversions. Some fold custom parameters
to the lab's values, so they carry no registry headers. They retire as each lab moves onto
the canonical functions here.
