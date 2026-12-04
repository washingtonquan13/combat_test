# Fog of war and line-of-sight visibility: techniques and open-source implementations (Unity, Unreal, Godot)

## Techniques: grid/texture reveal, polar/shadow LOS, visibility polygons, rooms/portals, per-object hiding, authored blockers. How does each handle wall edges, wall tops, bleed, doors, multi-level?

### Takeaway
The most common open-source pattern is a low-resolution grid (often 128x128 over the map) filled on the CPU by Bresenham line walks against a baked heightmap, then blurred and blended over time. Precomputed per-cell polar "distance to obstacle" maps (FOVMapping) and 2D visibility polygons from wall segments (Red Blob) are the other two well-documented options. Bleed through thin walls is the main recurring artifact. Fixes are a block offset, sharper upscaling, or a resolution high enough for the walls. Doors and multi-level are almost never addressed in public sources.

### Cited Findings
**Grid + heightmap + Bresenham LOS (Tasharen Fog of War, the ancestor of many Unity systems)**
- Verified from source code: `Assets/Plugins/Fog of War/FoW/FOWSystem.cs` in insominx/TasharenFogOfWar (MIT; originally Tasharen Entertainment, Michael Lyashenko, 2012-2015). Defaults: `worldSize = 256`, `textureSize = 128`, `updateFrequency = 0.25f`, `textureBlendTime = 1f`, `blurIterations = 2`, `heightRange = (0,10)`, `raycastRadius = 1f` (a SphereCast, or a line ray when 0), `margin = 0.4f` ("height variance" for LOS) — [FOWSystem.cs (GitHub)](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOWSystem.cs)
- `CreateGrid()` bakes the heightmap once. Each texel casts a ray or SphereCast down from the top of the height range, and the hit height is quantised to an int 0-255 in `int[,] mHeights`. The comment says "integer checks are significantly faster" — [FOWSystem.cs](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOWSystem.cs)
- `IsVisible(sx,sy,fx,fy,...)` is a Bresenham walk from the revealer cell to the target cell. At each step it compares the stored height with the height on a straight line between the target's height and the eye's height: `if (mHeights[sx, sy] > Mathf.Lerp(fh, sh, lerpFactor) + variance) return false;`. In this fork a facing/`fovCosine` cone test is also added. `LOSChecks` enum: None / OnlyOnce / EveryUpdate — [FOWSystem.cs](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOWSystem.cs)
- All LOS and blur run on a worker `Thread`. The README says visibility updates twice a second and "all the line of sight checking and logic happens on a separate thread" — [insominx/TasharenFogOfWar README](https://github.com/insominx/TasharenFogOfWar)
- So in this model a wall is "tall terrain". Wall tops are just high texels. Bleed is controlled by `margin`, texture resolution and blur. Multi-level is not supported, because there is one height per texel (inference from the data structure, see Inferences).

**Grid with authored mask + roguelike FOV (libfov)**
- xiangaodielian/fogofwar (Unity 5) takes a byte mask passed to `fow.InitMap()` that must match the Projector cookie size. Its FOV is ported from the C library libfov (`fov.cs`, `FOV_SHAPE_CIRCLE_PRECALCULATE`). Red channel = current visibility, green = previous, interpolated over time. It updates every 0.5 s in `FixedUpdate()` in `Fow.cs`. Units can't see through trees or to higher elevations — [xiangaodielian/fogofwar](https://github.com/xiangaodielian/fogofwar)

**Roguelike grid FOV: symmetric shadowcasting**
- Albert Ford's symmetric shadowcasting gives symmetry (A sees B iff B sees A for floors), expansive walls, expanding pillar shadows, no blind corners, and no artifacts. It uses exact rational slopes, walls are modelled as diamonds and floors as centre points, and it matches Bresenham LOS. Python, CC0 — [Albert Ford, Symmetric Shadowcasting](https://www.albertford.com/shadowcasting/)
- Walls are revealed if their diamond overlaps the visible sector, so wall faces inside a convex room are always lit ("expansive walls"). This is the grid answer to "how do wall edges show" — [Albert Ford](https://www.albertford.com/shadowcasting/)

**2D visibility polygon from wall segments**
- Red Blob Games: sweep a ray 360 degrees over wall-segment endpoints sorted by angle, keep the nearest wall in each interval, and emit triangles. Their union is the visibility polygon. For fog of war, intersect it with a circle, gradient or cone. It runs once per light for light maps. The author calls the implementation "mediocre" (robustness, empty triangles), notes hard shadows, and says CGAL measured the Bungiu et al. algorithm as 50x faster than the rotational sweep — [Red Blob Games, 2D Visibility](https://www.redblobgames.com/articles/visibility/)
- Ports listed: Haxe original (Apache v2), JS, C#, Java, Python, **GDScript (Alex Hall, Godot)**, C++ (Thash), and CGAL's C++ rotational sweep — [Red Blob Games](https://www.redblobgames.com/articles/visibility/)
- The page lists GPU alternatives: subtractive shadow quads, lower-resolution light bitmaps, and 1D shadow maps — [Red Blob Games](https://www.redblobgames.com/articles/visibility/)

**Precomputed polar "FOV map" (shadow-map-like, baked)**
- FOVMapping (StupaSoft, Unity, free on the Asset Store). For each grid cell, raycast down to find the ground, raise by `eyeHeight`, and cast `directionsPerSquare` rays out to `samplingRange`. Store the hit distance / range in an RGBA Texture2DArray, 4 directions per texel per layer (90 layers = 360 directions at 1 degree). At runtime a fragment shader loops over agents, picks the direction texel at the agent's cell, and compares distances — [FOVMapping 1 write-up](https://objectorientedlife.github.io/personalprojects/FOVMapping1); repo [StupaSoft/FOVMapping](https://github.com/StupaSoft/FOVMapping)
- Fixes in part 2:
  - Linear interpolation between neighbouring directions (`interpolationFactor`) against coarse edges.
  - `_BlockOffset` (0.5) pushes the fog boundary behind obstacle faces to stop flicker of fog on vertical surfaces. This is a wall-face bleed fix.
  - Gaussian blur (`sigma`, `blurIterationCount`).
  - Steep-slope multisampling (`samplesPerDirection`, `samplingAngle`, `blockingSurfaceAngleThreshold`, `blockedRayAngleThreshold`) with edge binary search (`binarySearchCount`).
  — [FOVMapping 2](https://objectorientedlife.github.io/personalprojects/FOVMapping2)
- Dynamic obstacles are not addressed, since the map is baked. Multi-level is not covered — [FOVMapping 2](https://objectorientedlife.github.io/personalprojects/FOVMapping2)
- The author contrasts it with CPU methods: shadowcasting fell to 1-2 FPS with 10 units at 50 m, and raycasting needed about 900 raycasts for 30 units — [FOVMapping 1](https://objectorientedlife.github.io/personalprojects/FOVMapping1)

**Runtime GPU shadow-map view cones**
- unitycoder/unity-hdrp-gpu-view-cone: view cones / FOV / sight cones with custom shadow mapping in HDRP (Unity 2020.3, HDRP 10.4). Seen in search results only; code not reviewed — [unitycoder/unity-hdrp-gpu-view-cone](https://github.com/unitycoder/unity-hdrp-gpu-view-cone)

**Height levels + authored blockers (Unreal)**
- ufna/VaFogOfWar (UE4, MIT, archived 1 Nov 2024) has three layers: current visibility, global "permanent from black" visibility, and terrain. It supports eight height levels ("river, lowground, highground, etc."), static and dynamic obstacles, "freeform fog blocking volumes" for painting terrain levels, initial levels from a heightmap, and circle/square radius strategies. It claims to be fast enough for mid-range mobile — [ufna/VaFogOfWar](https://github.com/ufna/VaFogOfWar)

**Room/zone/portal reveal and doors**
- No developer-confirmed technical write-up was found for the room-reveal systems in CRPGs (Pillars, Divinity, BG3, XCOM). Fan discussion confirms Pillars uses two-tier fog (black unexplored, dimmed explored) — [Obsidian forums](https://forums.obsidian.net/topic/91212-can-we-discuss-fog-of-war)

**XCOM / XCOM 2**
- No Firaxis tech notes were found. A UE4 indie devlog says XCOM 2 fog covers non-visible areas while the map shape stays readable, and aims for that look — [minmax devlog](https://minmax.itch.io/operators/devlog/222177/rendering-grid-based-fog-of-war-in-unreal-engine-4-part-1). Shardpunk devs describe an XCOM-inspired per-tile FOV via 360-degree raycasts with hidden tiles darkened — [bryqu devlog](https://bryqu.itch.io/shardpunk/devlog/56202/fog-of-war) (search snippet; not fetched)

### Inferences
- Tasharen-style heightmap LOS gives "wall tops visible, behind-wall hidden" for free, because a wall is a tall texel. It can't represent overhangs, bridges, or upper floors: one height per texel means one level per XZ column.
- In a single-heightmap grid, doors have to be either dynamic obstacles (write their texels' height when closed) or authored blockers. VaFogOfWar's dynamic obstacles and blocking volumes are the closest public example.
- For a multi-floor bunker, the usual workaround (not confirmed in any source here) is one grid or heightmap per floor or zone, picked by the viewer's level. VaFogOfWar's eight discrete height levels is a related idea.
- Bleed is a resolution vs. wall thickness problem. Blur or bilinear filtering of a cell texture crosses walls thinner than about 2 texels (minmax warns of exactly this), and an offset behind the blocker (FOVMapping `_BlockOffset`) is the known fix.

### Gaps
- No primary source for XCOM/XCOM 2, StarCraft 2 or Company of Heroes fog implementation. CoH2's "True Sight" (buildings, trees and vehicles block sight) is only documented in press coverage. SC2's SIGGRAPH 2008 course didn't surface fog content.
- No Aron Granberg fog-of-war tutorial was found.
- No public, documented room/portal-based reveal implementation (BG3/DOS/Pillars style) was found.
- No source addresses doors explicitly, beyond VaFogOfWar's "dynamic obstacles".

## How do they render: world-space texture in surface shaders, screen-space post-process from depth, projectors/decals, mesh overlays, hiding objects?

### Takeaway
All four rendering styles appear in open-source code. Tasharen's full-screen image effect reconstructs world position from depth and samples a world-space fog texture, so the fog covers walls and wall tops correctly. Projectors and decals (Unity Projector, UE map-wide decal) are the simplest. Per-material shaders (Tasharen's "Diffuse (FoW)", "Terrain (FoW)") are the alternative. Units are hidden by sampling the same grid on the CPU and toggling renderers.

### Cited Findings
- **Screen-space post-process (verified code):** Tasharen `FOW.shader` ("Image Effects/Fog of War") reads `_CameraDepthTexture` and reconstructs world position with `_InverseMVP` (`CamToWorld`). It clamps below sea level with a ray-plane intersection, maps `pos.xz` to fog UV, lerps two fog textures by a blend factor (`_FogTex0`, `_FogTex1`, `_Params.w`), and then: `lerp(lerp(original*_Unexplored, original*_Explored, fog.g), original, fog.r)`. Red = visible now, green = explored — [FOW.shader](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOW.shader); driven by `FOWImageEffect.cs`
- **Per-material shaders:** the same repo ships `Examples/2. Custom Shaders/Diffuse (FoW).shader`, `Cutout (FoW).shader`, `Terrain (FoW).shader`, plus minimap shaders (`Minimap Heightmap.shader`, `Minimap Stylized FoW.shader`) — [repo tree](https://github.com/insominx/TasharenFogOfWar)
- **Hiding objects:** `FOWRenderers.cs` — "Adding a Fog of War Renderer to any game object will hide that object's renderers if they are not visible". It calls `FOWSystem.IsVisible(mTrans.position)` and sets `ren.enabled` — [FOWRenderers.cs](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOWRenderers.cs)
- **Projector:** xiangaodielian/fogofwar uses an orthographic Unity Projector covering the map with a modified "ProjectorMultiply" shader ("ShadowProjector" material) — [xiangaodielian/fogofwar](https://github.com/xiangaodielian/fogofwar)
- **Projector replaced by depth-based projection:** FOVMapping found the built-in `Projector` adds draw calls and fails on instanced terrain. It switched to a depth-based "parallax projector" that reconstructs world position from `_CameraDepthTexture` in one draw call, which roughly halves draw calls on average. Enemy hiding reads the FOV texture back via a compute shader: about 1550 FPS at 64 enemies vs about 482 FPS with `ReadPixels` — [FOVMapping 2](https://objectorientedlife.github.io/personalprojects/FOVMapping2)
- **Decal (Unreal):**
  - One pixel per tile in a canvas render target, cleared and redrawn on visibility change, then projected with one map-wide decal ("roughly one extra draw call").
  - World position is normalised over the level extent, with a half-tile offset.
  - Bilinear filtering is used as the blur, with a warning that it bleeds through thin walls.
  - A second render target accumulates the first at a low delta-time alpha to fade.
  — [minmax devlog](https://minmax.itch.io/operators/devlog/222177/rendering-grid-based-fog-of-war-in-unreal-engine-4-part-1)
- **Mesh overlay:** MangoFog (Tasharen-derived, MIT) renders through a MeshRenderer, a SpriteRenderer, or "directly to the GPU". It runs on its own thread, and an experimental chunk mode shows seams at chunk borders when blur is on — [mkwozniak/mangofogunity](https://github.com/mkwozniak/mangofogunity)
- **Depth reconstruction references:** Unity URP's `ComputeWorldSpacePosition` from UV + depth and the inverse view-projection — [Unity URP docs](https://docs.unity3d.com/Packages/com.unity.render-pipelines.universal@7.7/manual/writing-shaders-urp-reconstruct-world-position.html); MJP's frustum-ray method — [MJP](https://therealmjp.github.io/posts/reconstructing-position-from-depth)
- **Godot building block:** a SubViewport rendered to a ViewportTexture and assigned to a material — [Godot docs: Using a SubViewport as a texture](https://docs.godotengine.org/en/stable/tutorials/shaders/using_viewport_as_texture.html)
- **Upscaling for crisp edges (League of Legends, Riot):** 128x128 visibility grid, Gaussian blurred. Going to 256x256 was rejected ("a quadrupled CPU cost"). Instead the grid is upscaled to 512x512 with an hqx-style 2x2-neighbourhood scheme (16 patterns, 4x4 blocks with grey AA pixels), then blurred, because designers wanted a narrow, well-defined edge. The visible multiplier was also fixed from about 0.9 to 1.0 — [Riot Games, "The Story of Fog and War"](https://www.riotgames.com/en/news/story-fog-and-war)

### Inferences
- A depth-reconstructing post-process (Tasharen `FOW.shader`) or a per-material world-UV sample is what makes fog fall on wall faces and wall tops at their real XZ. A flat decal or mesh plane at ground height will misplace fog on tall geometry seen at an isometric angle.
- In Godot 4 the closest equivalents are:
  - A full-screen quad spatial shader reading `hint_depth_texture` and reconstructing world position with `INV_VIEW_MATRIX` / `INV_PROJECTION_MATRIX`.
  - A global shader uniform texture sampled in surface shaders.
  These are not confirmed by any Godot fog source found.
- Two-texture blending (Tasharen `_FogTex0/1`, xiangaodielian red/green) lets the CPU update at 2-4 Hz while the visuals stay smooth.

### Gaps
- No open-source 3D Godot fog-of-war addon was found. The Godot forum addon (flunch1314, itch.io) is 2D, with no repository given — [Godot forum](https://forum.godotengine.org/t/godot-fog-of-war/142855). The Godot asset library has a 2D "Visibility Polygon" asset (asset 5331), not reviewed — [asset library](https://godotengine.org/asset-library/asset/5331).
- No talk or source found on stencil-based or mesh-based visibility-polygon rendering in 3D isometric CRPGs.

## Notable open-source implementations (URLs, files, status)

### Takeaway
The Tasharen code is the most informative to read: three scripts, plus the shader and the hiding component. FOVMapping is the best documented GPU and baked approach. VaFogOfWar is the main Unreal option and is archived.

### Cited Findings
- **insominx/TasharenFogOfWar** (Unity, MIT): `FOWSystem.cs`, `FOWRevealer.cs`, `FOWRenderers.cs`, `FOWImageEffect.cs`, `FOW.shader`, plus example FoW surface and minimap shaders — [repo](https://github.com/insominx/TasharenFogOfWar)
- **mkwozniak/mangofogunity** (Unity 2018+ / URP, MIT, Tasharen blur + LOS): `MangoFogInstance`, `MangoFogUnit` (Radius or LOS revealer), `FOWRender` shader. Supports save/load and experimental chunks. "Not meant or optimized for mobile" — [repo](https://github.com/mkwozniak/mangofogunity)
- **StupaSoft/FOVMapping** (Unity): `FOVAgent` (`sightRange` 50, `sightAngle` 240), `FOVManager`, `_FOVMap` texture array — [repo](https://github.com/StupaSoft/FOVMapping), [write-up 1](https://objectorientedlife.github.io/personalprojects/FOVMapping1), [write-up 2](https://objectorientedlife.github.io/personalprojects/FOVMapping2)
- **xiangaodielian/fogofwar** (Unity 5; libfov port; Projector; free with source) — [repo](https://github.com/xiangaodielian/fogofwar)
- **Flavelius/SimpleFogOfWar** (Unity; terrain occlusion; permanent reveal; save/load alpha) — [repo](https://github.com/Flavelius/SimpleFogOfWar) (search snippet only)
- **unitycoder/unity-hdrp-gpu-view-cone** (Unity HDRP; shadow-map view cones) — [repo](https://github.com/unitycoder/unity-hdrp-gpu-view-cone) (snippet only)
- **aillieo/UnityLOS2D** (physics-raycast 2D LOS with enter/exit events) — [repo](https://github.com/aillieo/UnityLOS2D) (snippet only)
- **ufna/VaFogOfWar** (UE4, MIT, archived 2024-11-01) — [repo](https://github.com/ufna/VaFogOfWar)
- **Fuzzfas/TopDownFOW** (UE5 C++, top-down RTS/ARPG) — [repo](https://github.com/Fuzzfas/TopDownFOW) (snippet only)
- **islamhaqq/isvulfesfogofwarue5** (UE5.2; sight radius, "terra incognita"; no multiplayer yet) — [ecosyste.ms listing](https://awesome.ecosyste.ms/projects/github.com%2Fislamhaqq%2Fisvulfesfogofwarue5) (snippet only)
- **herocrab/StrideFogOfWarPlus** (Stride engine) — [repo](https://github.com/herocrab/StrideFogOfWarPlus) (snippet only)
- **Red Blob Games 2D Visibility** (with a GDScript port) and **Albert Ford symmetric shadowcasting** (Python, CC0) — [Red Blob](https://www.redblobgames.com/articles/visibility/), [Albert Ford](https://www.albertford.com/shadowcasting/)
- Commercial, not open: Unreal "Layered Fog Of War", sepopel's GPU FOW compute shader, and Unity "AOS Fog of War" — [UE forum](https://forums.unrealengine.com/t/factorize-layered-fog-of-war/2424142), [sepopel](https://sepopel.github.io/), [Unity asset store](https://assetstore.unity.com/packages/vfx/shaders/fullscreen-camera-effects/aos-fog-of-war-249249)

### Inferences
- For Godot, porting Tasharen's `CreateGrid` + `IsVisible` (Bresenham over an int heightmap on a WorkerThreadPool task) plus its depth post-process shader is the lowest-risk route to a known-working design. This is inference; no Godot port was found.

### Gaps
- Licences and activity for snippet-only repos were not verified.

## Performance on low-end hardware

### Takeaway
The shipped and open designs keep visibility data tiny (128x128 in LoL and Tasharen), update it at a few Hz off the main thread, and make the per-frame GPU cost one texture lookup in one pass. Per-pixel agent loops (FOVMapping) and per-unit raycasting grow linearly with unit count.

### Cited Findings
- LoL: a 128x128 grid. Doubling resolution was refused for CPU cost, and the visual fix was moved to a cheap upscale + blur instead — [Riot](https://www.riotgames.com/en/news/story-fog-and-war)
- Tasharen: 128 texture over a 256 world, updates every 0.25 s, LOS + blur on a worker thread, integer heights for speed, and a GPU blend between two textures — [FOWSystem.cs](https://github.com/insominx/TasharenFogOfWar/blob/master/Assets/Plugins/Fog%20of%20War/FoW/FOWSystem.cs)
- xiangaodielian: 0.5 s update interval with temporal interpolation — [repo](https://github.com/xiangaodielian/fogofwar)
- VaFogOfWar claims mid-range mobile — [repo](https://github.com/ufna/VaFogOfWar). MangoFog says it is not optimised for mobile — [repo](https://github.com/mkwozniak/mangofogunity)
- FOVMapping:
  - CPU shadowcasting at 1-2 FPS (10 units, 50 m) and about 900 raycasts for 30 units.
  - Compute-shader readback stays near 1550 FPS at 64 enemies vs about 482 FPS with ReadPixels.
  - The depth projector halves draw calls.
  - No mobile benchmarks were given.
  — [FOVMapping 1](https://objectorientedlife.github.io/personalprojects/FOVMapping1), [FOVMapping 2](https://objectorientedlife.github.io/personalprojects/FOVMapping2)
- A UE map-wide decal costs roughly one extra draw call — [minmax devlog](https://minmax.itch.io/operators/devlog/222177/rendering-grid-based-fog-of-war-in-unreal-engine-4-part-1)
- Red Blob: the polygon sweep is CPU-bound, and CGAL measured a faster algorithm at 50x — [Red Blob](https://www.redblobgames.com/articles/visibility/)

### Inferences
- With a handful of party members, CPU grid LOS at 4 Hz on a thread is very cheap. The real cost on low-end GPUs is the full-screen depth-reconstruct pass plus blur. Blur can run on the tiny grid texture (CPU or a small GPU pass) rather than at screen resolution, as Tasharen and Riot do.

### Gaps
- No measured frame-time numbers on low-end GPUs for any of the open implementations were found.
