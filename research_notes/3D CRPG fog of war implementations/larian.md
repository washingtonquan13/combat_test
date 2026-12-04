# Larian (Divinity: Original Sin 1/2, Baldur's Gate 3): fog of war, hidden areas, line-of-sight visibility

Method note: the strongest primary evidence here is (a) Larian's own Divinity Engine 2 editor wiki (docs.larian.com, formerly docs.larian.game) and (b) the engine type dump in Norbyte's BG3 Script Extender (`BG3Extender/IdeHelpers/ExtIdeHelpers.lua`, fetched raw from GitHub on 2026-12-01; ~1.1 MB of reverse-engineered BG3 component/template/trigger types). The type dump gives names and fields, **not behaviour**. Behaviour is inferred from the names and from player reports, and is flagged as inference where that is the case. No Larian GDC talk or Panel From Hell segment on fog of war or roof fading turned up in searches.

## 1. Is there in-world fog of war, or only map fog? How are unexplored areas shown?

### Takeaway
BG3 has a "shroud" over unexplored parts of the map/minimap UI. There is no evidence of in-world, terrain-darkening fog of war of the XCOM/RTS kind in any of the three games: the 3D world renders fully, and what you can see is limited by camera bounds and level design (Region triggers black out the outside), not by a revealed-cells mask. DOS2's editor wiki does document "blacked out surroundings" outside Region Triggers.

