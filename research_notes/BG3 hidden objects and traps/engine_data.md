# BG3 / Divinity Engine 4: how hidden and trapped objects are represented in data and scripting

Method note: the main primary sources are machine-generated dumps, not prose docs.
- **SE dump** = Norbyte's BG3 Script Extender IDE helper file, generated from the extender's type registry: https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua (downloaded 2026-12-05, about 1.1 MB). It lists every ECS component, template class, enum and stat field the extender exposes. Fields named `field_XX` are ones Norbyte has not reverse-engineered yet.
- **Osi dump** = LaughingLeader's Osiris built-in function and event dumps, "generated using the latest story_header.div". Last commit "Update for patch 8", 2025-04-17: https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua (queries and calls) and https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.Events.lua (events). Repo: https://github.com/LaughingLeader/BG3ModdingTools
- **DOS2 SE dump** = Norbyte's DOS2 extender (ositools) IDE helpers: https://raw.githubusercontent.com/Norbyte/ositools/master/ScriptExtender/Misc/ExtIdeHelpers.lua

Line numbers below ("L4786") refer to the SE dump as downloaded. Every identifier marked "verified" was seen verbatim in one of these dumps.

## Q1. Item/template fields and ECS components for hidden-ness, traps and detection

### Takeaway
On the data side, BG3 has a template boolean `IsTrap` and a GUID `DisarmDifficultyClassID` that points to a shared DifficultyClass row. There is no `TrapDC`, `SearchDC`, `PerceptionDC` or `IsHidden` field on `ItemTemplate`. Hidden-ness at runtime is a set of server item flags (`Invisible`, `Invisible2`, `Known`, `IsSecretDoor`, `OffStage`) plus trap components (`CanBeDisarmed`, `Disarmable`, `ServerDisarmAttempt`). Characters carry a `Stealth` component with `SeekHiddenFlag`/`SeekHiddenTimeout` and a `CanSense` capability component (`AvoidTraps`, `SpotSneakers`).

### Cited Findings
**ItemTemplate (root template), verified, SE dump `--- @class ItemTemplate:SceneryTemplate` (L4729):**
- Trap and lock fields: `IsTrap boolean`, `DisarmDifficultyClassID Guid`, `LockDifficultyClassID Guid`, `IsKey boolean`, `Key FixedString`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Fields for unidentified or unknown presentation: `UnknownDisplayName TranslatedString`, `UnknownDescription TranslatedString`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Interaction gating: `IsInteractionDisabled`, `InteractionFilterList`, `InteractionFilterRequirement`, `InteractionFilterType`, `OnlyInDifficulty Guid[]`, `ExcludeInDifficulty Guid[]`, `StatusList`, `IsPublicDomain`, `StoryItem`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- The complete `ItemTemplate` field list contains **no** field named `IsHidden`, `Hidden`, `Invisible`, `TrapDC`, `DisarmDC`, `SearchDC`, `PerceptionDC`, `DetectionDC` or `CanBeDetected`. The full list was checked. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- The parent `EoCGameObjectTemplate` has only `AIBounds CollideWithCamera DisplayName FadeChildren FadeGroup Fadeable HierarchyOnlyFade SeeThrough`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

**Server item instance, verified, `--- @class EsvItem:BaseComponent` (L14322) and `Ext_Enums.ServerItemFlags`:**
- `EsvItem` has the booleans `Invisible`, `Invisible2`, `Known`, `IsSecretDoor`, `OffStage`, `InteractionDisabled`, `CanUse`, `StoryItem`, `LuckyFind`, `HideHP`, plus `Flags ServerItemFlags` and `Flags2 ServerItemFlags2`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Bit values in `ServerItemFlags`: `OffStage = 2`, `InteractionDisabled = 512`, `Invisible = 65536`, `Known = 67108864`, `Invisible2 = 134217728`, `IsSecretDoor = 2199023255552`, `LuckyFind = 8388608`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `DoorActionData:IActionData` has a field `SecretDoor boolean`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

