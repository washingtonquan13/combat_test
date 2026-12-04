# Fog of war in Unity-based indie CRPGs: Wasteland 2/3, Shadowrun Returns/Dragonfall/Hong Kong, Solasta, Encased

Overall caveat: public, primary-source technical documentation of fog of war (FoW) for these five games is very thin. None of the studios appear to have published a GDC talk, dev blog or Kickstarter update that explains their FoW implementation. Across ~20 searches/fetches, the only primary-ish technical material found was the Shadowrun editor's region property ("No FoW In Region"), Encased patch notes, and a third-party Linux bug report on Wasteland 2. Several promising pages (inXile forum Linux FoW thread, freedesktop bug 84155, Shadowrun Fandom "Regions" / "Goals Triggers and Regions" pages) returned TLS/403/402 errors and could only be read through search-result excerpts. Treat everything below accordingly.

## Shadowrun Returns / Dragonfall / Hong Kong (Harebrained Schemes)

### Takeaway
Shadowrun's FoW is a persistent "explored" black fog plus a separate live-vision rule for actors: once an area is revealed it stays visible forever, but actors outside current party vision stay hidden. The only designer-facing FoW control documented in the shipped editor is a per-camera-region checkbox, "No FoW In Region", which pre-clears the black fog for that region; there is no documented scene-wide off switch, and modders have used invisible party-team actors as a reveal hack.