### Cited Findings
- A BG3 mod ("Better Maps All-in-One") offers variants that remove "the shroud covering unexplored areas of the region" on the map, alongside removing the 5-ft grid. This shows that map-level shroud exists and is data/asset driven, since a .pak mod can remove it. — [CurseForge: Better Maps All-in-One](https://www.curseforge.com/baldurs-gate-3/mods/better-maps-all-in-one)
- BG3's maps are split per act/region and "each is obscured by fog of war" until explored. (This is a secondary guide source, and it refers to the map screen.) — [WebSearch summary of BG3 map guides; see Gamepressure exploration page](https://www.gamepressure.com/baldurs-gate-iii/exploration/zdda17)
- There is a separate, known BG3 bug in which the map and minimap render fully black. It is distinct from the normal unexplored shroud. — [Gamepressure: Map and minimap black screen bug](https://gamepressure.com/newsroom/baldurs-gate-3-map-and-minimap-black-screen-bug-in-bg3-explained/ze5cb4)
- The DOS2 editor docs describe the **Region Trigger** as associating a name with a level area, keeping the camera inside, with "the surroundings are blacked out". A second entry describes it as creating a region separate from its surroundings that can lock the camera and block vision. — [Larian docs: Triggers](https://docs.larian.com/Triggers)
- The DOS2 **Camera Lock Trigger** "only stops the camera from leaving its bounds", with nothing else blocked. — [Larian docs: Triggers](https://docs.larian.com/Triggers)
- The DOS2 docs list a **SecretRegion Trigger** but give it no description. — [Larian docs: Triggers](https://docs.larian.com/Triggers)
- The BG3 engine type dump has an `ExplorationTrigger` (`ExplorationTriggerData { ExplorationReward: Guid, LevelOverride }`), which is an area trigger that grants an exploration reward (XP) on entry. It also has `GlobalSwitches.NorthFacingMinimap`. A grep found no component or class named FogOfWar, Shroud, Explored or Reveal in the dump. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

### Inferences
- The absence of any fog-of-war/shroud ECS component in the BG3 type dump, together with the shroud being removable via a map-asset mod, suggests the shroud is a UI/minimap-side system rather than a gameplay visibility grid. This is moderate confidence: UI-layer data might simply not be exposed in the dump.
- "Hidden areas" in Larian games are mostly handled with authored volumes: Region Triggers (camera clamp plus blackout outside), Camera Lock Triggers and possibly SecretRegion Triggers. A per-cell revealed mask is not used. Secret areas are hidden by geometry and camera limits, not by darkness.
- DOS1/DOS2 minimap shroud: I found no source confirming whether the DOS1/DOS2 minimap shrouds unexplored areas. My recollection is that it does, but this is unverified.

### Gaps
- No primary source (Larian dev talk or patch notes) describes how the BG3 map shroud is computed (radius around party? per-region reveal? textures?).
- SecretRegion Trigger behaviour is undocumented on the Larian wiki.
- I found no DOS1-specific documentation.

## 2. How are enemies/NPCs outside the party's sight treated?

### Takeaway
NPCs are rendered normally even when no party member can see them. There is no "hide units outside party LOS" system documented. Sight is a gameplay query (sight range, LOS checks, vision cones for stealth), not a rendering mask. Stealth/invisible units are what get hidden. Vision cones are shown on the ground when sneaking (BG3: red cones, Shift to preview; DOS2: LShift to view cones).

### Cited Findings
- In BG3, LOS is required to spot a sneaking character and to use target (non-projectile) abilities. Walls, closed doors, trees and large rocks cause total concealment. — [bg3.wiki: Sight mechanics](https://bg3.wiki/wiki/Sight_mechanics)
- BG3 obscurity has three levels (Clear / Lightly / Heavily Obscured). Basic darkvision is 2 m in the wiki's account (it lowers obscurity one level). Fog clouds "cut creature vision cones" so enemies can't spot sneakers. Surfaces carry `CanSeeThrough` / `CanShootThrough` flags (Fog: see=false, shoot=true; Darkness: both false). — [bg3.wiki: Sight mechanics](https://bg3.wiki/wiki/Sight_mechanics)
- In BG3 combat, AI uses three visibility states: direct LOS; potential LOS (obstructed or hidden), where the AI moves to restore LOS, fires into fog, or turns its vision cone to the last known location after a failed passive Perception vs Stealth; and no LOS / "functionally invisible". — [bg3.wiki: Sight mechanics](https://bg3.wiki/wiki/Sight_mechanics)
- BG3 enemy vision is projected on the ground as red cones while crouching/sneaking, and holding Shift shows the cones. Guides note the drawn cone is not the full "possible vision". — [PC Gamer: How BG3's stealth and sneak work](https://www.pcgamer.com/how-baldurs-gate-3s-stealth-and-sneak-work); [Gamepressure: Stealth rules of detection](https://www.gamepressure.com/baldurs-gate-iii/stealth/zadabc); [Larian: A Little About Combat & Stealth](https://baldursgate3.game/news/a-little-about-combat-stealth_3)
- DOS2: LShift views NPC sight cones. Cones show a default of about 90 degrees unless the character is sneaking, and the Sneaking ability shrinks NPC sight cones. — [Fextralife DOS2 wiki: Sneak](https://divinityoriginalsin2.wiki.fextralife.com/Sneak)
- The BG3 engine has a server-side sight system: `EsvSightAggregatedDataComponent { Entities, LosCheckQueues, LosChecks, MaxSightRange, SightRanges }`. It also has boosts `SightRange{Additive,Maximum,Minimum,Override}Boost`, `DarkvisionRange*Boost`, `GameplayObscurityBoost`, `CanSeeThroughBoost`, plus `StealthComponent` and `InvisibilityComponent`. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

### Inferences
- Sight is server-authoritative and queue-based (batched LOS checks), and drives AI/stealth only. Nothing in the dump suggests a client-side visibility mask that hides unseen NPCs. This matches player experience: you see enemies behind walls in the world, but you can't target them.
- Units the player can't see are hidden only when they are Hidden/Invisible (status-driven), not because of party LOS.

### Gaps
- There are no numbers for default NPC sight range or cone angle in BG3 (the bg3.wiki page doesn't give them). DOS2's ~90 degrees comes from a fan wiki.
- I could not verify whether BG3 hides hidden enemies completely or shows any "last known" marker to the player.

## 3. How are interiors, roofs and upper floors hidden?

### Takeaway
BG3 (and the Divinity Engine lineage) uses **authored data**, not a generic camera-ray cutaway. Objects/templates carry `Fadeable`, `FadeGroup`, `FadeChildren`, `HierarchyOnlyFade` and `SeeThrough` flags. Buildings are sliced by **FloorTrigger** volumes (`BuildingUUID`, `Floor` index, `IsRoof`, `TriggersToHide`, `AttachedPortal`). There are also `FadeTrigger`, `CullTrigger` and `CameraBlockerTrigger` area triggers. Camera-obstruction fading runs through `FadeableObstruction*` components. DOS2's editor documents a **Cull Trigger** that hides everything outside its bounds while the camera is inside.

### Cited Findings
- DOS2 **Cull Trigger** "hides objects outside its bounds while the player's camera is inside the trigger". — [Larian docs: Triggers](https://docs.larian.com/Triggers)
- The BG3 template fields below appear on `EoCGameObjectTemplate` (base for items, characters and scenery), `TriggerTemplate`, `ConstructionTemplate` and `ConstructionFillingTemplate`: `Fadeable: bool`, `FadeGroup: FixedString`, `FadeChildren: FixedString[]`, `HierarchyOnlyFade: bool`, `SeeThrough: bool`. `EoCGameObjectTemplate` also has `CollideWithCamera: bool`. `TriggerTemplate` adds `FadeGroupOnly: bool`. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- BG3 runtime fade components:
  - `FadeGroupComponent { Entities, FadeGroup }`
  - `FadeGroupMappingSingletonComponent { Mappings: FixedString -> Entity }`
  - `FadeableObstructionComponent { FadeChildren: Set<Guid>, FadeGroup, Uuid }`
  - `FadeableObstructionHierarchySingletonComponent`
  - `FadeableObstructionMappingSystem` (processes `FadeGroupChanges`, `FadeChildrenChanges`, `OnlyFadeChildrenFromGroupChanges`)
  - `OcclusionComponent`
  - `CullComponent { CullFlags }`

  — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- BG3 floor slicing:
  - `FloorTrigger : AreaTrigger { BuildingUUID, Floor: int32, IsRoof: bool }`
  - `FloorTriggerData { AttachedPortal: FixedString[], BuildingUUID, Floor, IsRoof, TriggersToHide: FixedString[] }`
  - Per-entity `FloorInfoComponent { BuildingUUID, Floor, FloorTrigger: Guid, IsRoof }`
  - Client and server variants exist (`EclFloorTrigger`, `EsvFloorTrigger`), plus `PortalTrigger` (client/server).

  — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Other BG3 area triggers: `FadeTrigger`, `CullTrigger`, `CameraBlockerTrigger` and `CameraLockTriggerData`. `CombatCameraParams` has `ObstructionCheckRadius` and `ObstructionBufferTime`. `LevelMetaData` has `CombatCameraFadeDistance`. `EclConstructionSystem` has `EnableSeeThrough` / `RequestSetSeeThrough`. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Player reports on BG3:
  - Being on a second floor under a roof can leave only the roof visible, hiding the party.
  - On the ground floor in combat, the roof is invisible during your turn, and a player asked how to make it reappear without running outside.
  - The camera won't pass through the open door of the Steel Watch Foundry.
  - The workaround is to double-click a character on the upper floor to move the camera focus there.

  These are secondary sources with anecdotal search snippets: the Steam pages would not render for fetching. — [Steam BG3 discussion 1](https://steamcommunity.com/app/1086940/discussions/0/6045572598935176743); [Steam BG3 discussion 2](https://steamcommunity.com/app/1086940/discussions/3/3823048293512165009)
- An Unreal forum thread title refers to "wall hiding, Divinity style", which shows DOS2's wall-hiding is a recognised reference among developers. It doesn't describe the mechanism. — [Unreal forums: Wall hiding Divinity style](https://forums.unrealengine.com/t/wall-hiding-divinity-style/156516)

### Inferences
- **Roof and floor hiding is trigger-driven and building-scoped.** Each building has a UUID. Each storey is a `FloorTrigger` volume with a floor index, and the roof is a trigger flagged `IsRoof`. Entities record which building and floor they are on (`FloorInfoComponent`). The likely behaviour is that when the followed character (or camera) is inside floor N of a building, geometry tagged to floors above N, and the roof, is hidden. `TriggersToHide` lets a floor hide other trigger-bound content. `AttachedPortal` ties stairs, ladders and doors (portals) to floors so the active floor switches when you traverse them. This fits the player report that "roof invisible during my turn": the active character decides the floor.
- **Fade groups** let level designers bind many pieces (walls, the roof, props on the roof) into one named group that fades together. `FadeChildren` / `HierarchyOnlyFade` control whether children fade with the parent. `FadeableObstruction*` is the camera-occlusion path: an object between the camera and the character fades with its group. The radius probably comes from `ObstructionCheckRadius`, but this is unverified.
- `SeeThrough` / `CanSeeThrough` on templates and construction tiles appear to be **gameplay** flags (they block or allow sight checks), distinct from visual fade. `IsSeeThroughComponent` may be the visual "see-through" (x-ray/cutaway) state toggled by `EclConstructionSystem.EnableSeeThrough`. This is uncertain.
- DOS2's Cull Trigger suggests the older engine handled interiors by putting the interior in a trigger volume and culling everything outside it while the camera is inside. That gives the "black surroundings in a house" look. BG3 retains `CullTrigger`.

### Gaps
- I found no BG3 Toolkit or editor documentation describing how to author FloorTriggers, FadeGroups or FadeTriggers (the BG3 Toolkit is officially limited and community-unlocked). Behaviour above is inferred from field names.
- I couldn't confirm what `FadeTrigger` does precisely (it has no fields beyond AreaTrigger).
- Whether a fade is an alpha/dither fade or a hard hide is unknown. `FadeOpacity` and `MaterialFadeAmount` fields exist in material types, which suggests shader-driven opacity, but this is unconfirmed.

## 4. Rendering method, doors, multi-level handling

### Takeaway
Visibility of geometry is authored (triggers plus fade groups), and multi-level traversal is modelled with portals linked to floor triggers. Doors are LOS blockers when closed. I found no technical write-up of the shader technique.

### Cited Findings
- Closed doors block LOS (total concealment). — [bg3.wiki: Sight mechanics](https://bg3.wiki/wiki/Sight_mechanics)
- BG3's AI grid knows portals: `AiGrid.Portals`, `AiGridPortal`, `AiPath.CanUsePortals` / `CanUseCombatPortals`, `ItemPortalComponent`, `PartyPortalsComponent`. Floor triggers reference portals via `FloorTriggerData.AttachedPortal`. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- The DOS2 Teleport Trigger has a "Camera Angle" setting so players don't land facing a wall after stairs or teleports. This implies some interior transitions in DOS2 are teleports into separately placed interior geometry. — [Larian docs: Triggers](https://docs.larian.com/Triggers)
- In BG3, `LevelMetaData.CombatCameraFadeDistance` is a per-level number. — [Norbyte/bg3se ExtIdeHelpers.lua](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

### Inferences
- Multi-level handling has three parts:
  1. Floor index per entity and per trigger.
  2. Portals (stairs, ladders, doors) as the edges between floors in both navigation and visibility.
  3. Hiding of floors above the active one plus the roof.
- Larger interiors (some DOS2 basements, BG3 sub-levels) are separate areas reached via teleport or level-instance loads (`LevelInstance*` components), which avoids the cutaway problem.

### Gaps
- There is no source on the fade shader (dither versus alpha blending versus depth-prepass), on how doors affect the floor and roof state, or on whether DOS1 used the same FadeGroup system. The `Fadeable`/`FadeGroup` naming likely predates BG3 (LSLib handles DOS2 templates with the same Divinity Engine lineage), but I did not verify it in DOS2 template files.
- I found no Larian GDC talk on this topic. I didn't find a relevant Panel From Hell segment either, though not finding one is not proof that none exists.