**Trap ECS components, verified:**
- `CanBeDisarmedComponent` → `Flags uint16`. It is exposed on entities as `entity.CanBeDisarmed`, and the change-tracking set is `CanBeDisarmedChanged`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `DisarmableComponent` → `field_0 Guid, field_10 uint8, field_11 uint8` (not yet named). It is exposed as `entity.Disarmable`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `EsvDisarmAttemptComponent` → `Attempts EsvDisarmAttempt[]`. Each `EsvDisarmAttempt` holds four EntityHandles and an int32 (`field_0..field_20`). It is exposed as `entity.ServerDisarmAttempt`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `DisarmTrapActionData:IActionData` → `Consume boolean`, which matches the toolkit being consumed on failure. `EclCharacterTaskDisarmTrap` → `DisarmRequested int32`, `DisarmToolkit EntityHandle`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `CanDoActionsComponent` has `CanDisarmTrap boolean`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Navigation and AI flags include `BoundFlags.InvisibleTrap = 128`, `BoundFlags.Trap = 262144` and `AiBaseFlags.Trap = 262144`. `HitWith.Trap = 5` is a damage source type. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

**Perception, stealth and sight components on characters, verified:**
- `StealthComponent` → `Position vec3, SeekHiddenFlag boolean, SeekHiddenTimeout number`, plus unnamed fields. It is exposed as `entity.Stealth`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- The global `Ext.ExtraData` contains `["SeekHiddenRange"] = 3.0` and `["SeekHiddenTimeout"] = 0.5` next to `SneakFollowDistance = 5.0`. These are engine constants for the seek-hidden search. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `CanSenseComponent` → `ActivateTriggers, AvoidTraps, CanSee, DetectCrimes, DetectVictimOnlyCrimes, Flags AwarenessCapabilityFlags, SpotSneakers`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `DarknessComponent` → `ActuallySneaking, CharacterSneaking, GraceFrames, GracePeriod, Obscurity uint8, Sneaking uint8, SneakingConesVisibility`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `InvisibilityComponent` → `field_0 uint8, field_4 vec3, field_10 uint8`. `EsvCharacter` has `Invisible boolean`, and `ServerCharacterFlags.Invisible = 65536`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Sight: `SightDataComponent` / `SightSightBaseComponent` → `Sight, FOV, VerticalFOV, DarkvisionRange`. Server sight system: `EsvSightViewshedSystem`, `EsvSightEntityLosCheckQueueComponent`, `EsvSightStealthRollRequestOneFrameComponent` (`field_0 Set_EntityHandle`), `EsvSightStealthRollCancelOneFrameComponent`, `EsvSightEventsEnabledComponent`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Combat-log record when something is spotted: `EsvCombatLogStealthSpottedRequest` → `Cause, CauseType, Obscurity uint8, Spotter EntityHandle, Target EntityHandle`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Stats: `Object:StatsObject` (item stats) and `Character:StatsObject` both have `MinimumDetectionRange`. `SpellData` has `Stealth YesNo`. `SkillId` includes `Perception = 16`, `Investigation`, `Stealth` and `SleightOfHand`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Dialogue rolls reference DCs the same way: `DlgDialogRoll` → `DifficultyClass Guid`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

### Inferences
- DCs in BG3 are not stored as integers on objects. They are GUID references into a shared DifficultyClass table, as with `DisarmDifficultyClassID`, `LockDifficultyClassID`, `DlgDialogRoll.DifficultyClass` and the `difficultyClassID` argument of the Osiris roll calls in Q2. A Godot port would use a "DC resource" reference rather than a raw number per object.
- I found no per-object perception DC for traps or hidden items on the template. It may sit in an unmapped part of `DisarmableComponent` (`field_0 Guid` could be a DC GUID), on level-instance data that the SE does not expose, or in story scripts. This is unverified.
- `Known` on `EsvItem` plus `UnknownDisplayName`/`UnknownDescription` on the template could be either (a) a discovered/undiscovered state or (b) an identified/unidentified state. The DOS2 dump has the same `Known` and `UnknownDisplayName` pair, which suggests it is a legacy identification mechanic. This is ambiguous and unverified.
- `SeekHiddenFlag`, `SeekHiddenTimeout` and `ExtraData.SeekHiddenRange = 3.0` together suggest a periodic engine-side search around each character, with a 3 m radius checked every 0.5 s. That reading is unverified, and bg3.wiki only says "close enough".

### Gaps
- Several relevant components still have unnamed fields: `Disarmable`, `Invisibility`, the rest of `Stealth`, and the `CanBeDisarmed.Flags` bit meanings.
- No source found for a per-character "discovered by" list on items (see Q4).