### Cited Findings
- The shipped editor is the same tool Harebrained used to build the campaign; it runs on PC and Mac — [Shacknews, Weisman on the editor](https://shacknews.com/article/79846/jordan-weisman-discusses-shadowrun-returns-level-editor); [GameBanshee interview](https://www.gamebanshee.com/94d)
- Interactive objects, decking and conversations all run through one trigger system — [Gamewatcher](https://www.gamewatcher.com/news/2013-13-05-harebrained-tried-game-master-talking-directly-to-player-in-shadowrun-returns)
- Camera regions have a property "No FoW In Region" which, per the official wiki, removes the black fog of war from the region so it appears fully explored, "though actors are not visible unless they are in the player's normal vision" — [Official Shadowrun Wiki: Regions (via search excerpt; page fetch blocked)](https://shadowrun.gamepedia.com/Regions)
- The wiki states that once a map area has been revealed, it always remains visible through the fog of war, and recommends leaving roughly 40-50 spaces (tiles) between visible regions so players can't see neighbouring areas — [Official Shadowrun Wiki: Regions / Maps (search excerpt)](https://shadowrun-series.fandom.com/wiki/Maps)
- In Hong Kong's editor, a user reported that the "No FoW In Region (Mobile)" variant appeared to do nothing; the only reply's workaround was placing invisible actors on the player's team across the map to reveal it. No dev answer; thread from Oct 2015 — [Steam: Editor: Disabling Fog of War?](https://steamcommunity.com/app/346940/discussions/0/490123938425448340/)
- Debug console has a `toggleFOW` command; Ctrl+G is listed as the in-game debug FoW toggle — [Shadowrun Wiki: Debug Console](https://shadowrun-series.fandom.com/wiki/Debug_Console); [Shadowrun Wiki: Controls](https://shadowrun-series.fandom.com/wiki/Controls)
- Dragonfall: Harebrained acknowledged reports that FoW was not cleared inside the Eclipse area, making it hard to navigate — [Steam Workshop discussion, Dragonfall DC](https://steamcommunity.com/workshop/filedetails/discussion/328994310/611701360841793913)
- Harebrained noted many maps have long sight lines with enemies appearing at map edges (Director's Cut balance post) — [Steam Workshop discussion, Dragonfall DC](https://steamcommunity.com/workshop/filedetails/discussion/328994310/613939294399833145)
- Players find LoS inconsistent with the cover tiles: a unit can look exposed while being "behind cover according to the 'tiles'" (player anecdote) — [Steam: Line of Sight issues](https://steamcommunity.com/app/234650/discussions/0/864975399668739013/)
- Custom props do nothing unless placed in the editor; the game renders props at a fixed pixel scale — [Steam: Props and Stuff comments](https://steamcommunity.com/sharedfiles/filedetails/comments/164219811)

### Inferences
- Two-layer model: (1) a persistent explored mask that hides terrain (black), and (2) live vision that gates actor visibility. "No FoW In Region" only affects layer 1. That's why invisible party actors work as a reveal: they feed live vision, which writes into the explored mask.
- The 40-50-tile spacing advice suggests vision is a radius on the tile grid, and that walls may not reliably block it (otherwise spacing wouldn't matter). This is unverified; it may also refer to visually separating sub-maps that share one scene.
- Camera regions are designer-authored volumes, so the editor already has a region concept that a "room reveal" could hang off, but no evidence was found of rooms auto-revealing on entry.
- Shadowrun uses a 2.5D tile/prop art style (pre-rendered-looking props on an isometric grid), so the fog is most likely a per-tile mask rather than raycasts against 3D meshes. Unverified.

### Gaps
- Could not read the full Regions / "Goals Triggers and Regions" wiki pages (HTTP 402), so the full list of region types and any other vision-related properties (e.g. LoS blockers, vision radius per actor, a scene-level FoW flag) is unconfirmed.
- Not established: whether walls/props block FoW reveal via raycast or tile flags, what fog edge softness/resolution is, how FoW is serialized in saves, or how multi-floor maps/roofs are handled.
- No Harebrained dev blog or Kickstarter update describing the FoW renderer was found.

## Wasteland 2 (inXile, Unity 4.5 -> Unity 5)

### Takeaway
Engine facts are solid (Unity, later migrated to Unity 5), but no primary source describes the FoW. The best technical clue is an outside observer's guess that the fog looks like a black texture projected onto unexplored regions, plus Linux driver bugs where the fog blanked the screen.

### Cited Findings
- inXile chose Unity for Wasteland 2 — [Kickstarter update: Unity Chosen to Drive Wasteland 2](https://www.kickstarter.com/projects/inxile/wasteland-2/posts/228226); [Wikipedia](https://en.wikipedia.org/wiki/Wasteland_2)
- The codebase was migrated from Unity 4.5 to Unity 5 for the Director's Cut — [Gamewatcher](https://www.gamewatcher.com/2015-27-02-wasteland-2-being-upgraded-to-unity-5-codebase-by-inxile-allows-better-tools-for-modding)
- A Mesa/freedesktop bug report describes a "fog-of-war type effect which appears to be achieved by projecting a black texture onto the surface of the unexplored regions" (observer's guess, not an inXile statement; page itself returned 403, read via search excerpt) — [freedesktop bug 84155](https://bugs.freedesktop.org/show_bug.cgi?id=84155)
- Linux users reported "Fog of war blanks screen"; a forum commenter blamed a Unity engine workaround for broken drivers (speculation). Workarounds disabled the fog via Mesa options — [inXile Forums thread (search excerpt; fetch failed on TLS)](https://forums.inxile-entertainment.com/viewtopic.php?start=20&t=8553)
- A review says party members see enemies ahead as long as they are within line of view — [GamingTrend DC review](https://gamingtrend.com/reviews/here-roams-the-desert-rangers-wasteland-2-directors-cut-review/)
- Perception toggles a detection circle around the character for spotting hidden traps/mines (player explanation) — [Steam WL2 DC discussion](https://steamcommunity.com/app/404730/discussions/0/405693392922732454)

### Inferences
- "Projected black texture" plus driver-dependent breakage points to a GPU screen-space or projector pass driven by a CPU-updated explored-mask texture (Unity 4 Projector component or a full-screen pass sampling a world-space mask). Plausible but unverified.
- The Wikipedia/Kickstarter phrase "travel mode" in the bug report may mean the world map, not tactical maps. The observation may only apply to the world map.

### Gaps
- No source found on whether walls block reveal, how explored-vs-visible areas differ visually on local maps, interiors/roofs, persistence in saves, or fog resolution.

## Wasteland 3 (inXile)

### Takeaway
No primary or reliable secondary source describing Wasteland 3's FoW was found. Only anecdotes: enemies hidden in fog can leak their held weapons, and the screen edges have a "blue fog".

### Cited Findings
- A player observed that in WL3's fog of war you can still see NPC/enemy weapons moving even though the characters are hidden (anecdote, review-thread post) — [NeoGAF WL3 review thread p.6](https://www.neogaf.com/threads/wasteland-3-review-thread.1562809/page-6)
- Players ask whether the "blue fog" at the screen edges can be removed; no confirmed fix in the thread — [GameFAQs](https://gamefaqs.gamespot.com/boards/197420-wasteland-3/78942834)
- WL3 was designed around a default camera angle (unlike WL2), and levels were laid out to avoid camera problems — [RPG Codex review](https://rpgcodex.net/content.php?id=11972)
- The Kopman level-design interview has nothing on FoW, LoS, roofs or interiors — [COGconnected interview](https://cogconnected.com/feature/wasteland-3-interview-with-jeremy-kopman/)

### Inferences
- The weapon-leak bug suggests enemy hiding works by toggling the character body's renderer (or layer), with attached weapon meshes not covered by that toggle. That points to per-unit visibility toggling, not a shader that darkens everything under the fog. Inference from one anecdote.
- "Blue fog at screen edges" may be a stylistic vignette/edge fog rather than FoW. Unclear.

### Gaps
- Everything structural: explored-vs-remembered visuals, wall/LoS blocking method, interior/roof handling, save persistence, resolution. No inXile GDC talk on this was found.

## Solasta: Crown of the Magister (Tactical Adventures)

### Takeaway
Solasta has a fog-of-war layer, but evidence says it's separate from (and weaker than) its lighting/obscurement rules: per a player using the Dungeon Maker, FoW exists but "not a true darkness" — rooms aren't fully darkened without torches. Vision in combat is driven by 5e light levels (bright/dim/dark), darkvision and heavily-obscured volumes (Fog Cloud, Darkness), which are rules, not FoW.

### Cited Findings
- The Dungeon Maker exports dungeons as a .JSON file and is integrated with Steam Workshop; it stayed in beta after 1.0 — [Fextralife: Dungeon Maker](https://solastacrownofthemagister.wiki.fextralife.com/Dungeon+Maker); [GameBanshee Dungeon Maker interview](https://gamebanshee.com/a9xdr)
- Player (Silverquick) in a Dungeon Maker thread: the toolset has "Fog of War" but not true darkness; rooms aren't fully darkened if you have no torches; torch holders can't be snuffed; Dungeon Maker apparently can't make a room with no light sources (player claim, ~2020-21) — [Steam: Can Dungeon Maker allow for Totally Dark Room?](https://steamcommunity.com/app/1096530/discussions/0/3078747189789672296/)
- Fog Cloud makes an area heavily obscured; attacks gain/suffer advantage/disadvantage accordingly — [Fextralife: Fog Cloud](https://solastacrownofthemagister.wiki.fextralife.com/Fog+Cloud)
- A developer post: in Solasta, unlike tabletop, characters and creatures can still attack and trigger opportunity attacks into heavily obscured areas, at disadvantage — [Steam: Fog Cloud bug?](https://steamcommunity.com/app/1096530/discussions/0/4580716151547419169/)
- Developer article (French): normal vision takes the penalty in darkness and dim light; superior darkvision has no darkness disadvantage — [rpgjeuxvideo: "Que la lumière soit"](https://www.rpgjeuxvideo.com/actualite/big-news-solasta-crown-of-the-magister-que-la-lumire-soit/)
- Bug report: Darkness/obscuring effects create a Heavily Obscured area where you cannot see anything inside — [Steam bug report: True Sight](https://steamcommunity.com/app/1096530/discussions/1/3198116677725017808/)

### Inferences
- Solasta seems to treat "what's hidden" mostly through lighting and 5e obscurement (dynamic lights, light levels per cell), with FoW as an exploration overlay. The Dungeon Maker builds from modular room/tile pieces on a grid, so FoW is plausibly per-grid-cell or per-room, but no source confirms which.
- No evidence was found of a Dungeon Maker FoW toggle or room-reveal tool. The "Fog of War" mention is a player's description, not documentation.

### Gaps
- How unexplored vs remembered areas look, whether reveal is room-based or raycast-based, edge softness, persistence, and multi-level handling are all undocumented in sources found. No Tactical Adventures dev diary on FoW was found.

## Encased (Dark Crystal Games)

### Takeaway
FoW was added during Early Access, not at launch of EA: patch notes list "redesigned fog system" and "fog of war" added, then later "Reworked displaying of enemies in the Fog of War", a fix so monitors don't draw over the FoW, and "increased fog of war radius on many locations". Notes imply a per-location reveal radius and a separate enemy-visibility rule, but no technical description exists.

### Cited Findings
- Build 0.16.1216.2324 / Early Access Content Patch #1: "redesigned fog system" and "fog of war" added — [Steam news](https://store.steampowered.com/news/posts/?appids=921800&appgroupname=Encased%3A+A+Sci-Fi+Post-Apocalyptic+RPG&enddate=1576778726); [GameBanshee Patch #1](https://www.gamebanshee.com/news/123186-encased-early-access-content-patch-1-live.html)
- Update #2 (15 Apr 2020) lists "Fog of war" among additions, with day/night cycle — [Worthplaying](https://worthplaying.com/article/2020/4/15/news/119031-encased-early-access-update-2-adds-new-content-fixes-tweaks-trailer/). Sources conflict on which patch first added it; possibly Patch #1 added it and Update #2 expanded it.
- Patch #2: "Reworked displaying of enemies in the Fog of War"; "Fixed Atom Peyton's radius of view" — [GameBanshee Patch #2](https://www.gamebanshee.com/news/125663-encased-patch-2-and-halloween-event-now-live.html)
- Patch note: "increased fog of war radius on many locations" (c. May 2020) — [Steam news archive](https://store.steampowered.com/oldnews/?l=english&feed=steam_community_announcements&appids=921800&appgroupname=Encased%3A+A+Sci-Fi+Post-Apocalyptic+RPG&enddate=1590994800)
- Fix: monitors no longer display over the "Fog of War" — [Steam news](https://store.steampowered.com/news/posts/?feed=steam_community_announcements&appids=921800&appgroupname=Encased%3A+a+sci-fi+post-apocalyptic+RPG&enddate=1634319060)

### Inferences
- "FoW radius per location" plus "radius of view" per character implies a radius-based reveal tuned per map, not a fixed global value.
- "Monitors displaying over FoW" implies the FoW is a render layer that certain emissive/UI-like props (screens) were drawing over. That suggests a separate overlay/render-order pass rather than lighting. Inference.
- "Reworked displaying of enemies in FoW" suggests enemies in fogged areas were shown in some state (silhouette/last-known) and changed. What it changed to is unknown.

### Gaps
- No source on visual style (black vs grey remembered), wall blocking, rooms/roofs, save persistence, or rendering method.
