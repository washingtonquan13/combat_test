# Fog of war in Owlcat (Kingmaker, Wrath, Rogue Trader) and Obsidian Unity CRPGs (Pillars 1/2, Tyranny)

Scope note: about 20 tool calls. Several primary pages (Owlcat forum, Obsidian forums, Nexus, Kickstarter) returned 403 or had expired TLS certificates, so some Owlcat Update #47 text comes from search-engine extracts of that page and not a full read. Those claims are marked [extract]. Nothing here comes from a decompile I ran myself.

## 1. Owlcat (Pathfinder: Kingmaker, and by inference Wrath and Rogue Trader): how sight is blocked and how the fog is drawn

### Takeaway
Owlcat's own developer update describes Kingmaker's fog of war as **2D shadow volumes**. Level designers hand-place 2D edge geometry called `FogOfWarBlocker` in each scene. Each frame a shader stretches every blocker edge away from each character, and the resulting volumes are drawn into a world-projected texture, the "Fog Of War Shadow Map". That texture is applied to opaque geometry as a screen-space, post-process-like pass using the depth texture, and to transparent objects and water inside their own shaders. Sight is not raycast against the real 3D meshes: it is blocked by designer-authored 2D blockers.

### Cited Findings
- Kingmaker uses "a technology resembling shadow volumes, but in 2D". The 2D objects are called `FogOfWarBlocker`, a shader stretches each edge away from the character to form the shadow volume, and "level designers adjust the 2D geometry of a FogOfWarBlocker directly in the scene" [extract]. — [Owlcat, "Blood, fog, lighting and shadows" (Kingmaker Update #47)](https://kingmaker.owlcat.games/news/183.html); same post on [Kickstarter](https://www.kickstarter.com/projects/owlcatgames/pathfinder-kingmaker/posts/2077236) and the [Owlcat forum](https://forum.owlcat.games/t/update-47-blood-fog-lighting-and-shadows/12947)
- Each frame, before the depth texture is rendered, the shadow volumes of all characters are drawn to a separate texture, the "Fog Of War Shadow Map". This map "is projected onto the whole game location, that's why it doesn't depend on the camera position", and the same map can be reused to render the local map [extract]. — [Owlcat Update #47](https://kingmaker.owlcat.games/news/183.html)
- Rendering: "For opaque geometry we use depth textures and project the FOW to screen space after rendering all the opaque geometry. This is like a post-process. For transparent geometry and water, we can't use the depth texture, which is why we use the FOW right during the rendering of each of these objects" [extract]. — [Owlcat Update #47](https://kingmaker.owlcat.games/news/183.html)
- Owlcat says the approach "allowed us to fine-tune almost pixel perfect shadows and keep maximum performance" [extract]. — [Owlcat Update #47](https://kingmaker.owlcat.games/news/183.html)
- Community mod "Clear View - Toggle Fog Of War" (m0nster) turns Kingmaker's fog off and on. It was later folded into Bag of Tricks. Its page warns that toggling "does take some time and the game might become unresponsive during the process", and that once disabled it stays off on every load. — [Nexus mod 28](https://www.nexusmods.com/pathfinderkingmaker/mods/28) (via search extract; the page itself returned 403)
- ToyBox, the Wrath and Rogue Trader successor to Bag of Tricks, can also disable fog of war. — [GameSpace mods roundup](https://gamespace.com/all-articles/news/pathfinder-kingmaker-mods/)
- A community full decompile of Wrath's Assembly-CSharp (about 10,070 types, `Kingmaker.*` namespaces) exists. Naive ILSpy runs stack-overflow on about 100 heavily generic types. This is where the exact class names would be checked. — [bradjrenshaw/darkvision-wotr CLAUDE.md](https://github.com/bradjrenshaw/darkvision-wotr/blob/main/CLAUDE.md)

### Inferences
- The shadow map is a world-space top-down 2D texture, so the system is effectively 2.5D. A blocker is a vertical extrusion of 2D edges, and it cannot tell floors apart on its own. Multi-level interiors probably rely on separate scenes or areas, or on designers splitting blockers, rather than on true 3D occlusion. This is not confirmed.
- Because the blockers are hand-authored, an interior "reveals room by room" only to the extent that designers place blockers along the walls and doorways. A door blocks sight only if something toggles a blocker. Whether Owlcat ties blocker state to door state was not found.
- Edge softness comes from the shadow-map resolution plus any filtering. The "almost pixel perfect" claim suggests hard-ish edges, which are then softened in the projection shader. Not confirmed.
- The freeze when toggling fog in the mod hints that the explored/revealed state is a large per-area structure that is rebuilt or rewritten in bulk. That is speculative.
- Wrath and Rogue Trader run on the same Owlcat engine lineage (shared `Kingmaker.*` namespaces in the Wrath decompile), so the `FogOfWarBlocker` design very likely carried over. I found no source confirming changes in Wrath or Rogue Trader.

### Gaps
- I could not confirm the existence or roles of `FogOfWarRevealer` or `FogOfWarArea` from any source. Searches for those exact identifiers returned nothing. Checking them needs the decompiled assembly or the WrathModificationTemplate (Unity project with the game's scripts).
- No source found for shadow-map resolution, blur, explored-versus-remembered colour, or how the explored mask is saved.
- No player reports or screenshot descriptions were found on room-by-room interior reveals, roofs, or doors in any of the three Owlcat games.
- Nothing specific to Rogue Trader was found, including whether ship/void maps or the turn-based grid change the fog.

## 2. Obsidian (Pillars of Eternity 1, Tyranny, and by inference Deadfire): how sight is blocked and how the fog is drawn

### Takeaway
Pillars' fog is a **per-area vertex grid** ("fog map"), authored with a designer tool. At runtime each revealer (party members and triggers) writes per-vertex alpha values. Occlusion comes from a **precomputed line-of-sight table** (`FogOfWarLOS`) that is indexed by the revealer's grid cell and stores a `MinAlpha` per vertex, plus door indices so closed doors block sight. It does not cast runtime raycasts. Alphas fade over about 0.5 s. Explored-but-unseen cells settle at a mid alpha around 0.7 (grey "remembered" fog), and unexplored cells sit at 1.0 (black).

### Cited Findings
- Kickstarter/production update, 20 Aug 2013 (producer Brandon Adler): "One focus for this milestone was to get our Fog of War system in place... It's a really robust system he [Adam] created that takes some inspiration from rogue-like games. Using Adam's tool, designers can quickly create a fog map, edit it, and set locations that should only be revealed at specific times." — [Pillars of Eternity Update #62](https://eternity.obsidian.net/eternity/news/update-62-production-01---state-of-the-project)
- Visual: "a dark, black one for regions not explored, and a lighter effect for areas that have already been explored and have been moved away from." — [Wikipedia: Pillars of Eternity](https://en.wikipedia.org/wiki/Pillars_of_Eternity)
- Tyranny reuses Pillars code. The TyrannyMod.pw framework, which builds on IEMod.pw for PoE, patches the game's `FogOfWar.UpdateVertices` method, and its author says it decompiles poorly: ILSpy and JustDecompile output did not compile, so DotPeek was used. — [synctam/TyrannyMod.pw README](https://github.com/synctam/TyrannyMod.pw)
- The following comes from the mod's reconstruction of `FogOfWar.UpdateVertices` (Tyranny, decompiled). — [FogOfWarMod.cs](https://raw.githubusercontent.com/synctam/TyrannyMod.pw/HEAD/TyrannyMods.pw/FogOfWarMod.cs)
  - **Grid:** the fields `m_fogVertsPerRow`, `m_fogVertsPerColumn`, `m_fogTileWidth` and `m_fogTileHeight`, the method `WorldToFogOfWar(worldPos, out x, out y)`, and a world position per vertex in `m_worldVertices`. The fog is a regular vertex grid laid over the area.
  - **Per-vertex state:** `m_fogAlphasStaging` (Vector2: `.x` holds the displayed alpha, `.y` the base/target alpha), `m_fogDesiredAlphas`, `m_fogUpdateState`, and `m_fogLOSRevealed` (cells currently in direct LOS).
  - **Revealers:** the list `m_revealList` of `FogOfWar.Revealer`, turned each frame into `RevealerCandidate`s, each with an `OriginIndex`, a `LOSDistance`, and the flags `RevealOnly`, `RequiresRefresh`, `TriggersBoxColliders` and `UseBacksideVerts`. There are trigger revealers (box triggers, plus point triggers gated on that cell already being in LOS). This matches the 2013 claim that designers can set locations "revealed at specific times".
  - **LOS:** `m_los` is a `FogOfWarLOS` with `Vertices[originIndex]` and `BacksideVertices[originIndex].VertexData`. Each entry holds `MinAlpha` and `DoorIndices`. The lookup window is a 39x39 vertex square (`num2=19`) around the revealer's origin vertex. Distance uses `GameUtilities.V3Distance2D`, a 2D ground-plane distance.
  - **Doors:** the fields `m_doorLookupGuid`, `m_doorLookupPos`, `m_doorLookupForward` and `m_doorLookup[i].CurrentState` (`OCL.State`). If a door listed for a vertex is not `Open` or `SealedOpen`, that vertex's alpha is raised back to its base, so it stays fogged. If the revealer stands on the back side of a door (dot product with the door's forward < 0), the backside LOS table is used.
  - **Falloff:** full reveal (alpha `minAlpha`) inside about LOSDistance-4, a ramp from 0 to 0.7 up to LOSDistance, a ramp from 0.7 to 1.0 out to LOSDistance+3, and full fog beyond that. 0.7 is the "visible" threshold, and values below 0.7 snap to 0.
  - **Remembered fog:** the original code sets the explored alpha to `Mathf.Max(0.7f, minAlpha)`, which the mod comments out and replaces with 0 so explored areas stay clear. In stock Tyranny, and very likely PoE, explored-but-unseen vertices therefore sit at about 0.7 alpha (grey) and unexplored ones at 1.0.
  - **Fade:** each vertex's alpha moves toward its target at `m_deltaTime/0.5`, so a full transition takes about 0.5 s. There is an `m_disableFogFading` flag.
  - **Units:** a commented-out override of `PointVisible` would keep NPCs that were seen earlier visible. Unit visibility is therefore a per-point query against the fog (cell alpha), and NPCs in remembered fog are hidden.
- Patch 1.03 fixed people being "unable to open certain doors due to the Fog of War" and rendering problems with fog in some areas. — [Patch Notes 1.03 (Obsidian forum blog)](https://forums.obsidian.net/blogs/entry/179-patch-notes-103/); [Kickstarter update](https://www.kickstarter.com/projects/obsidian/project-eternity/posts/1188370)
- Patch 2.03 fixed "AI would engage enemies that were hidden by fog of war". — [Kickstarter update / 2.03 notes](https://www.kickstarter.com/projects/obsidian/project-eternity/posts/1398275)
- Patch 3.01 "Fixed area maps so the fog of war correctly covers the entire map in some areas". This suggests the area map draws from the same fog data. — [Owler mirror of 3.01 notes](https://www.owler.com/reports/obsidian-entertainment/obsidian-entertainment-blog-pillars-of-eternity-su/1467934301312)
- Players complained that explored grey fog makes the game look "washed out and overly dark" and asked for a way to adjust or remove explored fog. — [Nexus forum thread](https://forums.nexusmods.com/topic/3228689-fog-of-war-of-explored-map-mod-suggestion); [Obsidian forum "Can we discuss fog of war"](https://forums.obsidian.net/topic/91212-can-we-discuss-fog-of-war); [Obsidian forum "way to adjust explored fog of war"](https://forums.obsidian.net/topic/76480-way-to-adjust-explored-fog-of-warplease) (titles and snippets only; pages returned 403)
- Deadfire: a changelog entry (via search snippet) says that under one challenge mode "the Fog of War is greatly reduced around the Player's Character" and that torches can increase the vision area. — [GOG Deadfire changelog thread](https://gog.com/forum/pillars_of_eternity_series/changelog_pillars_of_eternity_ii_deadfire)
- IEMod for PoE is open source and built on the Patchwork assembly-patching framework. It is the base of the Tyranny framework above. — [IEMod/IEMod.pw](https://github.com/IEMod/IEMod.pw)

### Inferences
- PoE has no runtime geometry raycasts for fog. LOS is baked per area into `FogOfWarLOS`, plausibly by raycasting or tracing against walls offline or at load. That is why designers can "edit" a fog map, and it explains the bugs where fog blocked door interaction.
- Fog resolution equals the vertex spacing (`m_fogTileWidth`). Soft edges come from interpolating vertex alphas across the mesh plus the 3-unit ramps. A 39x39 vertex window around a revealer suggests a fairly coarse grid. The world-unit spacing is unknown.
- Doors act as gates in the LOS table. A closed door keeps the vertices behind it fogged, and opening it reveals the room in LOS from the doorway. That gives door-gated, effectively room-by-room interior reveals without any explicit room volumes.
- Most PoE interiors are separate area scenes behind area transitions, so multi-level interiors do not stress a 2D grid.
- The `RenderTexture` or mesh question is open. The `UpdateVertices` naming and `m_worldVertices` strongly suggest a mesh, or a vertex-alpha texture, drawn over the scene. The name `FogOfWarRender` was not verified.
- Deadfire was built on the PoE1 codebase, so the same system very likely carried over. It is not verified.

### Gaps
- No source verified whether the explored mask is saved per area, though it almost certainly is.
- No GDC or Unite talk on Pillars fog was found. Adam's surname and any write-up of the authoring tool were not found.
- No figure was found for vertex spacing in world units, and no confirmation was found of how the LOS table is baked.
- No player or screenshot descriptions of interior room reveals specific to PoE were retrieved, because the Obsidian forum pages returned 403. Thread titles such as "Bug: fog of war in dungeon at Dyrford Crossing" exist ([link](https://forums.obsidian.net/topic/67560-bug-fog-of-war-in-dungeon-at-dyrford-crossing)).

## 3. Comparison: what is hidden, explored versus visible, and performance

### Takeaway
Both studios project a **top-down 2D visibility field** over a 3D scene rather than hiding rooms as objects. Owlcat computes it per frame on the GPU from hand-authored 2D blocker edges (shadow volumes into a world-projected texture). Obsidian computes it on the CPU over a vertex grid, using a baked LOS table gated by door state. In both, terrain stays drawn under the fog, and units in fogged or remembered areas are hidden by a visibility query.

### Cited Findings
- Owlcat: GPU 2D shadow volumes, world-projected shadow map, depth-based screen-space application, and in-shader application for transparent objects and water. — [Owlcat Update #47](https://kingmaker.owlcat.games/news/183.html)
- Obsidian: CPU vertex grid, baked `FogOfWarLOS` with door indices, 0.7 grey explored alpha, 0.5 s fades. — [FogOfWarMod.cs](https://raw.githubusercontent.com/synctam/TyrannyMod.pw/HEAD/TyrannyMods.pw/FogOfWarMod.cs); [PoE Update #62](https://eternity.obsidian.net/eternity/news/update-62-production-01---state-of-the-project)

### Inferences
- In both designs, "room-by-room" reveal falls out of where blockers or LOS walls and doors sit. Neither appears to use an explicit room or zone volume as the unit of reveal. The exception is PoE's trigger revealers, which designers can use to reveal a whole box region on an event.
- Neither approach handles roofs or upper floors by occlusion. Roofs or floors would need separate hide or cutaway logic, which falls outside fog.

### Gaps
- No primary source covers Owlcat's explored/remembered tint, persistence, or door handling.
- Rogue Trader and Wrath specifics were not verified.
