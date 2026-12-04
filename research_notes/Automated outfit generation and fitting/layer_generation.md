# Generating nested outfit layers with image/text-to-3D (Tripo, Meshy, research)

Research date: 2026-11-26. Most vendor facts come from official docs (docs.meshy.ai, developers.tripo3d.com). Some Tripo endpoint details come only from third-party wrappers (Alibaba Model Studio, WaveSpeed, fal.ai, ComfyUI docs) and are marked as such. Two r/aigamedev threads were read from local saved copies, so they are cited by local path.

## 1. What Tripo and Meshy offer for clothing, part separation and body conditioning

### Takeaway
Neither vendor can condition a generation on an existing 3D body. Both can generate in A-pose or T-pose and take multi-view images, and both can now split a mesh into parts after generation. Tripo has more part tooling: generate_parts at generation time, mesh segmentation, and HoloPart-style part completion. Meshy's Auto Split is aimed at 3D printing. In both, any "fit to body" has to come in through the input images.

### Cited Findings
**Meshy (API)**
- Multi-Image to 3D launched 2025-04-29 and takes 1 to 4 images of the same object. `is_a_t_pose` was added 2025-08-18 and replaced by `pose_mode` (`a-pose` / `t-pose` / default) on 2025-12-04 for Text-to-3D preview, Image-to-3D and Multi-Image-to-3D. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Multi-Image to 3D gained `texture_image_urls` (1 to 4 texture reference images) on 2026-08-18, `ultra_mode` on 2026-09-01, meshy-7.1 on 2026-09-18, and `texture_model` on 2026-11-03. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Retexture added `multiview_image_urls` (2026-08-12), `remove_lighting` (2026-02-28) and `enable_original_uv` (2025-11-04). meshy-n1 (2026-11-02) makes 2K base-colour textures from up to 4 reference images. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Auto Split API (2026-09-09) splits an untextured Meshy 6 or 7 model into separate printable parts, either "by named parts or by color region". It accepted textured input from 2026-09-16 and gained `keep_texture` on 2026-10-30. Smart Topology `meshy-t2` (2026-08-13) produces "naturally separated parts". — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Image to Image and Text to Image launched 2025-12-31 with nano-banana models and multi-view generation. `remove_background` was added 2026-08-17 and `input_task_id` 2026-09-14. GPT Image 2.5 and 2.6 tiers are also available. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Rigging gained `skeleton_template` (`mixamo`, `ue5_mannequin`) and `include_fingers` on 2026-11-10. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Retirements: Meshy-4 retired 2026-03-20; Meshy-5 retired 2026-10-10; meshy-7 retires for generation on 2026-12-31. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md)
- Credit prices:

  | Operation | Credits |
  |---|---|
  | Image-to-3D or Multi-Image-to-3D (meshy-7.1/6), mesh only | 20 |
  | Same, with 2K/4K texture | 30 |
  | Same, with 8K texture | 35 |
  | Ultra geometry (`geometry_resolution` 2k/4k, meshy-7.1) | +5 |
  | meshy-6-lite multi-image | 5 (mesh) / 15 (2K) |
  | Retexture, 2K/4K | 10 |
  | Retexture, 8K | 15 |
  | Remesh | 5 |
  | UV Unwrap | 5 |
  | Rigging | 5 |
  | Auto Split | 10 |
  | Image-to-Image, nano-banana | 3 |
  | Image-to-Image, nano-banana-pro | 9 |
  | Image-to-Image, GPT Image | 12 |

  — [Meshy API pricing](https://docs.meshy.ai/api/pricing.md)
- The Retexture docs list the allowed source tasks as Text-to-3D Preview, Text-to-3D Refine, Image-to-3D or Remesh. Multi-Image-to-3D is not listed, so the likely route is to pass the result through Remesh first. — [Meshy retexture doc (via search summary)](https://docs.meshy.ai/api/retexture.md)

**Tripo (API)**
- `POST https://openapi.tripo3d.com/v3/generation/multiview-to-model` (task `multiview_to_model`).
  - Views are keyed `front`, `left`, `back`, `right`. Front is required, at least 2 images are needed, and the input can also be a task_id from a prior `image_to_multiview` or `edit_multiview` task.
  - Models: `v3.1-20260211` (recommended), `v3.0-20250812`, `v2.5-20250123`.
  — [Tripo docs: Multiview to Model](https://developers.tripo3d.com/en/docs/generation-multiview-to-model/standard.md)
- `generate_parts` (v3.0+) has three constraints. It requires `texture=false` and `pbr=false`, or the call fails with error 1004. `quad` is ignored. If `smart_low_poly` is set, it wins and no parts are produced. — [Tripo docs](https://developers.tripo3d.com/en/docs/generation-multiview-to-model/standard.md)
- Topology options:
  - `smart_low_poly` gives clean topology for simple inputs and may fail on complex ones. Face limits are 500 to 20k triangles, or 500 to 10k quads.
  - `quad` forces FBX output.
  - `face_limit` guidance: 50k to 100k faces is "game-ready".
  - `auto_size` scales to real-world metres.
  — [Tripo docs](https://developers.tripo3d.com/en/docs/generation-multiview-to-model/standard.md)
- Credits for generate_parts are not published first-party. One reseller lists 3.0 multiview at 40 credits with +40 for generate_parts. Another lists $0.24 base and +$0.24 for parts. The sample response in the official docs shows `credits_consumed: 100.00`. — [3daistudio Tripo doc](https://www.3daistudio.com/Platform/API/Documentation/3d-generation/tripo); [Tripo docs](https://developers.tripo3d.com/en/docs/generation-multiview-to-model/standard.md)
- Mesh segmentation is a separate task.
  - v1.0 is geometry-based; v2.0 adds semantic labels, with granularity simple, balanced (default) or finer.
  - Its input is a succeeded model task.
  - Mesh completion takes `original_model_task_id` from a segmentation task, with `completion_mode` `ai_completion` (generates the missing geometry) or `quick_cap` (only seals open boundaries). It targets parts by names such as `tripo_part_0`.
  — [Alibaba Tripo-Mesh Segmentation](https://help.aliyun.com/en/model-studio/tripo-segmentation-api-reference); [Alibaba Tripo-Mesh Completion](https://help.aliyun.com/en/model-studio/tripo-mesh-completion-api-reference); [WaveSpeed Mesh Complete](https://wavespeed.ai/docs/docs-api/tripo3d/mesh-complete)
- "Smart Segment" is exposed by wrappers. It accepts a GLB up to 150 MB or an image, returns named editable parts, and takes an optional text hint naming which parts to split. WaveSpeed charges $0.66 per run. The ComfyUI node outputs the GLB, comma-separated part names, a parts description and a mask image. — [WaveSpeed Smart Segment](https://wavespeed.ai/docs/docs-api/tripo3d/smart-segment/model); [ComfyUI TripoSmartSegmentNode](https://docs.comfy.org/built-in-nodes/TripoSmartSegmentNode)
- fal's Tripo segment endpoint returns part names that can be passed to the remesh endpoint's `part_names` so the parts survive remeshing. — [fal Tripo Segment](https://fal.ai/models/tripo3d/tripo/segment/llms.txt)
- Tripo Studio's "Segmentation with Part Completion" is based on HoloPart (VAST/Tripo research, ICLR 2026). Tripo's own blog notes that "errors in the segmentation stage propagate to the completion stage". — [Tripo blog: HoloPart](https://www.tripo3d.ai/blog/what-is-holopart); [HoloPart arXiv](https://arxiv.org/abs/2504.07943)

### Inferences
- For layered gear, Tripo's segmentation plus completion is the only vendor tool that can rebuild the hidden inner surface of a part, for example the gambeson under a mail shirt. Meshy Auto Split only cuts along regions, so the occluded inner layer stays hollow or missing.
- `pose_mode=a-pose` (Meshy) and A/T-pose input images (Tripo) are the only pose controls. A layer only lands in the base body's frame if the input images were rendered from that body's pose and camera.
- Tripo's generate_parts cannot be combined with texture, so the parts route is: geometry with parts first, then texture each part afterwards.

### Gaps
- No first-party Tripo credit table for generate_parts, segmentation or completion was found.
- The official developers.tripo3d.com pages for `image_to_multiview` and `edit_multiview` returned an empty shell, so their parameters (pose options, view count) are unverified.
- There is no evidence that either vendor accepts a 3D body mesh as a conditioning input. No such feature was found.

## 2. Strategies: worn-on-mannequin and subtract, whole outfit then segment, per-layer with outer references, image editing for consistent views

### Takeaway
Practitioners in 2026 use two camps. In one, each piece is generated separately from its own front/side/back views and then hand-fitted ("divide and conquer"). In the other, the whole outfit is generated worn on a nude T-pose base body, then the clothing is segmented and the body removed. Both still end in manual fitting for close-fitting pieces (chest, shoulders, boots, trousers). Rigid pieces (helmets, bracers, plate) work well when parented to a single bone.

### Cited Findings
- **One piece at a time.** One hobbyist workflow first generates an image of the fully armoured target character. Then, for each piece, it generates front, back and side views of that piece alone (one side only for paired items). It sends those to Meshy multi-image via a Python API script, which generates, reduces to 3K to 10K vertices and textures without PBR. The piece is hand-placed over the rigged base body in rest pose. Clipping is fixed via LLM + Blender MCP, which "does a decent job ... in a very specific and small area" but not for whole-piece fitting. Rigid pieces go on one bone; deforming ones get weights. The author's view: full armour from one prompt "would go bad". — r/aigamedev "My swappable equipment Workflow for 3D character" (local copy: `D:\BrowserDownloads\My swappable equipment Workflow for 3D character _ r_aigamedev.html`)
- **Whole outfit, then subtract the body.** A commenter on the same thread makes a nude T-pose base character, generates 2D images of that character wearing the equipment from all directions, and loads them into Tripo. The results are segmented, and an agent removes the body and attaches the clothing parts to the base. It is "not a perfect process for some armor pieces that are complex" but keeps a consistent base. — same thread (local copy above)
- **Studio pipeline (Crawling Darkness, UE5).**
  - The steps are: ChatGPT paints the piece onto a mannequin in front, side and back views; Tripo builds the mesh; UE auto-scales and aligns it, and weights are transferred from the MetaHuman body.
  - Rigid helmets and bracers "already work surprisingly well". Chest, shoulders and boots need heavy manual fitting, done twice (male and female body). Attack poses show gaps and poke-through at shoulders, waist and knees.
  - Tripo meshes are dense and not built around the body topology, so weight transfer is "hit and miss until you clean up the mesh first".
  - Fitting a pair of trousers by hand can take 2 to 4 hours.
  - Another user generates a linen shirt, gambeson, chainmail and belt as separate Tripo pieces and fits them with Marvelous Designer driven by Python, or with MetaTailor.
  - A Tripo Studio staffer replied that generation "isn't really the issue anymore", and the gap is everything between the mesh and reliable deformation.
  — r/aigamedev "Our ChatGPT → Tripo → Unreal armour pipeline for MetaHumans works, but fitting is still the bottleneck" (local copy: `D:\BrowserDownloads\Our ChatGPT → Tripo → Unreal armour pipeline ... r_aigamedev.html`)
- **Segment-then-complete research.**
  - HoloPart first segments with SAMPart3D into incomplete surface patches, then a diffusion model completes each part into full geometry ("amodal" parts). It was benchmarked on ABO and PartObjaverse-Tiny, not clothing. — [HoloPart arXiv 2504.07943](https://arxiv.org/html/2504.07943v1)
  - PartCrafter (NeurIPS 2025, MIT licence, open-sourced 2025-07-13) "jointly generates multiple parts and objects from a single RGB image in one shot". — [PartCrafter arXiv](https://arxiv.org/html/2506.05573v1); [repo mirror/listing](https://awesome.ecosyste.ms/projects/github.com%2Fwgsxm%2FPartCrafter)
  - OmniPart plans a variable-length sequence of part bounding boxes autoregressively, then generates the parts. No repo was confirmed. — [OmniPart arXiv 2507.06165](https://arxiv.org/html/2507.06165v1)
  - Hunyuan3D-Part has two components, P3-SAM (segmentation) and X-Part (decomposition). The public repo is a "light version of X-Part"; the full version is on Hunyuan3D-Studio. The repo found is under a personal account, so its official status is unconfirmed. — [Hunyuan3D-Part GitHub](https://github.com/JDScript/Hunyuan3D-Part); [X-Part arXiv 2509.08643](https://arxiv.org/pdf/2509.08643)
- **Image-model turnarounds.**
  - Tool guides recommend building the multi-angle sheet (front, left, right, back) from one locked reference image and reusing the sheet as the reference for every later image.
  - Nano Banana Pro is commonly recommended for consistency. Scenario reports Seedream 4.5 is similar or better with fewer steps.
  - These are vendor blogs, not independent tests.
  — [Scenario: character turnarounds](https://help.scenario.com/en/articles/generate-character-turnarounds/); [invideo FAQ](https://invideo.io/faq/how-do-you-create-a-multi-angle-character-turnaround/)
- Meshy's own API now bundles nano-banana and GPT-Image image-to-image (3 to 12 credits). The turnaround-editing step and the multi-image-to-3D step can therefore chain in one vendor via `input_task_id`. — [Meshy pricing](https://docs.meshy.ai/api/pricing.md); [Meshy changelog](https://docs.meshy.ai/api/changelog.md)

### Inferences
- Nesting fails when layers come from independent generations, because each run reinvents bulk and scale. Two strategies fix the frame of reference:
  - **Worn-on-body, then subtract.** Generate the entire outfit on the actual base body, rendered from that body's own A-pose in fixed orthographic cameras, then segment. Bulk relationships are consistent by construction, but inner layers are occluded.
  - **Outer layer first, then strip one layer at a time.** Repeat image edits that remove the outermost layer ("same image, mail removed, gambeson visible"). Each layer's view set then shares camera, pose and silhouette with the layer above it, and each is generated separately.
- For hidden inner surfaces, segmentation plus amodal completion (HoloPart / Tripo mesh_completion `ai_completion`) is the only automated way found to recover geometry under an outer layer.
- Either way, a post-process "push-out" against the body and the next-inner layer is still needed. The threads show generation alone never achieves penetration-free nesting.

### Gaps
- No public, measured comparison was found of the two strategies for layer nesting accuracy.
- No source tested HoloPart, PartCrafter or Tripo segmentation specifically on clothing or armour layers.

## 3. Multi-view consistency and how much it matters for Meshy/Tripo multi-image input

### Takeaway
Both vendors accept only 2 to 4 views, so any inconsistency between them (detail drift, silhouette mismatch) becomes geometry error. Tripo can produce its own consistent views via `image_to_multiview` and `edit_multiview` and chain them by task_id. MV-Adapter (ICCV 2025) is the main open multi-view generator that can be self-hosted.

### Cited Findings
- Tripo multiview accepts a task_id from `image_to_multiview` or `edit_multiview`. The vendor's own multi-view generator and editor can therefore feed reconstruction directly. View keys are fixed to front, left, back and right. — [Tripo docs](https://developers.tripo3d.com/en/docs/generation-multiview-to-model/standard.md)
- Meshy Multi-Image to 3D takes 1 to 4 images "of the same object, taken from different angles". It added `multi_view_thumbnails` output on 2026-05-26. — [Meshy changelog](https://docs.meshy.ai/api/changelog.md); [Meshy multi-image doc](https://docs.meshy.ai/api/multi-image-to-3d)
- MV-Adapter is a plug-and-play adapter that adds multi-view generation to existing T2I diffusion models at 768px on SDXL. It updates few parameters, which "limits overfitting" to the base model's prior. HF weights are Apache-2.0, code is at github.com/huanngzh/MV-Adapter, and it was accepted at ICCV 2025. — [MV-Adapter arXiv](https://arxiv.org/abs/2412.03632v1); [HF model card](https://huggingface.co/huanngzh/mv-adapter); [ICCV poster](https://iccv.thecvf.com/virtual/2025/poster/487)
- BAG generates multi-view images conditioned on a target body, using body-conditioned multiview images as control, and feeds them to a native 3D diffusion model. Alignment comes from silhouette-based similarity transform recovery plus physics-based penetration removal. This is direct evidence that body-conditioned views are the lever for fit. — [BAG arXiv 2501.16177](https://arxiv.org/abs/2501.16177); [project page](https://bag-3d.github.io)

### Inferences
- The practical lever is to render the base body from 4 fixed orthographic cameras and use those renders as the edit canvas for every layer's views. Every layer's silhouette then lives in the same camera frames, which is a manual approximation of BAG's body conditioning.
- Zero123++ and Era3D were not re-checked in this pass. MV-Adapter is the more recent (ICCV 2025) option.

### Gaps
- There is no quantitative data on how much cross-view inconsistency degrades Meshy or Tripo reconstruction.
- Zero123++ and Era3D 2025-26 status was not verified.

## 4. Research on body-conditioned or layered garment generation and usable code

### Takeaway
Code is available for the sewing-pattern families: GarmentCode, ChatGarment and AIpparel (listed). These produce body-fit garments by simulation rather than direct mesh generation. BAG is the closest match to "generate a wearable mesh aligned to this body", but no code release was confirmed. Layered-avatar papers (LAGA, HumanLiff) are Gaussian or NeRF based and not game-ready.

### Cited Findings
- **GarmentCode.** Official implementation at github.com/maria-korosteleva/GarmentCode (parametric sewing patterns plus the GarmentCodeData dataset). The configurator demo was offline in April 2025 and returned 2025-06-03. — [GarmentCode arXiv](https://arxiv.org/html/2306.03642v2); [mirror repo](https://github.com/XiaobenLi00/GarmentCode)
- **ChatGarment (CVPR 2025).** Public code at github.com/biansy000/chatgarment, plus a Hugging Face dataset. Text-based generation is listed as "Coming Soon". — [ChatGarment GitHub](https://github.com/biansy000/chatgarment); [CVPR paper](https://openaccess.thecvf.com/content/CVPR2025/papers/Bian_ChatGarment_Garment_Estimation_Generation_and_Editing_via_Large_Language_Models_CVPR_2025_paper.pdf)
- **AIpparel.** A multimodal foundation model for generating and editing sewing patterns. An aggregator lists the code at github.com/georgeNakayama/AIpparel-Code (not opened). — [relatedrepos listing](https://relatedrepos.com/gh/georgeNakayama/AIpparel-Code); [arXiv 2412.03937](https://arxiv.org/abs/2412.03937)
- **GarmageNet (Style3D, 2025).** Encodes multi-layered garments as per-panel geometry images. It generates "multi-layered garments with body-conforming initial geometries and intricate sewing patterns". Code status is unverified (project page style3d.github.io/garmagenet). — [GarmageNet arXiv](https://arxiv.org/html/2504.01483v4)
- **GarmentDiffusion (IJCAI 2025).** Sewing-pattern generation with multimodal diffusion transformers. — [IJCAI](https://www.ijcai.org/proceedings/2025/163)
- **DressCode.** Autoregressive sewing-pattern generation from text. — [arXiv 2401.16465](https://arxiv.org/html/2401.16465v4)
- **GarmentCrafter (2025).** Single-view garment reconstruction via progressive novel-view synthesis. It was applied to text-to-image garment images. No code was found. — [arXiv 2503.08678](https://arxiv.org/pdf/2503.08678)
- **GarmentDreamer (2024).** 3DGS-guided garment synthesis. The project page is xuan-li.github.io/GarmentDreamerDemo; no code was confirmed. — [arXiv 2405.12420](https://arxiv.org/html/2405.12420v1)
- **BAG (Tencent XR Vision Labs + CUHK-SZ, Jan 2025).** Body-conditioned multiview, then 3D diffusion, then silhouette alignment and physics penetration removal. No confirmed code. — [BAG](https://bag-3d.github.io)
- **LAGA (2024, revised 2025).** A layered Gaussian-splatting avatar with one layer per garment. — [arXiv 2405.12663](https://arxiv.org/abs/2405.12663v2)
- **HumanLiff (2023).** Layer-wise generation, with each garment layer conditioned on the layers already dressed. — [arXiv 2308.09712](https://arxiv.org/pdf/2308.09712)

### Inferences
- The sewing-pattern route (GarmentCode, ChatGarment) natively produces garments that drape over a given body and can be layered by simulation order. It covers cloth (gambeson, tunic, trousers) but not rigid plate, mail rings or boots.
- For armour and rigid gear, the realistic option is the vendor-mesh route plus a deterministic fit pass, following BAG's recipe: similarity transform from silhouettes, then penetration removal against the body and inner layers.
- Of the layering papers, only HumanLiff conditions each layer on the inner layers. It is old and not mesh/game output, so it informs ordering (inner to outer) rather than giving usable tooling.

### Gaps
- Garment3DGen code status was not resolved; the search mixed it up with GarmentDreamer.
- LayerGA, ClothCraft and 2026 layered-avatar papers were not found or not checked within the tool budget.
- AIpparel's repo was not opened to confirm a licence or weights.
- No paper was found that generates rigid armour layers conditioned on a body mesh with released code.