## Q2. Osiris events and queries for detection, traps and reveals

### Takeaway
Osiris has explicit trap built-ins: `IsTrap`, `IsTrapArmed`, `IsTrapDiscovered`, `SetTrapArmed`, `SetTrapDiscovered`, and the events `ArmedTrapUsed`, `AttemptedDisarm`, `StartedDisarmingTrap`, `StoppedDisarmingTrap`, `RequestCanDisarmTrap`. Perception checks that scripts start go through the generic `RequestPassiveRoll` / `RequestActiveRoll` calls with a DifficultyClass GUID, and results come back in `RollResult`. Scripts reveal hidden things with `SetVisible`, `SetOnStage` and `SetKnown`. There is no `ItemDetected`, `TrapDisarmed` or `PerceptionCheck` built-in.

### Cited Findings
- Queries: `Osi.IsTrap(item)`, `Osi.IsTrapArmed(item)`, `Osi.IsTrapDiscovered(item) -> integer bool`. — [Osi dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua)
- Calls: `Osi.SetTrapArmed(item, bool)`, `Osi.SetTrapDiscovered(item, bool)`, `Osi.SetKnown(item, bool)`, `Osi.SetVisible(object, bool)`, `Osi.SetOnStage(object, bool)`, `Osi.ObjectSetTitleHidden(object, isHide)`, `Osi.SetCanSpotSneakers(character, canSpotSneakers)`, `Osi.StartSightEvents(character)`, `Osi.StopSightEvents(character)`, `Osi.Unlock(item, character)`. — [Osi dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua)
- Visibility queries: `Osi.IsInvisible(object)`, `Osi.IsInvisibleByScript(object)`, `Osi.IsOnStage(object)`, `Osi.CanSee(source, target)`, `Osi.CanSeeCached(source, target)`, `Osi.HasLineOfSight(source, target)`, `Osi.CanSpotSneakers(character)`, `Osi.IsLocked(item)`. — [Osi dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua)
- Roll calls:
  - `Osi.RequestPassiveRoll(roller, rollSubject, rollType, skillOrAbility, difficultyClassID:DIFFICULTYCLASS, rollerAdvantage, event)`
  - `Osi.RequestActiveRoll(roller, rollSubject, rollType, skillOrAbility, difficultyClassID, rollerAdvantage, event)`
  - `Osi.RequestPassiveRollVersusSkill(...)` and `Osi.RequestActiveRollVersusSkill(...)`, which take `rollerSkillOrAbility` and `subjectSkillOrAbility`
  - Result event: `Osi.RollResult(eventName, roller, rollSubject, resultType, isActiveRoll, criticality)`
  — [Osi dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua); [Osi events dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.Events.lua)
