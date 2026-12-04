# Automatic quality gates and retry loops for AI-generated garments and armour on a fixed humanoid body

Scope note: about 15 searches and fetches. Most sources are 2024-2026 arXiv papers and vendor docs. No source covers "AI-generated armour fitted to a fixed body" end to end, so much of what follows is transferred from neighbouring fields: neural garment draping, text-to-3D evaluation and agentic Blender code generation. Statements marked as inferences are my own engineering judgement and have no source.

## Pre-generation image checks (silhouette, multi-view, VLM judges, CLIP/DINO, segmentation)

### Takeaway
Two kinds of image check are well studied. One is the VLM-as-judge on a few rendered or generated views; about six RGB views is a good cost-effective default. The other is a DINO feature-consistency check across views. Both are weaker than human raters: the best measured VLM agreed with humans 66% of the time (humans with each other 79%). So a VLM gate works as a cheap filter that rejects bad images, not as a final sign-off.

### Cited Findings
- GPTEval3D (CVPR 2024) uses GPT-4V as a pairwise judge of text-to-3D outputs on user-defined criteria and reports strong alignment with human preference. The authors say CLIP-style scores measure text alignment but "may not be able to adapt to other evaluation needs." — [Wu et al., CVPR 2024](https://openaccess.thecvf.com/content/CVPR2024/papers/Wu_GPT-4Vision_is_a_Human-Aligned_Evaluator_for_Text-to-3D_Generation_CVPR_2024_paper.pdf); [arXiv 2401.04092](https://arxiv.org/html/2401.04092v2)
- GPTEval3D follow-ups score six criteria: text-asset alignment, 3D plausibility, texture detail, geometry detail, overall score and style alignment. They turn pairwise comparisons into Elo; one study ran 120 pairwise comparisons. — [arXiv 2509.15772](https://arxiv.org/pdf/2509.15772); [Dream-in-Style arXiv 2406.18581](https://arxiv.org/pdf/2406.18581)
- 3D-DefectBench (2026) tests VLM judges on nine binary, fine-grained defects covering geometry, texture and prompt adherence. It compares 84 pipeline designs (VLM x camera protocol x visual input x prompt schema). Findings:
  - The choice of model causes the most variation.
  - A "compact six-view RGB protocol performs comparably to denser view sets".
  - Adding depth or normal channels did not clearly help.
  - The best of 12 VLMs still trails trained human labellers.
  - Binary judges catch most of the defects that humans rate severe.
  - The authors advise calibrating each full judge pipeline against human labels. — [arXiv 2607.10826](https://arxiv.org/abs/2607.10826)
- The same line of work notes a VLM sees only fixed renders, while human labellers can rotate and zoom the mesh. — [arXiv 2607.10826 (via search summary)](https://arxiv.org/pdf/2607.10826)
- In BlenderGym, Claude 3.5 Sonnet was the VLM most aligned with humans on pairwise judgments, at 0.66 agreement. Human-human agreement was 0.79 and chance is 0.5 (7,950 judgments from 50 participants). Qwen always favoured the second candidate regardless of order, so judges have position bias. — [BlenderGym arXiv 2504.01786](https://arxiv.org/html/2504.01786v1)
- Eval3D (CVPR 2025) has a semantic-consistency metric built on DINO features:
  - It renders views, projects each vertex into the per-view DINO feature maps and computes the variance of that vertex's features across views.
  - It reports the fraction of vertices whose variance is below a threshold, set at the 70th percentile of DINO variance on a hold-out set.
  - A generation whose semantic reading changes with viewpoint gets flagged.
  - Eval3D's geometric-consistency metric compares the mesh's analytic normals with normals predicted from 2D images by a monocular estimator, counting pixels under an angular threshold. It also has a structural metric based on Zero-123 novel views.
  - Its text-3D alignment is reported as about 16% better aligned with humans than GPT-4V. — [Eval3D arXiv 2504.18509](https://arxiv.org/abs/2504.18509); [project page](https://eval3d.github.io); [CVPR supplement](https://openaccess.thecvf.com/content/CVPR2025/supplemental/Duggal_Eval3D_Interpretable_and_CVPR_2025_supplemental.pdf)
- Gen3DEval is a fine-tuned VLM judge for pairwise comparison of appearance, text fidelity and surface quality. — [arXiv 2504.08125 (search summary)](https://arxiv.org/pdf/2504.08125)
- ReMu measures image-space penetration with silhouettes. It takes the outer garment's silhouette area A, re-renders after compositing the inner layers and body to get Â, and defines the intersection ratio as (A − Â)/A. This is a cheap 2D mask test that maps directly onto a "body showing through" check. — [ReMu arXiv 2508.01381](https://arxiv.org/pdf/2508.01381)

### Inferences
- A pre-3D image gate for a fixed body could run as follows:
  1. Generate or condition the image on the body render, for example the green mannequin.
  2. Segment the garment with an off-the-shelf segmenter. Compute the garment mask IoU against a "target coverage" mask (the body regions the garment should cover). Also measure skin pixels inside the target region: body showing through, or coverage holes.
  3. Run a six-view or four-view VLM judge with binary, named-defect questions ("is any skin visible on the torso: yes/no"), not a 1-10 score. Randomise the image order to counter position bias.
  4. Run DINO cross-view consistency on multi-view sets.
- All of this is headless Python.
- Binary, named-defect prompts match the 3D-DefectBench setup. Asking "which of A or B" in both orders and keeping only consistent answers addresses the position bias BlenderGym saw.

### Gaps
- I found no published threshold for the silhouette IoU at which a garment image should be rejected; it has to be set from the user's own labelled examples.
- I did not read the full 3D-DefectBench paper (the PDF exceeded the fetch limit), so its recommended prompt schemas and per-defect accuracies are not captured.
- No source specifically tests VLM judges on garment-on-body images; all the evidence is for general 3D objects.

## Mesh checks (watertight, manifold, self-intersection, thickness, budget, UVs, placement, nesting, ROM penetration)

### Takeaway
Basic topology checks are one-liners in trimesh and Open3D. The garment-specific checks are not standard library functions: penetration as a percentage across poses, and inner-to-outer layer distance. The draping literature, though, gives clear and reusable definitions:
- percentage of garment faces (by area) inside the body;
- percentage of vertices that collide;
- mean penetration depth from signed distance.

### Cited Findings
- trimesh exposes `is_watertight`, the Euler number, and splitting into watertight bodies. Its docs say mesh booleans are usually slow and unreliable, so validate meshes before any boolean. — [trimesh on PyPI](https://pypi.org/project/trimesh/); [trimesh README](https://raw.githubusercontent.com/mikedh/trimesh/6c158cce226500fc64b12acd265af0cf01d1c212/README.md)
- Open3D's example script checks edge-manifold, vertex-manifold, self-intersection (`is_self_intersecting()`), watertight and orientable in one pass, and lists the offending non-manifold edges and vertices. — [Open3D triangle_mesh_properties.py](https://sources.debian.org/src/open3d/0.19.0-5/examples/python/geometry/triangle_mesh_properties.py)
- There is a third-party wrapper over pymeshlab for repairing meshes to manifold and watertight. Its API was not verified. — [meshlab_cleanup](https://www.bohrium.com/en/sciencepedia/agent-tools/Cervidellus_meshlab_cleanup)
- Penetration metrics used in garment papers:
  - DIG: interpenetration ratio, the area of garment faces inside the body divided by total garment face area. — [DIG arXiv 2209.10845](https://arxiv.org/pdf/2209.10845)
  - ISP: percentage of garment mesh area that interpenetrates, reported with Chamfer distance and normal consistency. — [ISP arXiv 2305.14100](https://arxiv.org/pdf/2305.14100)
  - Multi-resolution pyramid draping: percentage of collided vertices, plus a surface-area difference check. — [arXiv 2311.02700](https://arxiv.org/pdf/2311.02700)
  - Self-supervised dynamics (2026): COL, the mean penetration depth of garment vertices below the body surface, from signed distance. — [arXiv 2606.25065](https://arxiv.org/pdf/2606.25065)
- Reported penetration rates give benchmarks of what "good" looks like:
  - ReMu reports inter-layer penetration below 0.5% across clothing categories after its penetration-removal step. — [ReMu arXiv 2508.01381](https://arxiv.org/html/2508.01381v1)
  - DAMA (2026) reports outer-garment penetration falling from about 41% for a baseline to 0.79% for its method, for both body-garment and garment-garment pairs. — [DAMA arXiv 2605.21001](https://arxiv.org/pdf/2605.21001)
- ContourCraft resolves existing cloth-on-cloth intersections with an intersection-contour loss and works even when the starting meshes already intersect. That makes it relevant for repairing nesting between layers, not only detecting it. — [ContourCraft arXiv 2405.09522](https://arxiv.org/html/2405.09522v2); [MPI project page](https://is.mpg.de/ps/en/projects/learning-to-resolve-intersections-in-neural-multi-garment-simulations)
- Meshy's API offers a free "Analyze Printability" endpoint and paid Repair Printability (10 credits). This is a vendor-side manifold and watertight check that costs nothing to call. Remesh and UV Unwrap cost 5 credits each. — [Meshy API pricing](https://docs.meshy.ai/en/api/pricing)
- Tripo's smart_low_poly option sets a face budget between 500 and 20,000, so the poly budget can be enforced at generation time. Sources disagree on its surcharge: +10 credits on Tripo's v3.1 page, +20 on a reseller's page. — [Tripo v3.1 dev docs](https://developers.tripo3d.com/en/models/v3-1); [3D AI Studio Tripo docs](https://www.3daistudio.com/Platform/API/Documentation/3d-generation/tripo)

### Inferences
- A headless mesh gate in trimesh or Open3D, in order from cheapest to dearest:
  1. Face count is within budget.
  2. Bounding box is within the body bounding box plus a margin. This catches wrong scale and placement.
  3. Count connected components. Floaters are a classic generator artefact; drop components under about 1% of total area.
  4. Non-manifold edges.
  5. Self-intersection.
- Then the body tests:
  - Use signed distance from garment vertices to the body mesh (trimesh's proximity and signed-distance queries) for percentage of vertices inside, penetration area ratio (the DIG definition), max depth and mean depth (the COL definition).
  - Use the same query outer-to-inner layer for nesting: the minimum and 5th-percentile clearance, and the share of vertices with negative clearance.
- "Required correction magnitude" can be measured directly: run the fitter or shrinkwrap and take the per-vertex displacement it applied, as mean, 95th percentile and max relative to body height. If a large share of vertices needed moving more than a few cm, the generation was badly sized and should be regenerated rather than forced on.
- Range of motion: skin the garment to the body rig. Evaluate the penetration metrics at N sampled poses from a ROM clip, for example 20 to 50 frames. Report the worst-frame and mean penetration area ratio.
- Thickness, for rigid armour: cast rays inward along the negated normals and take the distance to the opposite surface. Flag paper-thin shells under a minimum thickness, and over-thick shells that would push the next layer out.
- Target thresholds borrowed from the literature: under 1% penetration area for the final fit, the ReMu and DAMA order of magnitude. Tune them on the user's data.

### Gaps
- I found no sourced, standard metric for UV quality in this context, such as stretch, overlap or texel-density variance.
- I found no published ROM-based penetration benchmark for game garments; the papers above evaluate static poses or simulation sequences.
- PyMeshLab's thickness filter and self-intersection filter names were not verified.

## Post-fit checks (crumple and curvature change, edge and area distortion, render-and-critique, perceptual metrics)

### Takeaway
The draping literature measures how far a fit has deformed a garment through edge strain and bending (dihedral-angle) energy relative to the rest shape. These carry over directly as "how much did fitting crumple the asset" metrics, computed before versus after fitting. Image-level perceptual metrics exist too, but they are a weaker signal.

### Cited Findings
- arXiv 2606.25065 reports Bending Energy, computed per edge from the strain difference between predicted and reference values and scaled by stiffness. It also reports Bending Error, a per-edge L1 strain error against a physics simulator, and a Bending Error Distribution averaged over the top 10% of edges. It uses Mean Euclidean Distance as well. — [arXiv 2606.25065](https://arxiv.org/pdf/2606.25065)
- GAPS argues that self-supervised draping methods which push hard against body collisions produce unrealistic local stretching, and uses strain and bending minimisation as physics terms. Fixing penetration and preserving shape trade off against each other, so both must be gated. — [GAPS arXiv 2312.01490](https://arxiv.org/html/2312.01490v2)
- A review of draping methods notes that few can guarantee strain limits. — [arXiv 2405.11056](https://arxiv.org/html/2405.11056v1)
- An image-based, perceptually validated drape-similarity metric exists as an alternative to edge-based geometric metrics. — [arXiv 2304.06704](https://web3.arxiv.org/pdf/2304.06704)
- ISP pairs penetration percentage with Chamfer distance and normal consistency to measure shape fidelity after draping. — [ISP arXiv 2305.14100](https://arxiv.org/pdf/2305.14100)
- BlenderGym scores outputs with photometric loss, 1 − CLIP and Chamfer distance, and notes that these metrics "can miss physical plausibility." — [BlenderGym](https://arxiv.org/html/2504.01786v1)

### Inferences
Fitting keeps topology, so pre-fit versus post-fit comparison is per-element:
- Edge strain: |l' − l| / l per edge. Report the mean and 95th percentile, and the share of edges over 10%.
- Area distortion: the per-face area ratio, as the mean |log ratio|.
- Dihedral-angle change: the per-edge |θ' − θ|, the bending-energy proxy, as the mean and 95th percentile. High values concentrated in a small area mean crumpling.
- Laplacian: the change in Laplacian-coordinate magnitude, as a curvature-noise measure.
- Normal flips: faces whose normals rotated more than 90°.
- Rigid armour should have near-zero strain everywhere except at designed hinge points.

Then render-and-critique: render about six fixed views of body plus garment, with the body coloured strongly to show poke-through. Run the silhouette or skin-pixel test from Q1, then a binary VLM defect checklist. Use Chamfer or normal consistency against the unfitted garment as a fidelity guard, so that "fitting" cannot pass by squashing the design flat onto the body.

### Gaps
- I found no published pass/fail thresholds for edge strain or dihedral change in game asset fitting; papers report them as comparative errors, not gates.
- I found no study of perceptual metrics (LPIPS and similar) as a pass/fail gate for garment fit.

## How agentic 3D pipelines structure critique-and-retry, and their budgets and thresholds

### Takeaway
Published agentic systems use a render, critic-VLM, revise loop with a handful of views and a small number of iterations. They stop on VLM approval, not on a numeric threshold, and they report time rather than money. BlenderGym is the one quantitative source on budgets. It finds that a scaled verifier helps. With fewer than 30 queries, spend about a third of compute on verification; with more than 100 queries, spend about 73% on verification.

### Cited Findings
- LL3M (2025) is a multi-agent Blender code generator: planner, retrieval (BlenderRAG over the API docs), coder, critic, verifier.
  - The critic renders m = 5 views in Eevee, with camera distance set from the bounding box.
  - The critic sends the renders to Gemini 2.0 Flash, which returns pairs of (visual problem, suggested fix), for example "legs aren't attached to the seat" with "move the legs up the z-axis".
  - The verifier re-renders and checks each fix against the previous renders. The loop ends when the verifier approves; no maximum iteration count or numeric threshold is given.
  - Auto-refinement averages about 6 minutes, against about 4 for initial creation (33 generations). Each user edit takes about 38 seconds.
  - Models: Claude 3.7 Sonnet as coder, GPT-4o for planning and orchestration.
  - Failures: the VLM missed a disconnected handle. One pass fixed only 2 of 3 critiques. Without the prior code in context, the coder regenerates a quite different asset. — [LL3M arXiv 2508.08228](https://arxiv.org/html/2508.08228v1); [GitHub threedle/ll3m](https://github.com/threedle/ll3m); [project page](https://threedle.github.io/ll3m)
- SceneCraft (ICML 2024) has an inner loop: the LLM writes a Blender script, gets a rendered image back, and keeps improving the script until the result is good, with an LLM-Reviewer critiquing renders. The critique-revise step can repeat several times. Its outer loop learns a reusable "spatial skill" library. It reports CLIP-score gains of 45.1% and 40.9% over BlenderGPT. The code was not released at the time of the paper. — [SceneCraft arXiv 2403.01248](https://arxiv.org/html/2403.01248v1); [PMLR](https://proceedings.mlr.press/v235/hu24g.html)
- BlenderGym (CVPR 2025) has 245 scenes across 5 tasks, scored by photometric loss, 1 − CLIP and Chamfer distance against goal scenes.
  - Its search is a 3x4 tree (depth 3, breadth 4). At each step the verifier pairs off the proposals and runs pairwise elimination.
  - Scaling the verifier, by reselecting with k from 1 to 64, improved every metric. A scaled open 8B verifier (InternVL2-8B) beat unscaled GPT-4o and Claude 3.5 Sonnet.
  - VeriRatio, the share of compute spent on verification: 0.33 was best below 30 queries; 0.73 was best above 100 queries, where 0.33 ranked worst.
  - Cost was about $0.45 per 100 queries with the open models used. — [BlenderGym arXiv 2504.01786](https://arxiv.org/html/2504.01786v1); [blendergym.github.io](https://blendergym.github.io)
- A Planner–Actor–Critic framework for agent-augmented 3D modelling (2026) also uses a critic role. I did not read it in detail. — [arXiv 2601.05016](https://arxiv.org/html/2601.05016v1)

### Inferences
- For a garment pipeline, the LL3M pattern carries over:
  - The critic returns structured (problem, fix) pairs.
  - The verifier checks each fix against the previous renders.
  - Keep the previous attempt in context so a retry *edits* rather than restarts.
- With a paid generator, though, a retry is a *new sample* rather than a code edit. The BlenderGym framing (generate N, verify pairwise, pick the best) fits better than iterative repair.
- Use deterministic numeric gates (Q2/Q3) as hard rejects before any VLM call. Use the VLM only to rank or veto among candidates that have passed them. This also guards against VLM blind spots, such as the disconnected handle LL3M's critic missed.
- Cap the loop. No paper gives a cap; something like 3 rounds then escalate is a judgement call.

### Gaps
- I did not research MeshCoder or 3D-GPT; there are no notes on their loop structure.
- No source gives money-per-accepted-asset figures for a generator-in-the-loop pipeline.
- No r/aigamedev threads were reviewed; a local grep of the saved pages timed out on an unrelated folder.

## Cost control: keeping paid generator credits low in retry loops

### Takeaway
Meshy's current API pricing allows a staged funnel, each stage gating the next:
- image gate: 3-9 credits per image;
- cheap mesh-only draft: 5 credits on meshy-6-lite;
- full mesh: 20 credits on meshy-7.1;
- texture: about 10 credits, last.

Printability analysis is free. Texturing is billed separately, so geometry can be gated before any texture spend.

### Cited Findings
- Meshy API credit costs (current pricing page):
  - Text to 3D Preview, mesh only: 20 for meshy-7.1 and meshy-6; 5 for meshy-6-lite, meshy-t2 and meshy-t2.5.
  - Refine (texturing): 10 at 2K/4K, 15 at 8K, billed separately.
  - Image to 3D, mesh only: 20 for meshy-7.1/6, 5 for 6-lite. With 2K textures: 30 for 7.1, 15 for 6-lite.
  - Multi-Image to 3D: the same as Image to 3D; 6-lite supports up to 2K. Ultra geometry is +5.
  - Retexture: 10.
  - Text to Image: nano-banana and nano-banana-2-lite 3, nano-banana-2 6, nano-banana-pro and GPT Image 9.
  - Remesh 5, UV Unwrap 5, Rigging 5. Analyze Printability is free.
  - The page does not say whether failed tasks are refunded. — [Meshy API pricing](https://docs.meshy.ai/en/api/pricing)
- Meshy's changelog says meshy-7 retires as the preview, image-to-3D and multi-image model on 31 December 2026. — [Meshy changelog](https://docs.meshy.ai/api/changelog)
- Tripo bills in credits; credits are frozen at task creation. Extra web-app credits cost $0.01 each. Tripo once had separate "Draft" and "Refine" tiers with different concurrency limits (10 against 5), but I found no current official draft price. — [Tripo billing docs](https://developers.tripo3d.com/en/docs/billing); [Tripo OpenAPI announcement](https://www.tripo3d.ai/blog/announcement-tripo-openapi-platform-payment-system); [Tripo IT announcement](https://www.tripo3d.ai/it/blog/announcement-tripo-openapi-platform-payment-system)
- In BlenderGym, at small budgets (under 30 queries) spending most compute on generation (VeriRatio 0.33) was best. At large budgets, spending most on verification (0.73) was best. — [BlenderGym](https://arxiv.org/html/2504.01786v1)
- A scaled small open-source verifier can beat a closed frontier verifier, so verification can run on a cheap or local model. — [BlenderGym project page](https://blendergym.github.io)

### Inferences
Suggested funnel, cheapest gate first:
1. Concept image at 3-6 credits. Run the local segmentation, silhouette and skin-pixel checks plus a cheap VLM binary checklist. Generate several images per attempt and keep the best, since images are about 5x cheaper than meshes.
2. Mesh-only on meshy-6-lite at 5 credits. Run the free local mesh gates: budget, bounding box and scale, components, penetration via signed distance on the rest pose.
3. Only for survivors: regenerate on meshy-7.1 at 20 credits, or keep the lite mesh if it already passes.
4. Fit locally, then the post-fit distortion and ROM gates, still free.
5. Texture or retexture last, at 10 credits.

On costs: a reject at step 1 costs about 3-9 credits instead of 30. A reject at step 2 costs about 8-14 instead of 30. Whether meshy-6-lite drafts predict meshy-7.1 quality well enough to gate on is unverified; measure it on a small batch first.

### Gaps
- Whether Meshy refunds credits for failed or cancelled tasks is not confirmed; check the Task Lifecycle and Errors pages.
- I found no current official Tripo per-task price table.
- I found no data on how well cheap-model drafts predict expensive-model outcomes for the same prompt.
