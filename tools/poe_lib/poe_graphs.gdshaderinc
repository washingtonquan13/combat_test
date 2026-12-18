// PoE2 general graphs (.fxgraph), one Godot function per graph.
// Lab/reference only: technique study of the PoE2 material model; nothing here ships.
//
// Convention (mirrors PoE's stacking model, see D:/poe2_study/notes/shader_library.md 1.2):
// - Function name: poeg_<graph file name, lowercase>, e.g. general/alphaoperations/alphafade_bias.fxgraph
//   -> poeg_alphafade_bias. A legacy/ or variant path that collides gets a suffix (_legacy).
// - The pipeline slots the graph reads and writes (UV, AlbedoColor, EmissiveColor, WorldPos,
//   VertexPosition, PixelTmpN, ...) are inout parameters, first, named after the slot in snake case:
//   uv, albedo (vec4, alpha in .a), emissive, world_pos, vtx_pos, vtx_color, pixel_tmp5 ...
// - Then engine inputs the graph reads (time, vertex colour, particle lifetime, camera, ...).
// - Then the graph's custom_parameters, named as in the .fxgraph (snake case), in file order.
// - The comment above each function names the .fxgraph path and its stage(s).
// - A material is then a list of poeg_* calls in stage order, the .mat graphinstances order
//   within a stage.
// Requires poe_nodes.gdshaderinc first.
//
// Status: canonical home, filled by the full graph port (every custom parameter exposed,
// nothing hardcoded). The four labs currently use per-lab graph files in lab_graphs/, which
// fold some custom parameters to the lab's values; 44 graph names appear in more than one of
// them with different signatures. Labs move onto the canonical versions here graph by graph,
// each move render-checked against the lab baseline.

#ifndef POE_GRAPHS_INC
#define POE_GRAPHS_INC

#endif
