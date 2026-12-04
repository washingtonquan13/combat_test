# Practitioner reports: AI 3D generators for clothing and armour on a shared rigged base (2025-2026)

Evidence labels: **[ANECDOTAL]** = a single practitioner's forum or Reddit post. **[VENDOR]** = the tool maker's own or sponsored claim. **[RESEARCH]** = a peer-reviewed or preprint method. No independent benchmarks were found. The two r/aigamedev threads were read from locally saved copies of the pages. Only the thread content was used; page chrome was ignored.

## 1. Concrete end-to-end workflows and the manual time spent fitting

### Takeaway
Two workflows recur. In the first, an image model paints multi-view concepts of each piece on a mannequin, Tripo or Meshy turns them into a mesh, the mesh is aligned in Blender or UE, and weights are transferred from the base body. In the second, a nude T-pose base is generated, then "dressed" variants are generated and their clothing cut out. Rigid pieces that follow a single bone work well. Close-fitting pieces (chest, shoulders, pants, boots) are the bottleneck. One studio reports **2-4 hours per pair of pants** of manual fitting, repeated for each body (male and female).

### Cited Findings
- **Nordic Wolf Studios (Aarhus, Crawling Darkness, UE 5.8.3, MetaHumans)** [ANECDOTAL, small studio, flagged as commercial self-promotion] — [r/aigamedev thread 1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for); the same author cross-posted on the [UE forum, 12 Oct 2026](https://forums.unrealengine.com/t/fitting-armour-clothing-to-metahumans-in-ue-5-8-3-best-workflow-to-avoid-hours-of-manual-fitting-per-set/2839852):
  - Their pipeline: ChatGPT paints each armour piece on a mannequin in front, side and back views. Tripo makes the mesh. UE import scales and aligns it automatically and transfers weights from the MetaHuman body. They use Garment Tool (a Fab plugin) for skinning, posing and hide masks.
  - "For simple, rigid pieces like helmets and bracers that already works surprisingly well. The pieces simply follow a bone."
  - Chest pieces, shoulders and boots still need "a lot of manual fitting," and it has to be done twice (male and female). Garment Tool "doesn't conform the shape to the body."
  - The OP said in the comments: "We can easily spend 2-4 Hours to fit a pair of pants manually, and if it does not work out we have to generate new ones."
  - After a weekend of in-house tooling, the OP reports a set that was "fully automated so far", with each piece equippable on its own. Toes still come through, as do the underarm and chest areas.
- **Hobbyist swappable-equipment workflow (Meshy plus Blender plus an LLM driving the Blender MCP)** [ANECDOTAL; the author says "I'm a hobbyist"] — [r/aigamedev thread 1xys506](https://www.reddit.com/r/aigamedev/comments/1xys506/my_swappable_equipment_workflow_for_3d_character) (about 7 days before 2026-11-26):
  - Do it once: generate an image of the target character in full armour.
  - For each piece (helmet, shoulders, chest, legs, boots, gloves): isolate it and generate front, back and side images. Do only one side of paired pieces.
  - A Python script drives the Meshy API: multi-image to 3D, then reduce to 3K or 10K vertices, then texture "with no PBR map (so it's smaller)", then export GLB.
  - Import into the same .blend as the rigged base in rest pose. Fit by hand with move, rotate and scale.
  - Fix local clipping by screenshotting it, marking it in red, and asking ChatGPT through the Blender MCP to fix that area. This "does not really work when asking to do a fitting of a large piece."
  - Rigging: rigid pieces go to a single bone. Deforming pieces (such as leather on the arms) get rigged with deformation, and a piece can mix rigid and deforming parts. Test in Blender before export. Mirror the paired pieces.
  - Core rule: "do not try to do full armor with several pieces at once on one single prompt... divide and conquer."
- **Commenter variant: nude-base-first** [ANECDOTAL] (same thread): make a nude T-pose character and rig it. Generate 2D images of it wearing equipment from all directions and run them through Tripo. Then have an agent remove the body and keep the armour in Blender, attached to the base. This "allowed for a consistent base character whose equipment can be changed out," but it is not perfect for complex pieces.
- **Commenter variant: Slavic RPG (UE)** [ANECDOTAL] — [thread 1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for): Tripo layers (linen shirt, gambeson, chainmail, belt, trousers, leg wraps, shoes) are generated separately. Claude fixing them in Blender "sometimes it works but its not good". The commenter is moving to Marvelous Designer driven by Python and plans to try MetaTailor.
- **Recommended conform recipe (UE forum reply, ChenDong, 13 Oct 2026)** [ANECDOTAL, technically detailed] — [UE forum](https://forums.unrealengine.com/t/fitting-armour-clothing-to-metahumans-in-ue-5-8-3-best-workflow-to-avoid-hours-of-manual-fitting-per-set/2839852):
  - Conform in the DCC first. Export each body in the same bind pose as the armour. Run Merge by Distance and delete loose verts.
  - Shrinkwrap a **low-poly cage** to the body with a small offset, then deform the armour through it with Mesh Deform or Surface Deform. Do not shrinkwrap the armour directly. On hard plates, move only the inner contact verts.
  - Weights: Data Transfer (nearest face interpolated), then Normalize All, capped at 4 influences. Copy border weights (shoulders, waist, knees) from the nearest body vert.
  - Two bodies need two fitted meshes on one skeleton, or UE Mutable with a body-type parameter and a morph. Chaos Outfit is for simulated cloth, not rigid plates.
  - Use a baked opacity mask on the body driven by the equipped pieces instead of deleting faces. Add pose-space correctives for the 2-3 worst attacks.
  - Use a leader-pose component, and socket or single-bone attachment for helmets and bracers.
- **CC 5.2 in-app pipeline** [VENDOR, sponsored] — [Creative Bloq / Reallusion](https://www.creativebloq.com/news/introducing-character-creator-5-2-from-ai-generated-meshes-to-living-3d-characters): it generates clothing, shoes, gloves and accessories from four-view references using Tripo (P2 for quad topology, H3.1) and Hunyuan V3.1, then conforms, auto-transfers skin weights and layers the result in CC. It admits a generated garment "isn't necessarily wearable."
- Tripo's own blogs say fitting, weight checks and testing still happen in Blender and Unity, and that transferring vertex groups from the body is "a starting point" [VENDOR] — [Tripo: clothes in Blender](https://www.tripo3d.ai/blog/collect/creating-unique-clothes-for--d-characters-in-blender-xkbonvohsda); [Tripo: outfit variants on an approved base](https://www.tripo3d.ai/blog/outfit-variants-approved-3d-character-base).

### Inferences
- Every working report generates **one piece at a time** against a fixed base, from multi-view images. None reports a single prompt for a full outfit.
- Rigid pieces attached to one bone are effectively solved. Close-fitting deformables are where all the manual time goes. Fitting time is per body type, so supporting N bodies multiplies it by N.
- LLM-plus-Blender-MCP fixes work only for small local clipping, not for whole-piece conforming.

### Gaps
- No report gives total hours per complete set, or a split between cleanup and fitting time. Tripo's representative asked for that split, and the OP did not answer it in the saved thread.
- No Godot-specific practitioner pipeline was found.
- Tripo's "concept to engine in one day" case study ([link](https://www.tripo3d.ai/blog/game-industry-character-workflow)) returned 403 and could not be read.

## 2. Recurring failure modes

### Takeaway
Practitioners name the same handful of failures. Fitting and conforming come first, then poor weight-transfer results on dense, non-body-aligned topology, clipping that appears only in large animation poses, body skin through armour, vertices "glued" together across limbs, and multi-piece prompts collapsing. Research papers explain the body-baked or fused-layer problem: generators output a single watertight mesh.

### Cited Findings
- Gaps and skin poke-through appear at the shoulders, waist and knees in attack animations even though idle looks fine. Toes come through boots, and clipping shows at the underarm and chest — [r/aigamedev 1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for) [ANECDOTAL].
- "Tripo meshes are dense and not built around the MetaHuman topology, so weight transfer is hit and miss until you clean up the mesh first." TransferBoneWeights crashes on orphan vertices — [same thread](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for); [UE forum](https://forums.unrealengine.com/t/fitting-armour-clothing-to-metahumans-in-ue-5-8-3-best-workflow-to-avoid-hours-of-manual-fitting-per-set/2839852) [ANECDOTAL].
- A false diagnosis: MetaHuman preset outfits delete the body faces under the clothing, so skin showing through may be missing geometry rather than a bad fit — [same thread](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for) [ANECDOTAL].
- One commenter's vertices "stick together (for example in the foot)" and bend glued together once the character moves. Problems "start when you mix these sets with different pieces." The OP suspected a wrong bone or bad multi-bone weights, and the commenter later reported that rework improved it — [r/aigamedev 1xys506](https://www.reddit.com/r/aigamedev/comments/1xys506/my_swappable_equipment_workflow_for_3d_character) [ANECDOTAL].
- Asking for full armour in one prompt "would go bad". The hobbyist calls AI "very bad at handling this type of scenario" — [same thread](https://www.reddit.com/r/aigamedev/comments/1xys506/my_swappable_equipment_workflow_for_3d_character) [ANECDOTAL].
- Some generated pieces simply fail and must be regenerated ("if it does not work out we have to generate new ones") — [1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for).
- The fused or body-baked cause, from research: most methods "represent the avatar as a singular mesh", which blocks independent editing of clothing and body — [Tailor, arXiv 2503.12052](https://arxiv.org/html/2503.12052v3); [StdGEN++, arXiv 2601.07660](https://arxiv.org/html/2601.07660v1); [DAGSM, arXiv 2501.04631](https://arxiv.org/pdf/2501.04631) [RESEARCH]. Hunyuan3D 2.0 is a shape DiT plus a paint stage that bakes multi-view images into textures, so it has no garment-layer concept — [Hunyuan3D 2.0](https://arxiv.org/html/2501.12202v3) [RESEARCH].
- Topology: one independent Blender guide says raw generated meshes arrive at 1-2 million faces and recommends hand retopology for deforming hero characters — [StraySpark](https://www.strayspark.studio/blog/reduce-polycount-ai-3d-model-blender-decimate-vs-remesh). Tripo itself says Smart Mesh does not yet fully replace its dedicated retopology — [Tripo Smart Mesh](https://www.tripo3d.ai/features/smart-mesh) [VENDOR].
- Tripo's own guide warns that clipping arises at extreme deformation and recommends stress-pose testing — [Tripo VRChat clothes](https://www.tripo3d.ai/blog/vrchat-how-to-add-clothes-to-avatar-easy) [VENDOR].
- "Custom Clothes on Metahumans is a Nightmare" (UE forum, 1 Apr 2026): the poster calls conforming and skin-weighting tedious and wants automatic conform on import. The only reply is a MetaTailor sales pitch — [UE forum](https://forums.unrealengine.com/t/custom-clothes-on-metahumans-is-a-nightmare/2710751) [ANECDOTAL].

### Inferences
- "Wrong bulk" and the "fit to one body" problem show up as the need for per-body fits (male and female) and inner-vertex conforming. Nobody reports a generator that respects a supplied body's measurements.
- Running weight transfer on uncleaned dense meshes (orphan or loose verts, non-manifold geometry) is a common hidden cause of bad weights and crashes. Cleaning up before transfer is the cheap fix people converge on.
- None of the threads explicitly discusses UV quality or symmetry. The hobbyist works around symmetry by generating one side and mirroring.

### Gaps
- No practitioner report on Rodin/Hyper3D or Trellis for garments specifically.
- No quantified failure rate (for example, the fraction of generations rejected).

## 3. Tools that automate fitting or rigging, and how they handle layered armour

### Takeaway
Several tools claim conforming, weight transfer or layering. Reallusion CC 5.2 (Smart Outfit Layering, Auto Skin Weight Transfer), MetaTailor (with UE and Unity bridges), Garment Tool on Fab, UE Mutable, Tripo segmentation and rigging, and Meshy auto-rig are the main ones. The only independent evidence is user reports. Garment Tool skins and masks well but does not conform. MetaTailor is mentioned as something to try or is vendor-promoted. No source shows any tool reliably handling **layered rigid armour**. Ready Player Me is gone (shut down 31 Jan 2026).

### Cited Findings
- **Garment Tool (Fab):** "good at" skinning, posing and hide masks, "but it doesn't conform the shape to the body" — [r/aigamedev 1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for) [ANECDOTAL]. A UE forum reply says to use it only for skinning touch-up after conforming — [UE forum](https://forums.unrealengine.com/t/fitting-armour-clothing-to-metahumans-in-ue-5-8-3-best-workflow-to-avoid-hours-of-manual-fitting-per-set/2839852).
- **Reallusion CC 5.2:** Smart Outfit Layering (drag-and-drop layer order, tuck-in, mesh collision detection, shrink intensity), Auto Skin Weight Transfer through templates, Skin Weight Copy, a Tripo-based quad remesh, and cloud credits. No numbers are given for rigid armour — [Creative Bloq, sponsored](https://www.creativebloq.com/news/introducing-character-creator-5-2-from-ai-generated-meshes-to-living-3d-characters); [Reallusion AI page](https://www.reallusion.com/character-creator/ai-character-creator.html) [VENDOR].
- **MetaTailor (Hologress):** UE Bridge public beta in July 2025 for UE 5.6, with "Send to MT" round-trips. Version 2.5 added UE5 and Unity bridges with "self-adaptive" clothing. It is Windows-only and rental-only — [CG Channel](https://www.cgchannel.com/tag/fit-3d-clothing-to-metahuman); [Digital Production](https://digitalproduction.com/2025/07/28/metatailors-one-click-dress-up-unreal-engine-bridge-plugin-arrives-in-public-beta/); [80.lv](https://80.lv/articles/metatailor-v2-5-will-enhance-your-workflow-with-real-time-self-adaptive-clothing) [VENDOR/press]. No practitioner reported results with AI armour. One commenter said "I will also try metatailor" — [1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for).
- **UE Mutable / Chaos Outfit:** recommended for multi-body-type fits (Mutable). Chaos Outfit is said to suit simulated cloth, not rigid plates — [UE forum reply](https://forums.unrealengine.com/t/fitting-armour-clothing-to-metahumans-in-ue-5-8-3-best-workflow-to-avoid-hours-of-manual-fitting-per-set/2839852) [ANECDOTAL].
- **Epic CLO / Marvelous LiveSync** for simulated garments to MetaHumans — [Epic news](https://www.unrealengine.com/news/tailoring-for-metahumans-clo-and-marvelous-designer-to-unreal-engine-demo) [VENDOR].
- **Tripo segmentation:** splits along "joints, armor seams and major components" in about 90 s, and Tripo says rigging works better on separated parts. No independent armour test was found — [Tripo segmentation blog](https://www.tripo3d.ai/blog/auto-split-model-into-parts); [Scenario](https://www.scenario.com/blog/tripo-segmentation-3d-mesh-editable-parts-scenario) [VENDOR/partner]. A Tripo Studio US representative on Reddit conceded that "generation itself isn't really the issue anymore, it's everything between the generated mesh and something that reliably deforms" — [1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for).
- **Meshy auto-rigging:** claims skeleton, weights and blend shapes for its own humanoid characters — [Meshy](https://www.meshy.ai/use-cases/free-game-assets/character-rigging) [VENDOR]. No report shows it rigging separate garments onto an external base. The hobbyist rigs in Blender instead — [1xys506](https://www.reddit.com/r/aigamedev/comments/1xys506/my_swappable_equipment_workflow_for_3d_character).
- **Robust Skin Weights Transfer via Weight Inpainting** (Epic researchers, SIGGRAPH Asia 2023): copies weights only where the match is confident, then inpaints the rest. It targets garments that differ a lot in shape from the body. Open libigl Python code is available, plus a paid Blender add-on and a Maya port — [paper page](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer); [GitHub](https://github.com/rin-23/RobustSkinWeightsTransferCode); [Maya port](https://mitsuaki0321.github.io/maya-fake-tools/en/rig/robust_weight_transfer.html) [RESEARCH]. No practitioner thread found cites it, although it addresses the "weight transfer hit and miss" complaint directly.
- **Ready Player Me:** acquired by Netflix in Dec 2025, with public services shut down on 31 Jan 2026 (one source says 30 Jan). Its modular outfit system is no longer available — [TechCrunch](https://techcrunch.com/2025/12/19/netflix-acquires-gaming-avatar-maker-ready-player-me/); [Frame VR](https://learn.framevr.io/blog/rpm-closure).

### Inferences
- The tools split into **skinners and maskers** (Garment Tool, CC weight transfer, Meshy and Tripo rigging) and **conformers** (MetaTailor, the CC 5.2 shrink and collision tools, Marvelous/CLO). Only the conformers address the reported bottleneck, and they are oriented toward soft cloth. For rigid plates, the practitioner advice is the cage (Mesh Deform or Surface Deform) and moving only the inner verts.
- Engine-agnostic open options for a Godot pipeline: the Blender cage conform, Data Transfer or Robust Weight Transfer, and a body opacity mask driven by equipped pieces.

### Gaps
- I found no independent tests of Kinetix, Anything World, Avaturn, Meshcapade, Masterpiece X or Accurig on separate garments or armour. Kinetix and Anything World are animation and rigging tools, and none of the sources showed them fitting garments.
- No report evaluates CC 5.2 Smart Outfit Layering on multi-layer AI armour outside Reallusion's own marketing.

## 4. Reported numbers (success rates, credits, time per asset)

### Takeaway
Hard numbers are scarce and anecdotal. There are 2-4 hours of manual fitting per pair of pants per body (one studio), a 3K-10K vertex target for game pieces (one hobbyist), about 90 s for Tripo segmentation (vendor), and 1-2M faces for raw meshes (one guide). I found no credits-per-usable-asset or success-rate figures.

### Cited Findings
- 2-4 h of manual fitting for a pair of pants, with regeneration if it fails; it is done twice for male and female — [r/aigamedev 1x4ez22](https://www.reddit.com/r/aigamedev/comments/1x4ez22/our_chatgpt_tripo_unreal_armour_pipeline_for) [ANECDOTAL].
- Meshy pieces are reduced to 3K or 10K vertices and textured without PBR maps to save size. The hobbyist calls it "a bit more time/token consuming" than a single prompt but "still super fast compared to no AI at all" — [1xys506](https://www.reddit.com/r/aigamedev/comments/1xys506/my_swappable_equipment_workflow_for_3d_character) [ANECDOTAL].
- Tripo segmentation takes about 90 s per model — [Tripo](https://www.tripo3d.ai/blog/auto-split-model-into-parts) [VENDOR].
- Raw AI meshes arrive at 1-2M faces — [StraySpark](https://www.strayspark.studio/blog/reduce-polycount-ai-3d-model-blender-decimate-vs-remesh).

### Inferences
- The cost per set scales roughly as (number of close-fitting pieces) × (number of body types) × hours. Rigid single-bone pieces are close to free.

### Gaps
- No credits-per-usable-asset, rejection rate or full-set hour total from any practitioner.
- An older Fuse/Mixamo Steam thread with the "autorig the nude body, copy weights to clothing" advice dates from 2014 and is excluded as out of range — [Steam](https://steamcommunity.com/app/257400/discussions/0/522728814507927054).
- Polycount, YouTube, X and GDC 2025-2026 searches surfaced no practitioner content specific to this topic. The Medium review "Meshy AI 3D Generator Review 2026", Tripo's studio case study and the CG Channel CC 5.2 round-up all returned 403 and could not be read.
