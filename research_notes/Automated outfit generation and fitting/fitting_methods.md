# Automatic fitting of generated garment meshes onto a fixed rigged humanoid body

Scope note: about 18 search/fetch calls. Primary sources were fetched for Huang et al. 2025 (project page and GitHub README), Bolt (NVIDIA 2025, full arXiv HTML) and LUIVITON (TOG 2026, full arXiv HTML). Vendor tools (Reallusion, Epic, Marvelous Designer, Daz, Roblox) are covered from their docs and forums via search snippets. Some well-known algorithmic facts below are not cited because I did not fetch a source for them in this pass. Those are under **Inferences** and marked "[unsourced]".

---

## 1. Geometric methods: which keep detail and which crumple at 5-10 cm corrections?

### Takeaway
Pure projection methods (shrinkwrap, nearest-surface SDF push) are cheap and scriptable. They keep detail only when the correction is small, and every commercial tool pairs them with a smoothing pass that brings back crumpling or clipping trade-offs. The tools that hold up at large mismatches have something more: an intermediate proxy or cage (Roblox inner/outer cages, Epic RBF resizing, SMPL proxy in LUIVITON), or an optimisation with a non-intersection barrier and a shape-preservation term (Huang et al. 2025, MIT code).

### Cited Findings
**Commercial and DCC tools**
- Character Creator's Conform Clothing panel exposes **Iteration, Subdivision Level and Margin** parameters. Reallusion's manual says auto-conforming "can cause undesirable results" for some clothes and hair and provides an Enable Conforming toggle to switch it off. — [Reallusion CC4 manual: Conforming Clothes](https://manual.reallusion.com/Character-Creator-4/Content/ENU/4.0/08_Cloth/Conforming_Clothing.htm); [Disabling Cloth Conforming](https://manual.reallusion.com/Character-Creator-4/Content/ENU/4.0/08_Cloth/Disabling_Cloth_Conforming_Feature.htm)
- Epic's Chaos Outfit Asset (UE 5.6+, MetaHuman parametric bodies) was "created with resizing capabilities in mind". The API exposes `DefaultNumRBFInterpolationPoints`, "the default number of RBF interpolation points used for RBF resizing", so Epic's garment resizing is RBF-based. — [UE ChaosOutfitAssetEngine API](https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/ChaosOutfitAssetEngine); [Getting started with parametric clothing](https://dev.epicgames.com/documentation/unreal-engine/getting-started-with-parametric-clothing)
- In UE 5.6, resizable clothing does not support custom skinning, Control Rig or RBAN on the clothing. Forum users report that a resized outfit exported via a Wardrobe Item loses its Chaos Cloth simulation. — [Getting started with parametric clothing](https://dev.epicgames.com/documentation/unreal-engine/getting-started-with-parametric-clothing); [UE forum: resizing Outfit Asset while preserving sim](https://forums.unrealengine.com/t/intended-workflow-for-resizing-a-chaos-outfit-asset-while-preserving-cloth-simulation/2762838)
- Roblox layered clothing is a **cage deformer**:
  - Garment geometry between the inner and outer cage is deformed. Geometry outside the outer cage is treated as rigid.
  - Geometry inside the inner cage "will introduce visual artifacts" when layered.
  - Identical inner and outer cages mean "no volume", so the garment does not deform.
  - Too large a gap to the outer cage "can cause severe deformation issues when combined with other layered assets".
  - Cages missing a head or limbs fail.
  - Work must start from Roblox's template cages, which carry fixed UVs; the UVs act as the correspondence.
  — [Roblox caging best practices](https://create.roblox.com/docs/art/accessories/caging-best-practices); [Roblox devforum: identical cages = no volume](https://devforum.roblox.com/t/layered-clothing-will-not-deform-to-character-unless-outer-cage-is-edited/2884884); [Roblox patent US11615601B2](https://patents.google.com/patent/US11615601)
- Daz Transfer Utility, per community reports (not official docs):
  - The projection template mainly carries bones and weight maps. The odd shapes come from the Mesh Smoothing modifier applied during fit.
  - Users fix poke-through by raising smoothing iterations.
  - The smoothing modifier's collision cannot take multiple targets.
  - Transfers should be done in T-pose.
  — [Daz forum: Transfer Utility problems](https://www.daz3d.com/forums/discussion/comment/6360731); [Daz forum: autofit projection](https://www.daz3d.com/forums/discussion/comment/3227471/)

**Blender ecosystem**
- RLX Auto Fit offers a "classic" Shrinkwrap mode and an "improved" Surface Deform + Adaptive Shrinkwrap mode, with Corrective Smooth iterations to "improve the final shape after fitting". — [RLX Auto Fit (Second Life Marketplace)](https://marketplace.secondlife.com/p/RLX-Auto-Fit-Beta-v160-Auto-Fit-Mesh-Clothing-Blender-3619-LTS-425-LTS-and-now-432-for-Blender-3D/26384823)
- ClipFix docs warn that modifiers which reshape the garment after the fix (Subdivision, Solidify growing inward, Displace, Shrinkwrap, Corrective Smooth) can bring clipping back. Order matters: fix last, or re-check after smoothing. — [ClipFix docs](https://superhivemarket.com/products/clipfix/docs)
- cvELD Shell Fit resolves body-cloth intersection by moving either the body or the cloth, in Shell/Solid/Auto modes. It bakes the result to a shape key or mesh and needs Blender 4.5+. — [cvELD Shell Fit](https://superhivemarket.com/products/cveld-shellfit); [80.lv article](https://80.lv/articles/fix-body-clothing-clipping-in-blender-with-this-tool/)
- Diffeomorphic (Daz importer) notes:
  - Shrinkwrap "has some problems with accuracy but may be good enough in many cases".
  - Shrinkwrap should run after the Armature modifier so it accounts for pose.
  - A user's issue proposes BVHTree `ray_cast()` and `overlap()` for automatic clipping fixes, with a sample script. That is a direct template for a headless Blender penetration checker.
  — [Diffeomorphic wiki: Add Shrinkwrap](https://bitbucket.org/Diffeomorphic/import_daz/wiki/Setup/Visibility/Add%20Shrinkwrap); [Diffeomorphic issue #309](https://bitbucket.org/Diffeomorphic/import_daz/issues/309/you-can-use-bvh-trees-and-ray_cast-and)
- The V-Sekai project (open-source Godot VR) recorded a design decision to use the Blender Shrinkwrap modifier to fit clothing. — [V-Sekai decision 2024-07-12](https://v-sekai.github.io/manuals/decisions/20240712-use-shrinkwrap-blender-modiifer-to-fit.html)

**Research: optimisation-based geometric fitting**
- **Intersection-Free Garment Retargeting** (Huang, Araújo, Kunz, Zorin, Panozzo, Zordan; NYU + Roblox; SIGGRAPH 2025):
  - Training-free optimisation on the garment mesh. Inputs are two triangle meshes plus skeletons; no surface correspondence is needed.
  - Step 1, initialise: shrink the target avatar onto its own skeleton and map that skeleton to the source, so "every limb" starts inside the right sleeve.
  - Step 2, inflate: an augmented-Lagrangian term grows the avatar back to its true shape while the garment deforms around it without intersecting.
  - Step 3, fit: convert the avatar to an SDF and pull the garment onto it.
  - Four terms run throughout: an **IPC barrier** (every primitive pair stays at positive distance), a local-shape preservation term, a bone-relative position term, and a **boundary-curve term** that keeps curvature and torsion of hems and cuffs (the anti-crumple term for openings).
  - It claims to avoid avatar-garment, garment-garment and self intersections, so it supports multi-layer retargeting.
  — [Project page](https://huangzizhou.github.io/research/cloth.html); [Paper PDF](https://cims.nyu.edu/gcl/papers/2025-Garment.pdf)
- Huang et al. code: [github.com/Huangzizhou/cloth-fit](https://github.com/Huangzizhou/cloth-fit)
  - MIT licence; modified PolyFEM with PolySolve (garment branch); C++/CMake.
  - Inputs: triangle-only OBJ. Source and target skeletons must have identical connectivity and joint order. Poses should match. Skinning weights are optional; without them vertices go to the nearest bone.
  - `barrier_stiffness` must be tuned per mesh scale: if the logged min distance is about 1/100 of `dhat`, raise it.
  - Examples include `Goblin_Jacket` and `Trex_Jacket`, so it targets stylised, non-human-proportion bodies.
  — [cloth-fit README](https://github.com/Huangzizhou/cloth-fit)
- LUIVITON (TOG 2026) reports that IFGR works when poses match but "converges to an intermediate inflated avatar when the pose gap is large". Match the garment's source pose to the target's A/T pose before running it. — [LUIVITON arXiv 2509.05030](https://arxiv.org/html/2509.05030)
- **Bolt** (NVIDIA, 2025) transfers garment vertices with a displacement field extrapolated from source body to target body. It solves a viscous, weakly compressible flow on a sparse grid around the body, not RBF. Boundary conditions are weak penalties at quadrature points on the body, and outer iterations repeat until the mismatch is small. It **requires per-vertex correspondence between source and target body** (same topology). A final Laplacian smoothing pass cleans interior pattern vertices. — [Bolt arXiv 2504.17614](https://arxiv.org/html/2504.17614)

### Inferences
- [unsourced, standard technique knowledge] RBF warping uses body-surface landmarks, from source body to target body, to drive garment vertices. It is smooth and keeps detail because the field is low-frequency. But nothing in it prevents penetration, and it undershoots or overshoots between sparse samples, so a projection or penetration pass is still needed afterwards. That matches Epic exposing a point count.
- [unsourced] Shrinkwrap and closest-point projection crumple at large corrections. Many garment vertices collapse to the same body region (concavities: armpit, crotch, between fingers). Folds flatten into a "painted-on" layer. Over 5-10 cm, neighbouring vertices project to very different surface points, causing folding and triangle inversion. Corrective Smooth or Laplacian smoothing hides the creases but pulls vertices back inside the body, which explains the ClipFix and Daz warnings above.
- [unsourced] Pushing out only the penetrating vertices along the SDF gradient, by distance plus margin, then running a few Laplacian or ARAP-regularised iterations is much safer than shrinkwrapping the whole garment. It changes only what is wrong.
- [unsourced] ARAP and biharmonic deformation, with constraints only on penetrating or landmark vertices, keep local detail far better than Laplacian smoothing at 5-10 cm. libigl (`igl.arap`, `igl.harmonic`, Python bindings) is the usual scriptable implementation. I did not verify current libigl Python API names.
- For a fixed single base body, which is this project's case, the source-to-target body problem largely disappears. The real problem is the generated garment against one body. That makes the useful methods projection/push-out with a regulariser, the Huang IFGR optimisation (if the garment was generated around a different body shape or pose), or simulation draping. RBF-between-bodies methods (Epic, CC Conform, Bolt transfer) only matter if the generator's implied mannequin differs from the base body and you have that mannequin as a mesh.
- A practical cage approach is Roblox-style: author once an inner cage (the body offset by about 0 to 3 mm) and an outer cage per layer slot, then bind the garment to the cage with Surface Deform or mean-value coordinates. Large corrections are then made in cage space, which stays smooth. This needs a correspondence-consistent cage around the generated garment, which is the hard part for arbitrary generated meshes.

### Gaps
- No official numbers on how large a mismatch CC Conform, Epic RBF resizing, or Marvelous Auto-Fit tolerate. Vendors don't publish them.
- Huang et al. 2025 quantitative results (runtime, mismatch range) were in the PDF, which exceeded the fetch size limit. Runtime is unknown.
- Didn't find a 2023-2026 source directly comparing ARAP vs Laplacian vs shrinkwrap on garment fitting. The crumpling claims above are unsourced reasoning.
- VRoid, Ready Player Me and Wonder Studio fitting internals: no sources found this pass.

---

## 2. Physics: cloth-sim draping, layered collision, keeping armour rigid

### Takeaway
Industrial automated pipelines (NVIDIA Bolt) drape **one layer at a time**: they freeze the layers already draped and union them into the collider SDF, and they use heavy damping to escape initial interpenetration. IPC-family solvers guarantee no intersection but cost more, and they need an intersection-free start. Marvelous Designer's Auto-Fit is not confirmed scriptable. Rigid armour is not handled by any of the cloth pipelines found, so treat it separately.

### Cited Findings
- **Bolt progressive drape** ([arXiv 2504.17614](https://arxiv.org/html/2504.17614)):
  - Garments are simulated one layer at a time. Earlier layers are frozen and unioned into the collision SDF.
  - The SDF for open garment meshes uses **generalized winding numbers with a 0.25 threshold** to seal holes.
  - Parameters: collision force coefficient 2.5e6, damping 25, Coulomb friction 25, **SDF offset ε=0.2**, and **90% global velocity damping per step** "to handle initial interpenetration".
  - Average drape 4.8 s per garment (6 frames); slowest 4-layer outfit 112 s; about 6 min per character on an A40.
  - Limitations: later layers cannot affect earlier ones (a collar cannot sit over a sweater). Pinched configurations at extreme bodies rarely untangle. No robust self-collision untangling. Tangled initial states are not fixed.
  - Thin panels (pockets, reflective straps) are removed from the collision proxy "to avoid excessive collision forces".
  - Written in NVIDIA Warp.
- **GarmentCode / pygarment** simulates sewing patterns with NVIDIA Warp (a specific Warp build is required) or Qualoth in Maya, via `pattern_data_sim.py`. It works on sewing patterns, not arbitrary meshes, so it does not directly fit a generated mesh. — [GarmentCode docs](https://docsearch.algolia.com/mcp/docs/repo/maria-korosteleva/garmentcode)
- **ContourCraft** (SIGGRAPH 2024, MPI) extends the HOOD GNN simulator with an "intersection contour loss" that penalises interpenetration and resolves it quickly. It "robustly recovers from intersections introduced through missed collisions, self-penetrating bodies, or errors in manually designed multi-layer outfits". HOOD alone "is unable to model cloth-cloth interactions and self-collisions". — [arXiv 2405.09522](https://arxiv.org/html/2405.09522); [MPI project](https://is.mpg.de/ps/en/projects/learning-to-resolve-intersections-in-neural-multi-garment-simulations)
- LUIVITON uses ContourCraft as its draper because it is collision-tolerant (it accepts intersecting starts). The authors say their pipeline is "not directly compatible with intersection-free IPC solvers", which need a clean start. ContourCraft needs only mesh connectivity, not a manifold. — [LUIVITON](https://arxiv.org/html/2509.05030)
- Tooling choice: penalty/SDF cloth (Blender, Warp, Bolt, ContourCraft) can start from an intersecting state and push out. IPC barrier methods (Huang IFGR, C-IPC, ZOZO solver) cannot. IPC needs an intersection-free initial state, which is why IFGR shrinks the avatar onto its skeleton first. — [Huang project page](https://huangzizhou.github.io/research/cloth.html); [LUIVITON](https://arxiv.org/html/2509.05030)
- The ZOZO contact solver is a GPU IPC-family solver that keeps garments intersection-free. IMUdrape (2026) uses it. — [IMUdrape arXiv 2611.02393](https://arxiv.org/pdf/2611.02393)
- **Marvelous Designer:**
  - Auto-Fit only works on avatars "registered in advance" with Fitting Suit data. Staff say the garment must first be simulated once on an avatar with Fitting Suit data.
  - A Python API ships with the Linux edition (enterprise floating licence about $2,300/yr).
  - A forum user could not find a way to trigger Auto-Fit through the API, and nobody confirmed one.
  — [MD Auto Fitting docs (2025.0)](https://support.marvelousdesigner.com/hc/en-us/articles/47358335130649); [MD forum: API and auto fitting](https://support.marvelousdesigner.com/hc/ko/community/posts/48267745476761-API-and-auto-fitting); [CGChannel: MD for Linux](https://www.cgchannel.com/2025/10/marvelous-designer-is-now-available-for-linux/)
- Blender add-on DrapeFix runs a cloth drape on already-fitted outfits and keeps shape keys and weights. That points to a common Blender pattern: projection fit first, then a short cloth-sim settle. — [DrapeFix](https://superhivemarket.com/products/drapefix)
- LUIVITON failure list: hard materials like armour "are not fitted accurately", and disconnected parts like buttons and zippers drift during simulation. — [LUIVITON](https://arxiv.org/html/2509.05030)

### Inferences
- A headless Blender sequence [unsourced as a recipe, assembled from the findings above]:
  1. Rough align (bone-based or bounding).
  2. SDF push-out of penetrating vertices plus a margin.
  3. Short Blender cloth sim with the body as Collision (outer thickness about 2-5 mm), plus pinning or high stiffness.
  4. Bake to a shape key or apply.
  5. Re-run the penetration check.
  Blender cloth tolerates initial intersections poorly when penetration is deep (cloth gets stuck inside), so step 2 is needed before step 3.
- Keeping armour rigid: split the garment into connected components or material regions. For rigid pieces (plates, buckles, boots per this project's memory: "boots = stiff shell, never cloth-fit"), fit a **rigid or similarity transform per piece**, rigidly bind to the nearest bone, and move the whole piece outward until clear of the SDF plus margin. Never deform them per-vertex. Bolt's thin-panel removal and LUIVITON's button-drift failure both support handling attachments separately.
- If the next layer is a rigid shell, it should be fitted against the union SDF of body plus previous layers, the same as Bolt's freeze-and-union approach.

### Gaps
- Codim-IPC and C-IPC runtimes for single-garment quasi-static fit: not fetched. Repo status not checked this pass.
- Couldn't confirm how GarmentCode's Warp simulator handles body collision internally.
- NVIDIA PhysX/Warp cloth as standalone fit tools: not researched beyond Bolt (which is Warp-based but not released as code, as far as found).

---

## 3. Learned and research methods (draping networks, registration)

### Takeaway
Draping networks (SNUG, DrapeNet, HOOD/ContourCraft, ISP) mostly assume SMPL bodies and garments in their training distribution. On an arbitrary generated mesh they are useful only as a drape or penetration-resolve step. LUIVITON (TOG 2026) is the most general "any garment to any humanoid" pipeline but has no released code and fails on armour. For a fixed body, optimisation (IFGR) or simulation is more dependable than learned methods.

### Cited Findings
- **DrapeNet** (CVPR 2023, EPFL): one draping network for many garments, conditioned on a generative latent. It predicts a deformation field for garments as unsigned distance fields and is trained self-supervised with physics constraints (the PBNS/SNUG idea). SNUG and PBNS need a separate network per garment; DrapeNet removes that. Code: GitHub liren2515/DrapeNet. — [arXiv 2211.11277](https://arxiv.org/abs/2211.11277); [CVF paper](https://openaccess.thecvf.com/content/CVPR2023/papers/De_Luigi_DrapeNet_Garment_Generation_and_Self-Supervised_Draping_CVPR_2023_paper.pdf)
- **ISP** (multi-layer draping with implicit sewing patterns) assumes quasi-static garments and resolves collisions by deforming only the outer garment. — [arXiv 2305.14100](https://arxiv.org/pdf/2305.14100) (summary via search snippet)
- **LUIVITON** (Cao et al., TOG 2026) ([arXiv 2509.05030](https://arxiv.org/html/2509.05030)):
  - Uses SMPL as a proxy. DiffusionNet predicts garment-to-SMPL UVs. Target-body correspondence comes from multiview diffusion (SyncMVD) plus DINOv2 features, with an energy-based noise filter.
  - SMPL+D is registered with a penetration term, and the body is interpolated source to target (pose via slerp) while ContourCraft simulates.
  - Interpenetration ratio: 0.56% (tops) and 0.20% (trousers), versus DrapeNet 1.58% / 4.12% and ISP 13.02% / 22.20% (Cloth3D).
  - Body registration Chamfer: 1.19e-4, versus NICP 13.05e-4 and Diff3f 4.49e-4.
  - Runtime about 4.5 min per character on an RTX 4090; re-sizing about 15 s.
  - Failures: armour, buttons and zippers drifting, long draping garments not settling (fix: about 10 static frames), A/T-pose garments only, highly non-humanoid shapes.
  - No code link, project page only.
- **Dress-Me-Up** (arXiv Jan 2024): self-supervised garment retargeting for non-parametric garments. Coarse alignment uses Isomap-embedding garment-body correspondence; it includes a dataset of 255 real garments. — [arXiv 2401.03108](https://arxiv.org/abs/2401.03108v1)
- **Dress Anyone** (arXiv 2405.19148): differentiable-simulation refit to new bodies that also adjusts the 2D sewing pattern. Garments are designed once in one size. — [arXiv 2405.19148](https://arxiv.org/html/2405.19148v1)
- **AvatarMix** (arXiv 2606.03506) "builds on the intersection-free garment retargeting method of Huang et al.", which suggests IFGR is becoming a standard base step. — [AvatarMix](https://arxiv.org/pdf/2606.03506)
- Registration baselines: NICP is the weakest of the body-registration baselines in LUIVITON's table (Chamfer 13.05e-4). — [LUIVITON](https://arxiv.org/html/2509.05030)

### Inferences
- [unsourced] Non-rigid ICP, CPD and Embedded Deformation Graph registration are the classic tools when you have a template garment, or the base body, and want to register it to a generated scan-like mesh. For garment-onto-body fitting they mainly help produce a correspondence, such as a garment-to-body UV or bone assignment, and are not the fit itself. Deformation Graph with ARAP regularisation is the variant least likely to crumple.
- For this project (one fixed MPFB-derived base body, Meshy-generated garments on a mannequin), the useful learned piece is ContourCraft as a collision-tolerant settle. Its code status (dolorousrtur.github.io/contourcraft) was not verified, and it is trained on SMPL bodies.

### Gaps
- HOOD, SNUG and ULNeF code and licences not verified this pass. ULNeF (layered neural fields) not fetched at all.
- GarmentMeasurements: no source found.
- No 2025-2026 learned method found that handles rigid armour pieces.

---

## 4. Multi-layer nesting: ordering, minimum separation, penetration passes

### Takeaway
Every working system enforces strict inner-to-outer order. Each layer is fitted against the union of the body and all previously fitted layers, with a positive offset. Roblox does it with per-layer outer cages, Bolt with a frozen union SDF, IFGR and IPC with barriers between all layers. The known weakness is that outer layers cannot lift inner ones.

### Cited Findings
- Bolt: each layer is draped against the body plus a frozen union SDF of prior layers (winding-number sealed, threshold 0.25, ε_sdf = 0.2). Later layers cannot affect earlier ones, so a collar-over-sweater fails. — [Bolt](https://arxiv.org/html/2504.17614)
- Roblox:
  - Each garment's inner cage defines fit tightness, and its outer cage becomes the surface the next layer conforms to.
  - Garment geometry inside its own inner cage causes artifacts when layered.
  - A large garment-to-outer-cage gap causes severe deformation when stacked.
  — [Roblox caging best practices](https://create.roblox.com/docs/art/accessories/caging-best-practices)
- IFGR's IPC barrier covers avatar-garment, garment-garment and self contact, which enables multi-layer retargeting. — [Huang project page](https://huangzizhou.github.io/research/cloth.html)
- ISP resolves layer collisions by deforming only the outer garment. — [ISP arXiv](https://arxiv.org/pdf/2305.14100)
- ContourCraft recovers from intersections in "manually designed multi-layer outfits". — [ContourCraft](https://arxiv.org/html/2405.09522)

### Inferences
- [unsourced recipe] Pass sequence for each layer k:
  1. Build a collider: an SDF from the union of the body and layers 1..k-1. Use generalized winding numbers for open meshes (Bolt), or Blender BVHTree plus a ray-parity inside test.
  2. Push penetrating vertices out to SDF ≥ margin_k (for example 2-4 mm per layer for thin cloth, more for leather).
  3. Regularise with ARAP or Laplacian on the displacement field, not on positions, so detail is kept.
  4. Repeat 2-3 until no penetration (cap at about 5-10 iterations).
  5. Validate in several poses after skinning, as ClipFix does with 10 poses, because rest-pose clearance does not guarantee posed clearance.
- Skinning weights for outer layers should be transferred from the body (nearest-surface or data-transfer), never computed per layer independently. Otherwise layers diverge in pose and intersect even if separated at rest. Hiding body faces under opaque layers is the usual game-side safety net. The project memory already notes "hides mask".

### Gaps
- No published numbers on recommended inter-layer offsets for real-time games. Bolt's ε=0.2 is in unstated units; my guess is centimetres.

---

## 5. Mismatch tolerance and when to reject or regenerate

### Takeaway
No source publishes hard tolerance numbers. The documented failure modes point to rejecting on topology and placement, not just distance: a limb outside its sleeve, deep or tangled interpenetration, pose mismatch, or rigid parts. These break even the strongest methods (Bolt, IFGR, LUIVITON). Small offsets are fine for projection. Mid-range offsets need IFGR-style optimisation or sim. Structural mismatch should be regenerated.

### Cited Findings
- Bolt: "pinched configurations at extreme body shapes rarely untangle"; tangled initial states are not fixed; Class 3 obesity causes artifacts. — [Bolt](https://arxiv.org/html/2504.17614)
- IFGR inflates toward a wrong intermediate avatar when the pose gap is large. The IFGR README says poses should ideally match. — [LUIVITON](https://arxiv.org/html/2509.05030); [cloth-fit README](https://github.com/Huangzizhou/cloth-fit)
- IFGR's skeleton-shrink initialisation exists specifically so "every limb" starts inside the correct sleeve. Limb-in-wrong-hole is the failure everything else is built to avoid. — [Huang project page](https://huangzizhou.github.io/research/cloth.html)
- LUIVITON fails on armour, non-humanoid shapes, non-A/T-pose garments, and disconnected parts. — [LUIVITON](https://arxiv.org/html/2509.05030)
- Roblox rejects cages without head or limbs and is tightening Marketplace validation. — [Roblox caging best practices](https://create.roblox.com/docs/art/accessories/caging-best-practices)

### Inferences
- [unsourced] Proposed automated gates for a Blender pipeline:
  - (a) Penetration-depth histogram against the body SDF. If the 95th percentile is under about 1-2 cm, push-out plus smoothing is enough. If it is about 2-10 cm, use regularised (ARAP) push-out or a short sim, then re-check. If anything is over about 10 cm, or the penetrating area is over about 20-30%, reject.
  - (b) Sleeve and leg test: cast bone segments (upper arm, forearm, thigh) against the garment and require each to pass through the expected tube opening. If not, regenerate.
  - (c) Self-intersection count after fit, using a BVHTree overlap on the garment with itself. Any increase over the input means crumpling, so reject or reduce the step.
  - (d) Triangle quality and area-distortion check: the share of triangles whose area changed by more than 2x, or that flipped normals.
  - (e) For rigid components: if the best-fit rigid transform leaves more than about 1 cm residual penetration, reject or regenerate that piece.
- Given this project's Meshy workflow (garments generated on a mannequin that approximates the base body), most outputs should sit in the small-to-mid range. Silhouette and pose mismatches (arms fused to torso, skirt webbing between legs) belong in the reject bin, which matches the existing "sil_gate before mi3d" idea.

### Gaps
- No empirical tolerance tables found from any vendor or paper. Every threshold above is an engineering guess to be calibrated on the project's own data.
