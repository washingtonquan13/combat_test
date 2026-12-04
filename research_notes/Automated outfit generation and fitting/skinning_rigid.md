# Automatic Skin-Weight Transfer for Clothing and Armour (Rigid vs Deformable)

## Weight transfer methods: which handle loose garments, skirts and long coats best?

### Takeaway
Plain closest-point transfer (Maya Copy Skin Weights, Blender Data Transfer "nearest face interpolated", Roblox auto-skin) is the production baseline. It fails on anything not skin-tight: sleeves bind to the torso, skirts split between legs, and collars follow the jaw. The best-documented automated fix is Epic's "Robust Skin Weights Transfer via Weight Inpainting" (Abdrashitov et al., SIGGRAPH Asia 2023). It copies weights only where a match is confident (distance plus normal test) and solves a smooth Laplacian fill for the rest. It is MIT-licensed Python on libigl, ships in UE5 as the "Inpaint Weights" transfer method, and has a free third-party Blender add-on. Learned auto-riggers (UniRig, Puppeteer) predict skeleton plus weights for arbitrary meshes. For garments, their value is adding spring/secondary chains, not better body-following weights.

### Cited Findings
**Closest-point baseline and its failure modes**
- The paper describes current production tools (it cites Maya 2024 Copy Skin Weights) as boiling down to a closest-point query with barycentric interpolation of the source weights. The authors say their own closest-point baseline gave results very similar to Maya's — [Abdrashitov et al. 2023 preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
- Observed failures of closest-point transfer — [Abdrashitov et al. 2023](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf):
  - T-shirt sleeve vertices match to the torso.
  - A flared-pants vertex on the left leg matches to the right leg.
  - A babydoll dress hem gets "a sharp break in the middle" from matching to the legs.
  - A poncho is mis-skinned around the arms and back.
  - Armpit and crotch vertices split between bone sets without falloff, so edges stretch when the arm is raised.
  - Collars inherit neck/jaw weights and follow the jaw.
- Roblox's runtime automatic skinning transfer has the same failure mode. Its docs warn it can deform layered clothing "based on an incorrect body part" because it relies on closest distance to the cage. Examples given: a dress catching on the arms while running, and pants mapping to the feet. The suggested fix is trimming the outer cage to the relevant region — [Roblox docs](https://create.roblox.com/docs/art/accessories/automatic-skinning-transfer)

**Robust Weight Transfer via Inpainting (Abdrashitov, Raichstat, Monsen, Hill — Epic Games, 2023)**
- **Stage 1 (matching).** For each target vertex, accept its closest point on the body only if both tests pass — [preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf):
  - Distance below D = 0.05 × the target bounding-box diagonal.
  - Normal deviation below Θ = 35°.
  - An optional second pass with flipped normals recovers inner layers of multilayer fabric (for example, the inside of a sleeve).
