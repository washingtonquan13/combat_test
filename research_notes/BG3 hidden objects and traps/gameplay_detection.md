# BG3 hidden objects, traps and Perception detection (gameplay rules)

Scope: Baldur's Gate 3, release 2023 through Patch 8 (the last content patch) and later hotfixes. Note on sources: bg3.wiki is the most reliable community source. Guide sites (Gamertweak, Gamepressure) and Steam threads are weaker. Several Steam and Nexus pages could not be fetched (403 or empty page), so some community claims below come from search snippets only, and are marked as such.

## 1. Passive Perception for world objects: who rolls, radius, frequency, re-rolls, DC

### Takeaway
BG3 does not use a 5e-style passive score for hidden objects. When a character gets close enough to an undetected object, the game makes an automatic d20 roll (engine name `KnowledgeCheck`). Every party member who comes in range rolls separately. Each character gets roughly one roll per object, and a failure stops only that character, not the others. No source publishes a detection radius. The DC is set per object by the level designer, and the authored values are commonly 10-25.

### Cited Findings
- bg3.wiki describes world Perception checks as "regular skill checks that are performed automatically when the player character is close enough to the thing that can be detected." Their uses are traps, hidden containers or mechanisms, ambushes and environmental details. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- bg3.wiki says these are often called "passive" checks, but in BG3 they are automatic active rolls. The engine calls them `KnowledgeCheck`. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- In BG3, the true passive formula (10 + modifier, with advantage as +5 and disadvantage as -5) is used mainly by NPCs. Its main job is to set the DC of the player's Stealth/"Hiding Check". It is not used for finding objects. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception); [bg3.wiki Passive checks](https://bg3.wiki/wiki/Passive_checks)
- Traps: "Each party member makes the check independently," so one character failing does not stop another from detecting the trap. The check fires when a character "comes within range" of an active, undetected trap. No distance is given. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Example DC and range: the Arcane Tower hidden lever is a passive DC 18 Perception check, and the guide says you must "move right up to" the spot. If one character fails, the advice is to bring another party member close. — [guided.news Arcane Tower lever](https://guided.news/en/guides/baldurs-gate-3-arcane-tower-lever/) (search snippet)
- Other authored DCs on bg3.wiki:
  - Thisobald alchemist dirt mound: DC 21 Survival to spot without the notes, or a DC 14 Intelligence check after reading the notes, which marks it on the map. — [bg3.wiki Dirt Mound](https://bg3.wiki/wiki/Dirt_Mound)
  - Crèche Y'llek teleporting trap: DC 15 Investigation. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
  - Ramazith's Tower cloudkill vents: DC 15 Arcana. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
  - Some guides cite a DC 25 Survival check for certain buried stashes (search snippet). — [gamewatcher hidden goblin stash](https://www.gamewatcher.com/guides/can-you-dig-up-the-hidden-goblin-stash-in-baldur-s-gate-3)
- Community view on re-rolls: Steam posters describe it as "4 attempts, 1 for each character." Players quicksave as soon as they see the first roll and reload on failure. — [Steam discussion (search snippet)](https://steamcommunity.com/app/1086940/discussions/0/3735205021143889547)
- Gamertweak's advice:
  - Swap in companions "who haven't failed the perception check," quicksave, then walk back to the spot.
  - It also claims that "a long rest resets the checks for all characters."
  - The long-rest claim is not corroborated by bg3.wiki or any other source found, so treat it as unverified.
  - — [Gamertweak](https://gamertweak.com/reroll-failed-perception-check-bg3)
- Gamepressure gives the same advice: after a failure, send a different party member (ideally one with higher Wisdom) to the spot for a new attempt. — [Gamepressure secret passages](https://www.gamepressure.com/baldurs-gate-iii/how-to-find-secret-passages/zddab6)
- Nexus mods show that a failed roll persists in vanilla:
  - One mod adds a spell to re-roll failed hidden-object Perception/Survival events. It says it works "ONLY" for tracked hidden item/object events unless a flag is set.
  - Another mod's passive re-rolls failing hidden-object checks as successes.
  - Both mods exist only because vanilla failure is sticky per character.
  - — [Nexus mod 6692](https://nexusmods.com/baldursgate3/mods/6692) (search snippet, page 403); [Nexus mod 14649](https://www.nexusmods.com/baldursgate3/mods/14649) (search snippet)
- Patch 9 note (via a fan wiki snippet): you no longer roll Perception for tripwires that have already been triggered. This implies triggered or resolved objects drop out of the check pool. — [Fextralife Patch 9](https://baldursgate3.wiki.fextralife.com/Patch+9) (search snippet; not checked against Larian's text)
- Players report that you must be within a specific range to perceive traps or gadgets. They have asked for a frontal search cone instead. — [Steam discussion (search snippet)](https://steamcommunity.com/app/1086940/discussions/1/3808407695150686248)

### Inferences
- Each detectable object most likely stores a per-character "already rolled" flag. A failure is permanent for that character on that object (apart from the unverified long-rest claim). The other three party members, and any later swapped-in companions, each keep a fresh roll.
- The roll is triggered by proximity for every party member, not only the controlled character. The sources say "each party member" and recommend walking a follower up to the spot. Followers in formation therefore roll as they pass.
- The range looks short, a few metres (guides say "right up to it"). It is probably authored per object. No numeric radius was found.
- Each roll fires once, at the moment of entering range, not on a repeating timer.

### Gaps
- No exact detection radius from data files or tests. Whether it differs per object is also unknown.
- No confirmation of whether line of sight is required for the roll.
- Unverified whether a long rest really resets failed checks. Only Gamertweak claims it.
- Unconfirmed whether party members far from the controlled character, outside formation, can roll.

## 2. Active search, Investigation vs Perception, and modifiers

### Takeaway
BG3 has no active "Search" action for hidden objects. Detection is always the automatic proximity roll. Most hidden things use Perception (Wisdom). Some authored objects use Investigation, Survival, Arcana or Religion instead. Bonuses come from proficiency, the Dungeon Delver feat, gear, Guidance and similar effects.

### Cited Findings
- Secrets are found through automatic checks, most commonly Perception (Wisdom), but also Survival or Religion. Getting close shows the check. — [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-find-secret-passages/zddab6)
- Some detections use other skills: the Crèche teleporting trap is detected with Investigation DC 15, and the Ramazith's Tower vents with Arcana DC 15. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Dirt mounds are discovered by "a passive skill check (typically a Survival check or a Perception check)." — [bg3.wiki Dirt Mound](https://bg3.wiki/wiki/Dirt_Mound)
- Zhentarim Basement illusory wall: one revision of the bg3.wiki page says it is revealed by a Perception check while next to the wall. A later revision says Investigation. The wiki's own history disagrees. — [search snippet summarising bg3.wiki revisions](https://dev.bg3.wiki/wiki/Special:MobileDiff/135879)
- The Gnarled Door in Auntie Ethel's lair is different: an Arcana check pops up when you interact with the door, and passing it reveals the illusion. — [GamesRadar Gnarled Door](https://www.gamesradar.com/baldurs-gate-3-gnarled-door)
- Perception proficiency is available at level 1 to Barbarian, Bard, Druid, Fighter, Ranger and Rogue. Elves and Drow are proficient by default. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- Dungeon Delver: Perception gives "Advantage on Perception checks made to detect hidden objects." It had no programmed effect before Patch 6. — [bg3.wiki Dungeon Delver: Perception](https://bg3.wiki/wiki/Dungeon_Delver:_Perception)
- Fextralife, writing at Patch 5, also says Dungeon Delver was broken. — [Fextralife Perception](https://baldursgate3.wiki.fextralife.com/Perception)
- Modifiers on bg3.wiki:
  - Mask of Soul Perception: +2.
  - Owl's Wisdom: advantage on Wisdom checks.
  - Halberd of Vigilance: advantage.
  - Forbidden Knowledge: +1 on Wisdom checks.
  - Negatives such as Hex (Wisdom) and Hands Off impose disadvantage.
  - — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- Fextralife adds that Watcher's Shield, Justiciar's Greatshield, Hellrider Longbow and Ambusher give advantage on Perception, and that Guidance gives +1d4 to ability checks. — [Fextralife Perception](https://baldursgate3.wiki.fextralife.com/Perception)
- Creatures carry hidden flat Perception bonuses: owlbears +5, worgs +4. These apply to their detection of the player, not to finding objects. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)

### Inferences
- Investigation is a per-object choice by the designer, not a general alternative skill. The player cannot choose to "investigate" an area. The skill is fixed by the object.
- Guidance and similar buffs only help if they are active when the automatic roll fires. In practice, players pre-buff before walking into suspicious rooms. This is an inference; no source tests it.

### Gaps
- No source confirms whether familiars or summons (Find Familiar, a wildshaped owl, Scratch the dog) make these rolls. bg3.wiki's Dirt Mound page does not mention Scratch's digging. A search snippet mentions a hotfix that "makes your dog a better digger", but it was not verified.
- No authoritative list of which skill each object type uses (for example, whether illusory walls are always Investigation).

## 3. What can be hidden

### Takeaway
Hidden things include traps (tripwires, vents, mines, gargoyle and teleporting traps), trap triggers and pressure plates, levers, buttons and switches, secret doors and passages, illusory walls, hidden chests and stashes, buried treasure (dirt mounds), and hidden or ambushing creatures.

### Cited Findings
- Perception detects traps, hidden containers or mechanisms, ambushes and environmental details. — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- Trap types:
  - Tripwire, Vent and Gargoyle traps: disarm DC 10+.
  - Blast Mine: disarm DC 15+.
  - Teleporting Trap: cannot be disarmed.
  - — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Marble Plates (pressure plates) trigger connected traps or mechanisms. Triggering a trap system often starts turn-based mode. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Trapped Objects are chests, doors and bookshelves fitted with a trap. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Disarming:
  - Disarming uses Sleight of Hand and a Trap Disarm Toolkit.
  - On failure, the toolkit is consumed and the trap triggers.
  - Retrying needs Inspiration.
  - Alternatives: destroy the trap, block vents with heavy objects, or use a nearby mechanism.
  - — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps)
- Hidden items found this way include secret passages (gates and doors, some needing a mechanism), switches, traps, secret objects and treasure chests. — [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-find-secret-passages/zddab6)
- Buried treasure: Dig with a Shovel. Only the digging character needs the shovel. You can still dig if the party failed every check, by using the shovel at the right spot. Digging is not possible in Wild Shape. — [bg3.wiki Dirt Mound](https://bg3.wiki/wiki/Dirt_Mound); [bg3.wiki Dig](https://bg3.wiki/wiki/Dig) (search snippet)
- Gamertweak suggests bypassing hidden doors by breaking them with a hammer, mace or fire spell. — [Gamertweak](https://gamertweak.com/reroll-failed-perception-check-bg3)
- Hidden or invisible characters are handled separately:
  - Stealth is contested by NPC passive Perception.
  - A failed check makes the NPC turn its vision cone toward the last known position.
  - If that fails, the NPC uses Sense Hidden Presence within 3 m.
  - — [bg3.wiki Sight](https://bg3.wiki/wiki/Sight)

### Inferences
- Undetected objects are usually still in the world and usable. You can dig an unspotted mound, or step on an unseen plate. Detection mainly reveals the object (adds it to highlight and interaction) rather than creating it. Whether an undetected lever can be clicked is not confirmed; it probably cannot be targeted until revealed.

### Gaps
- No confirmation whether an undetected hidden lever or button is interactable by cursor before detection.

## 4. What happens on success

### Takeaway
On success: a dice-roll sound, then a success sound. A small roll result appears over the character's head and in a screen-corner indicator. The found object glows blue in the world for a few seconds. Since Patch 8 the found item also pings on the minimap and is logged in the combat log. No source mentions a pause or camera move.

### Cited Findings
- "A dice-roll sound plays and a small indicator in the corner of the screen displays success or failure." — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- On success the object (trap, lever, secret room) glows blue. The glow "goes away in seconds," so players often miss it. Before Patch 8 the check did not mark the map. — [Dexerto](https://dexerto.com/baldurs-gate/one-baldurs-gate-3-feature-is-so-fast-that-players-miss-it-entirely-2732977)
- Patch 8, Larian notes as quoted by Kotaku: "When you succeed a Perception check, the spotted item will now ping on the minimap and be listed in the combat log." — [Kotaku Patch 8 notes](https://kotaku.com/baldurs-gate-3-patch-8-notes-crossplay-photo-mode-1851776211)
- Gfinity says that before Patch 8, what a passed check had spotted was "often unclear or ambiguous to the player." — [Gfinity](https://www.gfinityesports.com/article/baldurs-gate-3s-newest-patch-made-me-appreciate-its-design-philosophy-all-over-again)
- A Nexus mod describes the rolls as "overhead rolls" (perception checks for traps), which places the roll display above the character. — [search snippet for Nexus mod 2651](https://www.nexusmods.com/baldursgate3/mods/2651)

### Inferences
- The game does not pause or move the camera. No source mentions either, and the complaints about missing the glow imply nothing forces the player's attention.
- A detected trap is drawn with a persistent trap outline or marker that the player can avoid. This is general player knowledge (red trap markings); no fetched source describes it.

### Gaps
- Exact visuals of a detected trap's persistent marker (colour and shape) and the exact overhead text wording were not sourced.

## 5. What happens on failure

### Takeaway
By default, failed rolls are shown (overhead and in the corner indicator), so the player knows something is nearby. Custom Mode adds an option to hide failed Perception rolls. A failure only blocks that character. Other or swapped-in party members can still roll, and you can bypass detection entirely (dig at the spot, Alt-highlight, break doors).

### Cited Findings
- The corner indicator shows "success or failure." — [bg3.wiki Perception](https://bg3.wiki/wiki/Perception)
- Players complain that seeing four failed rolls beside a chest gives away the hidden area. — [Steam discussion (search snippet)](https://steamcommunity.com/app/1086940/discussions/0/4034728215971097804)
- Custom Mode (Patch 5) options, as reported by guides in search snippets:
  - "Hide Failed Perception Rolls" covers environmental checks such as traps.
  - "Hide Passive Rolls in Dialogues" hides failed passive dialogue checks; successes still show.
  - "Hide Difficulty Class During Rolls".
  - — [GamesRadar Custom Mode](https://gamesradar.com/baldurs-gate-3-custom-mode-difficulty); [Attack of the Fanboy](https://attackofthefanboy.com/guides/all-custom-mode-options-in-baldurs-gate-3/) (both pages failed to fetch, so wording is from snippets)
- One Steam user reports the failure sound still plays when the visual is hidden. A Nexus mod says rolls still appear in the combat log. — search snippets ([Nexus 2651](https://www.nexusmods.com/baldursgate3/mods/2651))
- Recovery options:
  - Another party member can roll. — [bg3.wiki Traps](https://bg3.wiki/wiki/Traps); [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-find-secret-passages/zddab6)
  - You can dig without detection. — [bg3.wiki Dirt Mound](https://bg3.wiki/wiki/Dirt_Mound)
  - Players reload and swap companions. — [Gamertweak](https://gamertweak.com/reroll-failed-perception-check-bg3)

### Inferences
- With failures visible by default, a failed roll works as a soft "something is here" hint. That hint is what makes the per-character re-try and companion-swap economy matter.

### Gaps
- Unconfirmed whether the same character re-rolls on returning after an area reload or a long rest (only Gamertweak claims a long-rest reset).

## 6. Hidden objects and the Left Alt highlight

### Takeaway
Holding Left Alt ("Show Item Labels", R3 on controller) highlights named interactables in line of sight. Sources disagree on whether undetected hidden objects show. Some say Alt reveals levers, buttons and hidden items. Others say some hidden objects stay hidden even with Alt. The likely reconciliation is that most authored hidden objects are excluded until detected, but implementation varies per object.

### Cited Findings
- Alt (rebindable as "Show Item Labels"; R3 on controller) highlights nearby interactables. Interactables out of line of sight get no highlight. Some hidden objects are not shown "even if you hold ALT." — search snippets from [GamesRadar](https://gamesradar.com/baldurs-gate-3-highlight-objects), [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-highlight-objects/zcda3d), [GameSkinny](https://www.gameskinny.com/tips/baldurs-gate-3-how-to-highlight-objects/)
- Dexerto: Alt "will light up anything on the map with a name, so you can easily spot levers, buttons, or hidden items." It also says this does not fix missed checks. — [Dexerto](https://dexerto.com/baldurs-gate/one-baldurs-gate-3-feature-is-so-fast-that-players-miss-it-entirely-2732977)

### Inferences
- Dexerto's "doesn't fix missed checks" plus the reports that some hidden objects are not shown both suggest that undetected hidden objects are generally excluded from Alt labels until a successful check. Dexerto's "hidden items" phrasing probably means items already revealed, or items not gated by a check. Sources disagree, so this needs in-game testing.

### Gaps
- No tested, authoritative statement on whether an undetected object gets an Alt label.

## Comparison note: Divinity: Original Sin 2 (brief)
- From general knowledge, not verified this session: in DOS2, hidden traps and secret objects are found with the Wits attribute, through automatic proximity checks. There are no dice. The highest-Wits party member nearby passes or fails against the object's threshold. A failure produces no visible roll, and coming back with higher Wits can reveal it. No source fetched; treat as unverified.