- Trap and lock events: `ArmedTrapUsed(character, item)`, `AttemptedDisarm(disarmableItem, character, itemUsedToDisarm, bool)`, `StartedDisarmingTrap(character, item)`, `StoppedDisarmingTrap(character, item)`, `RequestCanDisarmTrap(character, item, requestID)`, `RequestCanLockpick(character, item, requestID)`, `StartedLockpicking`, `StoppedLockpicking`, `Unlocked(item, character, key)`. — [Osi events dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.Events.lua)
- Sight and sneak events: `Saw(character, targetCharacter, targetWasSneaking)`, `LostSightOf(character, targetCharacter)`, `StoppedSneaking(character)`, `WentOnStage(object, isOnStageNow)`, `UseStarted(character, item)`, `UseFinished(character, item, sucess)` (the misspelling "sucess" is in the source), `InteractionFallback(character, item)`. — [Osi events dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.Events.lua)
- A full grep of both dumps found no built-in named `ItemDetected`, `TrapDetected`, `TrapDisarmed`, `PerceptionCheck`, `Discovered` or `Searching`. — [Osi dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.lua); [Osi events dump](https://raw.githubusercontent.com/LaughingLeader/BG3ModdingTools/master/generated/Osi.Events.lua)

### Inferences
- Trap discovery is engine state that Osiris can read and force (`IsTrapDiscovered` / `SetTrapDiscovered`). There is no dedicated "discovered" event, so the passive perception roll for traps probably resolves inside the engine (see `StealthComponent` and `SeekHidden*`). Story scripts would then poll the state or react to the roll results.
- Secret doors and buttons are probably revealed by story scripts: a passive Perception roll (`RequestPassiveRoll` with a DC GUID and an event name), then on success in `RollResult` a call such as `SetVisible`, `SetOnStage` or `SetKnown`. This is the standard Larian pattern but I did not see an actual BG3 goal file, so it is unverified.
- `IsInvisibleByScript` being separate from `IsInvisible` implies two sources of invisibility: script-forced visibility (`SetVisible`) and gameplay invisibility (the status).

### Gaps
- I could not read Larian's story goal files (for example the `.txt` goals in `Story/RawFiles/Goals`) to confirm the secret-door reveal pattern or any `DB_` / `PROC_` names. These files live inside the game's `.pak` archives, which you unpack with LSLib.
- The Osi dump is from patch 8 (2025-04-17). Later patches may have added built-ins.

## Q3. Statuses and passives involved

### Takeaway
Hard-coded status types include `SNEAKING` and `INVISIBLE`. There is no `SEARCHING`, `HIDDEN` or `DETECTED` status type. Trap detection is boosted by the Dungeon Delver feat, and spells and actions are classified as traps by the `IsTrap` spell flag.

### Cited Findings
- `StatusType` values: `"BOOST" "CLIMBING" "DEACTIVATED" "DOWNED" "DYING" "EFFECT" "FEAR" "HEAL" "INCAPACITATED" "INSURFACE" "INVISIBLE" "KNOCKED_DOWN" "MATERIAL" "POLYMORPHED" "REACTION" "ROTATE" "SMELLY" "SNEAKING" "STORY_FROZEN" "TELEPORT_FALLING" "UNLOCK"`. The server class `EsvStatusInvisible:EsvStatusBoost` has `InvisiblePosition vec3`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- `SpellFlags.IsTrap = 67108864` and `SpellFlags.Invisible = 17179869184` (both verified). bg3.wiki says the IsTrap flag "determines which actions count as traps" and is checked by Dungeon Delver: Resist Traps. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua); [bg3.wiki Trap](https://bg3.wiki/wiki/Trap)
- Dungeon Delver: Perception gives Advantage on Perception checks to detect hidden objects and on saves against traps. Resist Traps gives resistance to trap damage. — [bg3.wiki Dungeon Delver](https://bg3.wiki/wiki/Dungeon_Delver); [bg3.wiki Trap](https://bg3.wiki/wiki/Trap)
- `ConsumeActionData` has `IsHiddenStatus boolean`. This is a "hidden status" flag for consumables, not concealment. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Other relevant boosts: `SightRangeAdditiveBoostComponent`, `SightRangeMinimumBoostComponent`, `SightRangeMaximumBoostComponent`, `SightRangeOverrideBoostComponent`, `GameplayObscurityBoostComponent (Obscurity number)`, `DetectCrimesBlockBoostComponent`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)

### Inferences
- In BG3, "hidden" on objects is not a status but a flag or visibility state. On characters it is the `SNEAKING` status plus the Darkness/obscurity components.

### Gaps
- I did not get the exact internal passive ID or boost string for Dungeon Delver: Perception. The wiki page does not show internal IDs, and Passive.txt was not reachable without unpacking the game data. The Nexus page for "True Vision" (a mod that makes hidden-object Perception checks succeed) returned 403, so its implementation was not seen.

## Q4. Trigger and trap-area authoring, and per-player discovery tracking

### Takeaway
Triggers are a typed `Trigger`/`AreaTrigger` hierarchy. Each trigger has a box, polygon or sphere physics shape and a `TriggerType` string, and a family of `*TriggerData` payloads. No trap-specific trigger class exists. Traps are items (`IsTrap`) whose detection range and trigger come from the item plus `BoundFlags.Trap`/`InvisibleTrap`. Discovery appears to be one per-item flag (`IsTrapDiscovered`), not a per-player list.

### Cited Findings
- `Trigger` → `Flags, IsGlobal, Level, Template TriggerTemplate, TriggerEntity, TriggerType FixedString, CustomPointTransform`. `TriggerTemplate:GameObjectTemplate` → `PhysicsType TriggerPhysicsType, TriggerType, OnlyCharacterEvents, EventSendingMode, Fadeable...`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Shapes: `TriggerPhysicsBox (Extents vec3)`, `TriggerPhysicsPoly (Height number, Points vec2[])`, `TriggerPhysicsSphere (Radius number)`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Trigger data types: `AiHintAreaTriggerData`, `CrimeAreaTriggerData`, `CrimeRegionTriggerData`, `EventTriggerData`, `ExplorationTriggerData (ExplorationReward Guid, LevelOverride)`, `FloorTriggerData`, `RegionTriggerData`, `RoomTriggerData`, `StatsAreaTriggerData`, `TeleportTriggerData`, `ChasmRegionTriggerData`, `CampRegionTriggerData` and others. Area trigger classes include `AreaTrigger`, `FloorTrigger`, `RoomTrigger`, `PortalTrigger`, `TimelineSceneTrigger`. There is no `TrapTrigger`. — [SE dump](https://raw.githubusercontent.com/Norbyte/bg3se/main/BG3Extender/IdeHelpers/ExtIdeHelpers.lua)
- Gameplay: "Each party member makes the check independently," so one character's failure does not stop another detecting the trap. Some traps use other skills (DC 15 Arcana for the Cloudkill vents, DC 15 Investigation for the Teleporting Trap). Disarm uses Sleight of Hand plus a Trap Disarm Toolkit, and the toolkit is consumed on failure. — [bg3.wiki Trap](https://bg3.wiki/wiki/Trap)
- Passive checks run "automatically when the player character is close enough", with feedback from a dice sound and a corner indicator. No numeric range is published. — [bg3.wiki Passive Perception](https://bg3.wiki/wiki/Passive_Perception)

### Inferences
- `Osi.IsTrapDiscovered(item)` takes no character argument, so discovery is probably party-global once any member succeeds. Rolls happen per character, but the resulting state is shared. This matches the "only takes one success" behaviour players describe.
- Pressure plates and tripwires are probably authored as trap items (`IsTrap` template plus `BoundFlags.Trap`), not as trigger volumes. The wiki lists "Marble Plate" and "Tripwire" as disarmable objects with Sleight of Hand DCs, which supports this. This is unverified at the data level.

### Gaps
- I did not reach any official 2025 Larian toolkit documentation on trap or trigger authoring (the editor UI fields). Findings here come from the runtime type dump only.
- No per-player discovery table was found.

## Q5. DOS2 equivalent (brief)

### Takeaway
DOS2's engine (DE3, as the DOS2 extender exposes it) has the same skeleton: `ItemTemplate.IsTrap`, item `Known`/`IsSecretDoor`/`Invisible`, `SecretDoor` door action data, and `AvoidTraps`/`SpotSneakers` sensing flags. Detection keys off the Wits attribute instead of a Perception skill, and there is a `TALENT_AvoidDetection` talent.

### Cited Findings
- DOS2 `ItemTemplate:EoCGameObjectTemplate` has `IsTrap boolean`, `UnknownDisplayName` and `UnknownDescription`. `EclItem` has `Invisible`, `IsSecretDoor` and `Known`. There is also a `SecretDoor boolean` action field. — [DOS2 SE dump](https://raw.githubusercontent.com/Norbyte/ositools/master/ScriptExtender/Misc/ExtIdeHelpers.lua)
- Character stats fields: `Wits`, `BaseWits`, `WitsBoost`, `Sneaking`, `BaseSneaking`, `IsSneaking`, `Invisible`, `InvisibilityImmunity`, `TALENT_AvoidDetection`. Character sensing has `AvoidTraps` and `SpotSneakers`. Client characters have `SneakCheckTimer`. — [DOS2 SE dump](https://raw.githubusercontent.com/Norbyte/ositools/master/ScriptExtender/Misc/ExtIdeHelpers.lua)
- The old Larian Osiris API wiki (docs.larian.game) now redirects to docs.larian.com. The guessed page `Osiris/API/ItemSetKnown` returned an empty article (article ID 0), so I did not confirm DOS2 trap or hidden Osiris call names there. — [docs.larian.com](https://docs.larian.com/Osiris/API/ItemSetKnown)

### Inferences
- BG3 carried the DOS2 item flags forward (`Known`, `IsSecretDoor`, `IsTrap`, `UnknownDisplayName`) and swapped the Wits stat for a 5e Perception skill roll against a DifficultyClass GUID.

### Gaps
- No DOS2 field for a Wits requirement on hidden items (for example "WitsRequirement") was found in the DOS2 SE dump. I did not verify how DOS2 sets the Wits threshold of a hidden item.
