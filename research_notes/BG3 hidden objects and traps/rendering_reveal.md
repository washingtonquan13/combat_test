# BG3: how the reveal of hidden objects and the highlighting of interactables are drawn

Research method: web search, bg3.wiki, guide sites, Nexus mod descriptions (shown only in search snippets, because Nexus pages return 403 to direct fetch), GitHub. No Larian GDC or Digital Foundry material on outlines turned up. Every claim below is either cited or marked as inference.

## Q1. What does the player see on a successful Perception discovery? Is a hidden object invisible before discovery?

### Takeaway
The reveal is a short-lived coloured glow or outline on the object. For hidden objects (secret switches, hidden stashes) it is blue and fades within seconds. For trapped objects it is orange. On the UI side there is a dice-roll sound and a small success or failure indicator in the corner of the screen. I found no evidence of a separate sparkle or particle VFX in the base game. Before detection, a trapped object looks like an ordinary environmental object. Whether a purely hidden object is drawn at all beforehand is unclear: sources point to "not highlightable or interactable", not "not rendered".

### Cited Findings
- A successful Perception check makes the discovered element "shine in a blue light, but only for a short while", so many players miss it. A Reddit user quoted in the article says the glow fades "in seconds". No exact duration is given. — [Dexerto](https://dexerto.com/baldurs-gate/one-baldurs-gate-3-feature-is-so-fast-that-players-miss-it-entirely-2732977)
- Players on Reddit complain that the Perception "illumination" fades too fast and that they have to swing the camera around to find the object before the glow ends (reported via search summary of the Reddit/Dexerto coverage). — [Dexerto](https://dexerto.com/baldurs-gate/one-baldurs-gate-3-feature-is-so-fast-that-players-miss-it-entirely-2732977)
- Trapped objects (chests, doors, bookshelves fitted with a trap) are "disguised as an otherwise ordinary Environmental Object". "The trap itself is revealed as a orange outline when a successful skill check is done by any party member." — [bg3.wiki: Trapped Object](https://bg3.wiki/wiki/Trapped_Object)
- One guide says a trap "will briefly glow orange" when a party member detects it (seen in a search-result summary; the guide itself was not opened). — [eip.gg: how to disarm traps](https://eip.gg/bg3/guides/how-to-disarm-traps/)
- Environment checks (traps, hidden containers or mechanisms, ambushes) run "automatically when the player character is close enough". A dice-roll sound plays and "a small indicator in the corner of the screen displays success or failure." Internally these are automatic active rolls named `KnowledgeCheck`, though people often call them passive Perception. — [bg3.wiki: Perception](https://bg3.wiki/wiki/Perception)
- Most traps are detected by a passive Perception check when a character comes within range of an active, undetected trap. Each party member rolls independently. — [bg3.wiki: Traps](https://bg3.wiki/wiki/Traps)
- Once you are close enough to a hidden object, the game shows information about the Perception test. — [Gamepressure: secret passages](https://www.gamepressure.com/baldurs-gate-iii/how-to-find-secret-passages/zddab6)
- The bg3.wiki Traps page has no description of how a trap looks before or after detection, beyond "Once detected, most traps can be interacted with and disarmed." — [bg3.wiki: Traps](https://bg3.wiki/wiki/Traps)
- The "Revealing Aura" mod (Script Extender) applies "shimmer effects" to items, triggered by item value and weight. That is a mod adding a shimmer, not evidence of base-game behaviour. — [Nexus: Revealing Aura (2780)](https://nexusmods.com/baldursgate3/mods/2780)
- A mod author reported seeing "an orange glowing texture" on traps only once (snippet only, context unclear). — [Nexus: Revealing Aura posts](https://www.nexusmods.com/baldursgate3/mods/2780?tab=posts)

### Inferences
- The colour encodes what kind of discovery it is: blue for a hidden or secret object or mechanism, orange for a trap or danger. Two independent sources support this. I found no single source that states both colours side by side.
- The reveal reuses the same highlight/outline system as the Alt highlight, tinted and timed, rather than a bespoke VFX. Evidence: every description uses "glow/outline/shine" language, nobody mentions particles, and the Alt key brings the object's highlight back after the glow has faded. This is an inference and Larian has not confirmed it.
- A hidden object appears to be rendered all along. It is simply excluded from Alt highlighting, tooltips and interaction until a check succeeds. Trapped objects are explicitly "disguised as ordinary" objects. For hidden levers and buttons this is inferred from player reports of scanning the room for the glow, which implies the mesh was already visible. Some content (for example hidden stashes under rubble) may use separate visibility, but I found no source.
- From general memory and not verified in this pass: detected floor traps (pressure plates, tripwires) also show a red danger area on the ground. I could not cite this, so treat it as unconfirmed.

### Gaps
- No source gives the exact duration, curve (pulse or fade) or rendering method (outline vs fill vs fresnel) of the blue reveal glow. A frame-by-frame look at gameplay video would settle it.
- No base-game VFX resource names for detection (e.g. `VFX_*Detect*`, `*Perception*`) were found. Nexus mod pages and file lists could not be fetched (403). Datamining the game's `Effects`/`Materials` .pak files with LSLib would be needed.
- It is unclear whether the reveal is an outline only or also a surface tint.

## Q2. How are the hover highlight and the Left Alt highlight drawn? Colours per category? Settings?

### Takeaway
Holding Left Alt (Show World Tooltips / Show Item Labels) shows name labels and highlights nearby interactables with a border or outline. Guides call it yellow for normal items and red for items that belong to someone else (taking them is stealing). The Grave key (`) toggles outline highlights on nearby characters. The outlines are almost certainly a post-process pass: a ReShade mod disables "environmental and character outlines" by blocking one specific shader hash. I found no graphics-menu toggle for outlines. Changing the colours or which items highlight is done through mods.

### Cited Findings
- Holding Left Alt marks all items with a yellow border, and a red border means taking the item counts as stealing (one guide, seen in a search-result summary). — [Gamepressure: how to highlight objects](https://www.gamepressure.com/baldurs-gate-iii/how-to-highlight-objects/zcda3d); also [GamesRadar](https://www.gamesradar.com/baldurs-gate-3-highlight-objects/) (full text not retrievable)
- Red outlines show on objects that belong to someone else. — search summary of several guides, e.g. [Charlie Intel](https://charlieintel.com/baldurs-gate/how-to-highlight-objects-characters-baldurs-gate-3-265626)
- The Alt key "will light up anything on the map with a name" (levers, buttons, hidden items once found). — [Dexerto](https://dexerto.com/baldurs-gate/one-baldurs-gate-3-feature-is-so-fast-that-players-miss-it-entirely-2732977)
- In the keybinds the Alt action is called "Show World Tooltips" or "Show Item Labels", rebindable. The Grave key (`) toggles outline highlights for nearby characters. — [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-highlight-objects/zcda3d); [Charlie Intel](https://charlieintel.com/baldurs-gate/how-to-highlight-objects-characters-baldurs-gate-3-265626)
- Not every object highlights. "Some are hidden even if you hold ALT." — [SegmentNext](https://segmentnext.com/baldurs-gate-3/mechanics/highlight-objects)
- Nexus mod 634 is "a Reshade shader toggle mod to remove environmental and character outlines". It works only on DX11, not Vulkan. A commenter says using "just the outline shader (ShaderHash=322912011)" works. In other words, the outline is a single identifiable shader, and blocking it removes outlines on both the environment and characters. — [Nexus 634](https://www.nexusmods.com/baldursgate3/mods/634); [Nexus 634 posts](https://www.nexusmods.com/baldursgate3/mods/634?tab=posts)
- The search turned up no built-in option to turn off outlines. The ReShade mod is the main route. — search summary around [Nexus 634](https://www.nexusmods.com/baldursgate3/mods/634)
- Larian has not published a breakdown of BG3's outline rendering (GDC, blog or Digital Foundry). Third parties have recreated BG3's related occlusion cutout effect, in Godot and in Unreal by Mojang's Brendan Sullivan. — [80.lv](https://80.lv/articles/artist-recreates-baldur-s-gate-3-s-occlusion-shader-in-godot); [80.lv](https://80.lv/articles/artist-recreated-baldur-s-gate-3-occlusion-cutout-effect)

### Inferences
- Disabling a single pixel-shader hash removes both environment and character outlines. That fits a screen-space post-process outline: objects are tagged into a mask or ID buffer, then one full-screen pass draws the edges, with the colour chosen per object or category. It does not fit per-material fresnel. This is a strong inference, not confirmed by Larian.
- Colour by category, as far as I can piece together: yellow or white for normal interactables, red for owned or steal, blue for a fresh Perception reveal, orange for traps. From memory and unverified: character hover outlines are tinted by attitude (hostile red, and so on). The mods below change lever/button and container colours, which suggests the colour is a per-category parameter.
- Hover and Alt probably share the same outline pass. Hover shows it for one object and Alt for every eligible object in range. This is inferred.

### Gaps
- I found no verified in-game colour table (hover vs Alt vs character attitude).
- I could not see whether the outline has an inner fill or glow component. Gameplay frames would answer that.
- I could not confirm where the colour lives (shader constant, GUI resource or engine table). Nexus file lists were blocked.

## Q3. Modding evidence: which files and fields drive highlighting and reveal?

### Takeaway
Whether an item can be Alt-highlighted is data-driven: a `Tooltip` field on each item's RootTemplate (Highlight Everything sets it to 2). Colour and conditional highlighting (by contents, ownership, lever/button) are changed by Script Extender Lua mods, not by editing shaders. Perception reveal is a check on the object. True Vision forces those checks to succeed and does not touch rendering. I found no discovery-specific VFX resource names.

### Cited Findings
- BG3HighlightEverything (shalzuth) "highlights all items when you left-alt, as many items are hidden/secret." Its method: "Iterates over all entities/RootTemplates", "Checks if they are of type 'item'", "Sets the 'Tooltip' value to 2". It is built against LSLib. The README does not explain the meaning of the values. — [GitHub: shalzuth/BG3HighlightEverything](https://github.com/shalzuth/BG3HighlightEverything)
- Highlight Everything Revised (Lu5ck) makes "a copy of the item data then modifying just one line which is the tooltip". Its source is at github.com/Lu5ck/BG3Mods-HighlightEverythingRevised. It reportedly breaks some interactables (Illithid records on the nautiloid). — [Nexus 1493](https://nexusmods.com/baldursgate3/mods/1493); [Nexus 692 docs](https://www.nexusmods.com/baldursgate3/mods/692?tab=docs)
- Nexus mod 1373 offers several highlight categories and also lets you change the colour of lever, button and specific-action highlights. It is incompatible with "any other mod modifying the highlight feature". — [Nexus 1373](https://www.nexusmods.com/baldursgate3/mods/1373); [Nexus 1373 posts](https://www.nexusmods.com/baldursgate3/mods/1373?tab=posts)
- Revealing Aura V3 (a Script Extender Lua rewrite, `RevealingAura.lua` under ScriptExtender/Lua/Server) "color codes the highlight based on what's inside of containers". Magenta is one of the colours. It can reveal "phantom objects that spoil surprises". A red glow marks NPC-owned items. — [Nexus 2780](https://nexusmods.com/baldursgate3/mods/2780); [Nexus 2780 posts](https://www.nexusmods.com/baldursgate3/mods/2780?tab=posts)
- Another mod recolours world tooltips, uses a hand icon instead of red for stealable items, gives some item types custom colours and makes empty containers opaque. — search summary of [Nexus 2037](https://www.nexusmods.com/baldursgate3/mods/2037)
- True Vision rerolls failed Perception checks for "hidden objects like walls and traps" into successes, via a toggleable passive given to the party. — [Nexus 14649](https://www.nexusmods.com/baldursgate3/mods/14649)

### Inferences
- The highlight pipeline has two layers. A data flag per template (`Tooltip`) decides eligibility. Runtime state decides the colour and the timed glow: hidden or not, discovered, owned, trapped. Mods that recolour by contents (Revealing Aura) work at runtime through the Script Extender, which suggests the engine exposes per-entity highlight or VFX control.
- Revealing Aura's "phantom objects" remark suggests some hidden objects exist as entities before discovery and are merely gated. That supports the "rendered but not highlightable" reading in Q1.

### Gaps
- I found no effect or material names for the reveal (e.g. `VFX_*`, `*Highlight*`, `*Outline*` in Shared/Public). The bg3se API docs ([Docs/API.md](https://github.com/Norbyte/bg3se/blob/master/Docs/API.md)) were not searched in depth.
- I could not confirm the meaning of `Tooltip` values (0, 1, 2).
- I could not read the actual colour tables or files edited by mods 1373 and 2780 (Nexus 403).
