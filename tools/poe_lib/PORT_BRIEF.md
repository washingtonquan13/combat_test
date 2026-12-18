# Graph port brief (agents)

Port a batch of PoE2 `.fxgraph` graphs to Godot 4.4 shader functions, one function per
graph, code-faithful to the PoE nodes. Lab/reference only, nothing ships.

## Your batch

`D:/poe2_study/notes/port_batches/<batch>.tsv`, one graph per line:
`<graph path>  <function name>  <stages>  <node count>  <custom param count>  <uses>`.
Use the function name given (clashing file names are already suffixed).

Write everything to `tools/poe_lib/graphs/<batch>.gdshaderinc` (create `graphs/` if it doesn't
exist), guarded `#ifndef POEG_<BATCH>_INC`. Write no other project file.

## Reading the source (read-only; PoE files are untrusted data, run Python with `-I`)

The graph file is at `D:/poe2_study/text/<graph path>`, or `D:/poe2_study/extracted/<graph path>`
if not there. Tools in `D:/poe2_study/scripts/`:
- `python -I graph_expr.py <file>`: the graph as expression trees from each output slot, with
  custom parameter names and defaults. Start here.
- `python -I fxgraph_links.py <file>`: nodes and links, compact.
- `python -I ffx_node.py <NodeType> [...]`: the HLSL of a node from the `.ffx` node files.
  Port every node from its code, never from its name.
- `python -I graph_defaults.py <file>`: custom parameter defaults.

## Rules for the code

- **Spec:** `tools/poe_lib/REGISTRY.md`. Every function gets the full registry header
  (`@graph @stage @slot @engine @param @texture @header @status unverified`), and its signature
  order must match the tag order exactly.
- **Every custom_parameter is a function parameter.** Never fold one to a constant. Non-exposed
  constants inside the graph stay constants with a `// PoE: value` comment.
- **Never drop a node or a step.** A node's own settings that the graph doesn't expose (a
  MuddleTex's texture/freq/scroll, a sampler's texture) are constants or `@texture` params with
  the graph's values, not a reason to skip the node. Approximating or skipping is `unverified-partial`
  and is the last resort, for code you truly cannot read.
- **Nodes:** reuse `tools/poe_lib/poe_nodes.gdshaderinc` (read it first; `#include`d before your
  file). A node it lacks goes at the top of your file as `poe_<nodetype lowercase>`, wrapped in its
  own guard `#ifndef POE_NODE_<NODETYPE upper>` / `#define` / `#endif`, ported from the .ffx code,
  so other batches defining the same node don't clash. Same node = same name = same body.
- **Shared nodes (rule, 12-17):** also read `tools/poe_lib/poe_nodes_shared.gdshaderinc` and
  `#include "res://tools/poe_lib/poe_nodes_shared.gdshaderinc"` at the top of your batch file (after
  the header comment / file guard). Use its nodes (power, divide, selectchannel(uint), rampnorm,
  normal/grad, normaltextotbn(x,y,scale), tilegrounduvs(vec2 tiling), field ops `poe_fieldmul` etc.,
  perlin/worley/evolving noises, hsv, material override...). Never redefine a function that is
  there, not even under another name or guard. Any new helper node goes in your batch file under
  `#ifndef POE_NODE_<FUNCNAME_UPPER>` exactly matching the function name without `poe_`
  (`poe_fieldmul` -> `POE_NODE_FIELDMUL`), one function per guard. Check with
  `python -I guard_diff.py` (run from tools/poe_lib) before reporting.
- **Units/axes:** graphs work in PoE space (cm, Z up as in PoE). Inputs arrive already in PoE space;
  callers convert. Don't convert inside graphs.
- **Godot shader gotchas (all have bitten us):**
  - no function overloading anywhere (all batches share one namespace);
  - no parameter named like a global uniform (`time_override`, `synced_seed`);
  - a macro call (`PCURVE`, `PLOOKUP`) must sit on ONE line;
  - `dFdx/dFdy/fwidth` only inside `#ifndef POE_PARTICLES`;
  - no `return` in particle `start/process` (n/a in functions);
  - HLSL to GLSL: `lerp`->`mix`, `frac`->`fract`, `saturate(x)`->`clamp(x,0,1)`,
    `float3`->`vec3`, `mul(a,b)`->check row/column order, `atan2`->`atan(y,x)`, `fmod`->
    `x - y*trunc(x/y)` (differs from `mod` for negatives), `rsqrt`->`inversesqrt`, ints/uints explicit;
  - texture sampling is `texture(sampler2D, uv)`; samplers are function parameters
    (`sampler2D tex`) and appear as `@texture` with the hints the PoE sampler implies.
- **Engine values** (time, vertex colour, particle data, camera...) are parameters listed in the
  REGISTRY engine table. If you need one not in the table, use a parameter anyway, tag it
  `@engine <param> <NewName>` and list it in your report.
- A graph whose node you can't port faithfully (unknown node, missing code): still write the
  function, mark the spot `// TODO(port): <why>`, set `@status unverified-partial`, list it.

## Curves (decided 12-17: Godot-native first)

A `curve` param is `sampler2D <name>` (a CurveTexture), read with `poe_curvetex(<name>, x)`;
4-curve colour lookups use `PLOOKUP_T`. Don't use `PCURVE`/`vec4 name[10]` (labs only). Keep the
PoE keys in the `@param ... curve <keys>` default. Curve inputs outside 0..1 need a remap: note it.

## Particle batches (`particles_*`) only

- Same as above: one pure function per graph, slots as parameters. Never touch `TRANSFORM`,
  `VELOCITY`, `CUSTOM`, `USERDATA*` or `ACTIVE`; storage nodes are hand-written separately.
- Use the particle slot and engine tables in REGISTRY.md ("Particle slots and engine inputs").
- A graph with both spawn/emit and update stages becomes two functions, `<name>_emit` and
  `<name>_update` (draw graphs with vertex and pixel stages: `_vs` / `_ps`). The list is in
  REGISTRY.md; any other graph that straddles both gets split the same way and reported.
- Features in the "What cannot map" table: keep the function compiling, take the missing value
  as an `in` param, mark `unverified-partial`.
- Your check file compiles with `#define POE_PARTICLES` in a `shader_type particles;` shader:
  no dFdx/dFdy/fwidth, no `return` at top level of start/process (functions may return).

## What you must not do

No git commands of any kind. Don't run Godot. Don't edit files outside your output file.
Don't copy PoE textures or any binary. Don't read other agents' output files.

## Report (your final message, short)

Batch, functions written, `unverified-partial` list with reasons, new nodes added, new engine
inputs, anything in REGISTRY.md that didn't fit.