- **Stage 2 (inpainting).** Unmatched vertices get weights from argmin trace(Wᵀ(−L + L M⁻¹ L) W), a mix of Dirichlet and Laplacian energies built from the cotangent Laplacian and the lumped mass matrix. Matched rows are fixed constraints — [preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
  - It reduces to one sparse linear system per bone, Q_UU w_U = −Q_UI w_I, solved by Cholesky.
  - Bones with zero boundary influence are skipped.
  - Negative weights are only slight (≥ −0.03). They are clamped to 0 and renormalised, so no QP solver is needed.
  - The authors say this combination gave the closest approximation to artist-painted weights.
- **Post-process and artist control.** A few Laplacian smoothing iterations on the unmatched set help in armpits and crotch. A user-painted mask can force regions into the unmatched set so they are inpainted rather than copied — for example, a collar that should not follow the jaw — [preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
- **Stated limitations** — [preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf):
  - It can fail to reconstruct corrective-bone weights.
  - It does not guarantee no interpenetration in extreme poses.
  - It assumes connected clothing, so disconnected pattern pieces and buttons are future work.
- **Code.** MIT-licensed Python using libigl and Polyscope bindings. The demo transfers from a sphere to a plane. A body-to-cloth FBX pipeline is marked "Coming soon". The README links a Blender add-on by Sent From Space — [GitHub rin-23/RobustSkinWeightsTransferCode](https://github.com/rin-23/RobustSkinWeightsTransferCode)
- **Blender add-on.** "Robust Weight Transfer" by Sent From Space is free. It lets the user specify areas to inpaint or where weights should be rejected. The article does not state the license or supported Blender version — [80.lv](https://80.lv/articles/grab-this-one-click-blender-tool-for-effortless-weight-transfers)
- **Maya.** An unofficial Maya port exists (yamahigashi/mayatransferinpaintweights) — [awesome.ecosyste.ms listing](https://awesome.ecosyste.ms/projects/github.com%2Fyamahigashi%2Fmayatransferinpaintweights)
- **Unreal.** UE5 exposes it as Transfer Method = "Inpaint Weights" in the Geometry Script "Transfer Bone Weights" node and in a Chaos Cloth Dataflow node (same underlying code). The docs describe it as much better on non-skin-tight clothing at slightly higher cost, with a weakness at big creases along stitches such as armpits — [Epic docs](https://dev.epicgames.com/documentation/unreal-engine/create-an-action-utility-for-transferring-skin-weights-in-unreal-engine)
- **Anecdotal UE 5.8 note.** "Relax" in Edit Skin Weights split clothing seams on MetaHuman pants. A reply suggested transferring with a small distance threshold so only coincident vertices match — [UE forum](https://forums.unrealengine.com/t/ue-5-8-edit-skin-weights-relax-causes-clothing-seams-to-split/2835787.md)

**Geodesic / voxel approaches**
- Geodesic Voxel Binding (Dionne & de Lasa 2013), which is Maya's geodesic voxel bind, voxelises the meshes and uses geodesic distance inside the volume. It avoids binding to geodesically far parts, such as a pants hem to the other leg. Abdrashitov et al. note it does not fix armpit or crotch problems and its quality depends on voxel resolution — [Abdrashitov et al. 2023](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
- Heat-map / bone-heat skinning can fail on non-manifold meshes, meshes with holes, or thin triangles. It works best on watertight, fairly uniform meshes — [Autodesk 3ds Max docs](https://help.autodesk.com/cloudhelp/2017/ENU/3DSMax/files/GUID-BA16729C-5F05-4362-9385-9474C591E9C5.htm)
- Blender's "Bone Heat Weighting: failed to find solution" also occurs on meshes with no non-manifold geometry. One paper attributes it to FEM issues — [Blender issue #45493](https://projects.blender.org/blender/blender/issues/45493); [arXiv 2406.00238](https://arxiv.org/html/2406.00238v2)
- **Voxel Heat Diffuse Skinning** (paid Blender add-on). These are vendor claims, not independent tests — [Superhive listing/FAQ](https://superhivemarket.com/products/voxel-heat-diffuse-skinning/faq):
  - It voxelises all sub-meshes into one solid "statue" and diffuses heat through it, so clothing and separate parts are handled in one pass.
  - The default resolution of 128 can give blocky weights on dense meshes.
  - The vendor calls the output a "good start point" that may need cleanup.
- No independent benchmark of voxel heat diffuse versus inpainting on garments was found.

**Learned auto-rigging**
- **UniRig** (VAST, 2025, arXiv 2504.12451) — [arXiv](https://arxiv.org/html/2504.12451); [GitHub](https://github.com/VAST-AI-Research/UniRig):
  - Predicts the skeleton autoregressively, then per-vertex skinning via bone-point cross-attention.
  - Also predicts spring-bone parameters. Its Figure 5 shows spring bones giving more natural hair and skirt motion.
- **Puppeteer** (2025, arXiv 2508.10898) infers skinning with attention that includes topology-aware joint attention, based on skeletal graph distance — [arXiv](https://arxiv.org/html/2508.10898v1)
- SPRig (Feb 2026) reports that UniRig and Puppeteer give strong static rigs but are non-temporal, causing frame-to-frame inconsistencies — [arXiv 2602.12740](https://arxiv.org/html/2602.12740v1)
- TailorRig (listed as submitted Nov 2026, not independently verified) targets garment failures in auto-rigs: skirts following an arm, or garment bones missing. It generates separate chains for named auxiliary categories such as "skirt" — [alphaxiv 2611.02902](https://alphaxiv.org/abs/2611.02902v2)
- Abdrashitov et al. argue that bind-to-skeleton methods (RigNet-type learned methods, bounded biharmonic weights on tet meshes) don't directly apply to garments. Weights computed independently of the body are likely to cause body/cloth interpenetration, and tet-meshing non-watertight cloth is often infeasible — [preprint](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)

**Character Creator (Reallusion)**
- "Transfer Skin Weights" only works for characters built with CC's own creation function. For non-standard characters, users transfer in Blender or ZBrush instead — [Reallusion forum](https://forum.reallusion.com/PrintTopic525434.aspx)
- A 2026 tracker report says it crashes CC 5.11 on shoes and clothing — [Reallusion tracker](https://www.reallusion.com/FeedBackTracker/Issue/Transfer-Skin-Weight-CRASHES-CC5-11_1)
- Skirt fixes reported by users and the manual — [Reallusion search results incl. forum 474913](https://forum.reallusion.com/PrintTopic474913.aspx):
  - Redo the transfer on a clean T-pose copy using the "Dress" preset.
  - The manual's stretching workaround is the Dress preset with "Lateral Partitioning" enabled.
  - A forum reply suggests about 3,000–4,000 faces for a skirt, saying higher density causes weighting problems.
- **"Keep Cloth Shape"** leaves skin weights unchanged. It is meant for loose clothes, or clothes with hard fixed parts such as shirt collars and rigid armour, and it can cause penetration — [CC4 manual](https://manual.reallusion.com/Character-Creator-4/Content/ENU/4.0/08_Cloth/Dressing_Characters_of_Different_Generations.htm)

### Inferences
- **Best automated default for generated garments:** inpainting transfer from the rigged body.
  - Use the flipped-normal pass for double-sided or layered cloth.
  - Mask collars, cuffs and hems into the "inpaint" set.
  - Finish with a few Laplacian smoothing iterations on the inpainted set.
  - It is roughly 100 lines with libigl or scipy, so it can be run headless in the asset pipeline.
- **Skirts and long coats:** even inpainting still averages two legs. It only avoids the hard split if the hem region is masked out and inpainted, giving a blend of both thighs and hips. Swing still needs dedicated bones (see the long-cloth section).
- **Disconnected pieces** (separate sleeves, buttons, belts, plates) break the connectivity assumption. They should be handled per connected component: either rigid to one bone, or inpainted per island with its own matched set.

### Gaps
- No independent benchmark comparing inpainting, voxel heat diffuse, geodesic voxel bind and UniRig on a garment set.
- The Sent From Space Blender add-on's license and Blender version were not confirmed. Neither was whether it implements the Abdrashitov method exactly.
- Meshy and Tripo auto-rig quality on clothed or armoured meshes: no documentation found within the tool budget.
- MagicArticulate and RigNet garment results were not specifically checked.

## Rigid pieces: how games handle plate armour, pauldrons, helmets and greaves

### Takeaway
Standard practice is to keep hard pieces rigid: 100% to one bone, or attached as an unskinned accessory or prop. The parts that must flex across a joint get one of four treatments:
- segmentation into per-bone plates;
- rigid plates sewn onto a flexible fabric underlayer;
- helper or driven bones, especially for pauldrons, which should not ride fully with the upper arm;
- design restrictions on range of motion.

Body-weight transfer onto metal makes it "stretch like skin". BG3's own art director says technical animators vetoed armour designs that were too extravagant.

### Cited Findings
- **Character Creator:** items with no skinning are treated as rigid "Accessory", and items that need skinning are treated as "Cloth" — [Reallusion wiki: CC Clothing Rigging Guidelines](https://wiki.reallusion.com/Content_Dev:CC_Clothing_Rigging_Guidelines) (via search summary; the page timed out on fetch)
- The CC4 manual attaches accessories "without skin weights" for rigid props. A prop can be converted to a skinned accessory and then weight-transferred, but the manual warns the automatic transfer may need manual fixing — [CC4 manual](https://manual.reallusion.com/character-creator-4/content/enu/4.1/09-AccuRIG/Creating-Character-with-Accessories.htm)
- **AccuRIG armour tutorial** — [80.lv](https://80.lv/articles/how-to-auto-rig-cyborgs-with-character-creator-accurig/):
  - Splits armour into three categories: rigid, mixed, and fully rigid systems.
  - Rigid pieces are attached to bones via "Attach", and each piece is imported separately.
  - The helmet is imported as a prop.
  - A one-piece breastplate means the upper spine is not animated and arms do not rise past 180°.
  - Shoulder pads use bones for their upper section.
  - Futuristic armour often uses "rigid parts that are sewn onto flexible parts".
  - Hydraulic tubes are faked by binding polygon ends to hips and chest so they appear to slide.
- **Pauldron failure mode:** a pauldron bound rigidly to the upper arm sinks when the arm rotates and exposes the shoulder top. The suggested fix is to skin it in the raised pose or add a covering piece — [Polycount](https://polycount.com/discussion/comment/610586/)
- **Dedicated armour bones** are added for precise control and to prevent interpenetration, and are linked into the hierarchy — [Polycount](https://polycount.com/discussion/comment/2480569). Procedural/helper bones are also used for armour and capes — [Polycount](https://polycount.com/discussion/comment/611018)
- **Sliding pauldron in Blender:** a control bone follows the IK arm, with a driver mapping its Z position. X and Y drivers would tighten it further — [Blender Artists](https://blenderartists.org/t/help-with-a-pauldron-rig/1546417)
- **Modders on metal armour:** copying body weights onto metal makes it stretch like skin, so rigidity needs hand-painting or limiting the transfer to selected bones — [Nexus Mods forum](https://forums.nexusmods.com/topic/5827987-rigging-brand-new-armours-in-outfit-studio-%C3%A2%E2%82%AC%E2%80%9C-help)
- Belts, vambraces and groin guards usually need extra bones beyond the base skeleton — [Packt](https://subscription.packtpub.com/book/game_development/9781783984886/6/ch06lvl1sec41/perfecting-the-armature-to-also-function-as-a-rig-for-the-armor)
- **BG3 / Larian:**
  - Armour designs were discarded when technical animators vetoed them as too wild or extravagant. Long flowing fabric, oversized shoulders and elaborate headgear are noted as hard to animate and liable to interfere with other assets — [PC Gamer](https://pcgamer.com/larians-art-director-on-the-outfits-of-baldurs-gate-3-and-why-making-them-fit-matters-but-the-main-thing-is-looking-cool); [mein-mmo](https://mein-mmo.de/en/art-director-of-baldurs-gate-3-explains-players-want-to-look-cool-and-not-realistic,1087391)
  - An armour pipeline owner ensured equipment "worked systemically" and followed technical guidelines — [Gnomon event](https://www.gnomon.edu/news-and-events/events/character-creation-in-baldur-s-gate-3-with-larian-studios/)
- **Collars** in production are usually rigid and rigged with extra corrective bones. With inpainting, a mask stops them inheriting jaw weights — [Abdrashitov et al. 2023](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
- Roblox had to choose between letting rigid parts deform and accepting clipping, and needed armour that spans multiple bones — [Roblox DevForum](https://devforum.roblox.com/t/skinned-meshparts-are-live/831011?page=11)

### Inferences
- **Automatable rule set for generated armour:**
  1. Split the mesh into connected components.
  2. For each rigid component, compute which bone dominates from the transferred body weights (area-weighted argmax). Bind 100% to that bone, or to a dedicated helper bone parented to it.
  3. Treat components that straddle a joint by bone-weight entropy (for example, couters or poleyns spanning a knee or elbow) in one of two ways: split them into per-bone plates, or bind the plate rigidly and let only a thin fabric or leather band blend.
  4. For pauldrons, use a helper bone whose rotation is a partial blend, roughly 30–60%, between the clavicle/shoulder and the upper arm. This can be done with a copy-rotation influence or a Godot BoneConstraint / SkeletonModifier.
- These blend percentages and the entropy criterion are my own heuristics. They are not sourced.
- Reducing range of motion (as with the AccuRIG breastplate) is a legitimate design lever. BG3 explicitly used design restriction rather than rig heroics.

### Gaps
- No primary GDC or tech-art source on BG3's actual armour skinning: bone counts, helper bones, or whether plates are rigid. The Substance magazine interview with Larian's tech art director was not fetched.
- MetaHuman armour conventions (Epic's outfit/clothing asset rules) were not covered beyond the Inpaint Weights tool.

## Long cloth (skirts, tabards, coat tails): leg-split weights vs spring bones vs runtime cloth

### Takeaway
Leg-split weights alone look right only in neutral stances; the skirt shifts as each leg moves forward. The real-time middle ground is a skirt bone chain driven by leg rotation and/or simulated as spring bones with thigh colliders. Full cloth sim (PBD) is the most believable and the most expensive. In Godot, the built-in SpringBoneSimulator3D (4.4+) is viable for tabards and coat tails. For skirts, users report it lacks constraints.

### Cited Findings
- Leg-weighted skirts shift visibly with each stride. Workarounds — [Roblox DevForum](https://devforum.roblox.com/t/need-help-with-skirt-physics/1176390); [Blender Artists](https://blenderartists.org/t/make-skirt-rig-react-to-leg-movement/1563573):
  - leg-pose shape keys (a sculpted "left leg forward" shape);
  - hybrid weighting to both leg bones and skirt bones;
  - wiggle bones on the remaining skirt bones.
- In the SPCRJointDynamics mass-spring plugin for UE, a round skirt needs its bones connected in a loop, with horizontal constraints, to avoid tearing. It aims for overall appearance, not physical accuracy — [GitHub SPARK-inc/SPCRJointDynamicsUE4](https://github.com/SPARK-inc/SPCRJointDynamicsUE4)
- Position-based dynamics has been the method of choice for real-time cloth since Müller et al. 2007. Full physics is considered computationally prohibitive in many real-time uses — [arXiv 2603.27013](https://arxiv.org/html/2603.27013v1); [arXiv 2404.16896 (neural loose-fitting clothing)](https://arxiv.org/html/2404.16896v1)
- Spring bones are described as simulated handles adding secondary motion to rigid skinning in real time — [Spring Decomposed Skinning preprint](https://bartuakyurek.github.io/publications/SDS/Spring_Decomposed_Skinning_Preprint.pdf)
- UniRig auto-predicts spring-bone parameters. Its paper shows more natural skirt and hair motion with them — [UniRig arXiv](https://arxiv.org/html/2504.12451)
- **Godot SpringBoneSimulator3D** — [Godot 4.4 docs](https://docs.godotengine.org/en/4.4/classes/class_springbonesimulator3d.html):
  - A modifier for "wiggling hair, cloth, and tails".
  - Collision shapes must be children of the simulator node.
  - Collisions are resolved in list order and can be set per chain.
  - Scaled skeletons or bones break it.
- A Godot forum user says spring-bone collision is meant for colliders on the same skeleton — [Godot forum](https://forum.godotengine.org/t/springbonecollision-and-its-limitations/139431)
- A third-party "Bone Cloth" add-on's listing quotes a user who failed to get a skirt working with SpringBoneSimulator3D "because of the lack of constraints". The add-on adds sphere, capsule and plane colliders. This is a vendor page — [Godot Asset Store](https://store.godotengine.org/asset/pulppixel/bone-cloth/)

### Inferences
- **Automation recipe for a skirt, tabard or coat tail:**
  1. Generate N vertical chains around the hem: 6–12 for a skirt, 1–2 for a tabard front and back. Root each at the pelvis.
  2. Weight the cloth to the chains by inpainting, with chain joints as the only free bones, or by distance along the chain plus angular falloff between chains.
  3. Blend the top ring into pelvis and thigh weights.
  4. Drive the chain roots partially from thigh rotation, via a constraint or modifier, and add spring simulation with thigh capsule colliders.
  - This is my synthesis of the cited practices, not a sourced pipeline.
- **Robes with front slits** (tabards) are far easier than closed skirts. Each panel is an independent chain and there is no loop constraint.

### Gaps
- No studio source on how many skirt bones shipped games use, or on Godot SoftBody3D cost for garments.

## Smoothing, post-processing, candy-wrapping and automated artefact checks

### Takeaway
Tearing and stretching after transfer come from adjacent vertices bound to different bone sets with no falloff (armpits, crotch, seams). Fix them with Laplacian smoothing restricted to the inpainted or low-confidence set, weld-aware so that split seams get identical weights. Candy-wrapping is an LBS twist artefact. Fix it with twist and helper bones (virtual bones that approximate a non-linear blend) or with dual-quaternion skinning (which bulges on bends). Automated checks should sweep a range-of-motion clip and measure body-garment penetration with a volume or inside-outside test, not just nearest-vertex distance.

### Cited Findings
- Laplacian smoothing of the inpainted set especially helps armpits and crotch. Weights are clamped at ≥0 and renormalised — [Abdrashitov et al. 2023](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)
- Unconstrained smoothing ("Relax") in UE 5.8 split clothing seams on MetaHuman pants — [UE forum](https://forums.unrealengine.com/t/ue-5-8-edit-skin-weights-relax-causes-clothing-seams-to-split/2835787.md)
- The candy-wrapper artefact occurs when joints twist by a large rotation under LBS. Dual quaternion skinning eliminates it but introduces bulging on bends — [Disney Research, Optimized Centers of Rotation](https://la.disneyresearch.com/wp-content/uploads/Real-time-Skeletal-Skinning-with-Optimized-Centers-of-Rotation-Paper.pdf); [Autodesk Maya smooth skinning methods](https://help.autodesk.com/cloudhelp/ENU/MayaCRE-CharacterAnimation/files/GUID-630C335C-B63E-4F2E-A4A4-AEA1DD00B0D6.htm)
- Maya can blend DQS and LBS per vertex, at the cost of reintroducing some twist shrinkage. 3ds Max lets DQS be painted only where needed — [Autodesk Maya](https://help.autodesk.com/cloudhelp/ENU/MayaCRE-CharacterAnimation/files/GUID-630C335C-B63E-4F2E-A4A4-AEA1DD00B0D6.htm); [3ds Max 2016 What's New](https://help.autodesk.com/cloudhelp/2016/ENU/3DSMax/files/GUID-1D319823-5D8E-4C84-AE9C-D7DCDD07317D.htm)
- Kavan et al. 2009 add "virtual bones" at critical joints so that LBS approximates non-linear skinning. It converges to artefact-free results as virtual bones increase, which makes it the theoretical basis of game twist and helper joints — [Kavan 2009](https://users.cs.utah.edu/~ladislav/kavan09automatic/kavan09automatic.pdf)
- Kavan's 2012 elasticity-inspired deformer splits swing and twist to avoid both the candy-wrapper and the DQS bulge — [Kavan 2012](https://www-old.cs.utah.edu/~ladislav/kavan12elasticity/kavan12elasticity.pdf)
- **Automated penetration testing:** a Nov 2026 arXiv paper on real-time self-penetration repair found that nearest-vertex surface scans misreport depth in creases. Its independent solid-volume test (no vertex normals), run over 288,000 clip frames, found far fewer deep penetrations than the surface scan: 97 hand frames above 20 mm by scan versus none above 9.3 mm by the solid test — [arXiv 2611.09693](https://arxiv.org/pdf/2611.09693) (recent and not independently verified)
- Industry clothing QA is mostly pose and animation based:
  - Roblox has creators pose the armature through test poses — [Roblox test poses](https://create.roblox.com/docs/art/accessories/creating/test-poses.md)
  - Ready Player Me has creators retarget Mixamo animations onto outfits — [RPM docs](https://docs.readyplayer.me/ready-player-me/~/changes/vTOZnVwWwImk1VIbinB6/customizing-guides/create-custom-outfits/skinning-and-testing)

### Inferences
- **Headless check pipeline:** pose the skeleton through a fixed range-of-motion clip (arm raise, squat, high kick, twist, run cycle). For each frame, compute:
  1. **Penetration:** garment vertices inside the body, using a winding-number or SDF inside test rather than the nearest-vertex normal sign.
  2. **Edge stretch:** posed edge length divided by rest length. Flag edges above about 1.3 or below about 0.7; these are tearing and candy-wrap indicators.
  3. **Rigid-piece distortion:** for components tagged rigid, the max deviation from a best-fit rigid transform. It should be about 0.
  4. **Seam check:** weld-group weight variance. It should be 0.
  - The thresholds are my own suggestions, not sourced.
- Since engine-side DQS is not uniformly available (Godot 4 skinning is LBS as far as I know; not verified here), twist and helper bones in the skeleton are the portable fix for candy-wrapping.

### Gaps
- No public tech-art tool was found that does automated range-of-motion skinning QA end to end. Studios likely have internal ones, but nothing citable was found.
- Godot 4's skinning mode (LBS only versus DQS support) was not verified within the search budget.

## Handling inner layers hidden by outer layers (occluded faces and masking)

### Takeaway
Production systems avoid clipping and waste by removing or masking body and inner-layer faces that sit under an outer garment, rather than relying on weights to keep layers apart:
- Unreal Mutable removes hidden parts, via UV-mask clip nodes and RemoveMesh nodes.
- MetaHuman guidance favours per-outfit body masks over deleting faces.
- Character Creator offers Auto Hide Mesh, Hide Inner Mesh and Hide Body Mesh.

On the weighting side, Abdrashitov's flipped-normal pass rescues inner fabric layers that would otherwise fail the normal test.

### Cited Findings
- Mutable "removes hidden parts to maximize performance and avoid z-fighting" — [Epic Mutable overview](https://dev.epicgames.com/documentation/unreal-engine/mutable-overview-in-unreal-engine?lang=en-US)
- A community tutorial covers removing unseen mesh parts in Mutable — [UE forum tutorial](https://forums.unrealengine.com/t/tutorial-mutable-remove-unseen-mesh-parts/2135684)
- **Clip with UV Mask** removes base-mesh faces, such as skin under clothes. Removing vertices that support a groom breaks the groom — [UE forum](https://forums.unrealengine.com/t/mutable-groom-and-clip-with-mask/2701527)
- MetaHuman advice is to "hide the body with a mask, do not delete faces per outfit" — [UE forum](https://forums.unrealengine.com/t/metahumans-body-mesh-depeding-on-clothes/1661087.md)
- A UE 5.8 report: a fully black mask flagged every triangle, so the hidden body still appeared. The workaround was a small white patch in the mask — [UE forum](https://forums.unrealengine.com/t/fully-hidden-metahuman-body-becomes-visible-after-assembly/2833124)
- A bug report covers RemoveMeshNode driven by DataTables failing for anti-clipping — [UE-307601](https://issues.unrealengine.com/issue/UE-307601)
- Mutable can remove sim-mesh parts not associated with any render mesh — [UE forum](https://forums.unrealengine.com/t/mutable-destroys-cloth-simulation-mesh-on-lod2/2713924)
- A Fab "Dynamic Mesh Occluder" removes skeletal-mesh triangles covered by clothing (third-party, unverified) — [Fab](https://www.fab.com/listings/74734a8d-f8d3-4474-810b-f4577cdb769b)
- CC4 lists Hide Mesh (Auto Hide Mesh, Hide Inner Mesh, Hide Body Mesh), Conform, Transfer Skin Weight and manual mesh edits as penetration fixes — [CC4 manual](https://manual.reallusion.com/Character-Creator-4/Content/ENU/4.0/08_Cloth/Dressing_Characters_of_Different_Generations.htm)
- Users ask for CC4 to Unreal "Delete Hidden Faces" on export — [Reallusion discussions](https://discussions.reallusion.com/t/cc4-unreal-delete-hidden-faces/12712)
- Roblox users report layered clothing not deleting hidden faces — [Roblox DevForum](https://devforum.roblox.com/t/layered-clothing-not-deleting-hidden-faces/3349681)
- Inner fabric layers (normals facing the body) fail the normal test. A second matching pass with flipped normals recovers them — [Abdrashitov et al. 2023](https://www.dgp.toronto.edu/~rinat/projects/RobustSkinWeightsTransfer/preprint.pdf)

### Inferences
- **Automatable occlusion step:** for each layer pair (body to layer 1, layer 1 to layer 2), cast rays outward along each inner-layer face normal, or test against the outer layer's offset volume, across the range-of-motion poses. Mark faces that stay covered in every pose, then either:
  - write them to a per-outfit mask (texture or vertex-group bitmask; preferred so swaps stay cheap), or
  - delete them at bake time.
- Covered "in all poses" matters: a face hidden in T-pose may show during a high kick.
- This mirrors Mutable's UV-mask approach and is my own synthesis.

### Gaps
- Exact documentation of Mutable RemoveMesh and Clip node settings, and of CC's Hide Inner Mesh algorithm (ray-cast versus distance), was not retrieved.
- Roblox's hidden-surface-removal feature for layered clothing was not confirmed from Roblox's own docs. The automatic skinning page fetched does not mention it.
