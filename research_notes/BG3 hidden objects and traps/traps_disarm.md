# BG3 Traps: Triggering, Display, Disarming and Pathing

Scope: Baldur's Gate 3 only (release 2023, patches to date). Sources are mostly bg3.wiki (community wiki based on game data), guide sites and player reports. Larian has published nothing that describes the trap system as a whole. Facts and inferences are kept apart below.

## 1. Trap types and how each triggers

### Takeaway
BG3 splits a trap into a **trigger** (a pressure plate, tripwire or proximity zone) and an **effect device** (a vent, mine, gargoyle, statue or rigged object). One trigger can fire a linked "system" of several devices, and firing a system usually drops the game into turn-based mode. Trapped containers trigger when you interact with them, not when you walk past.

### Cited Findings
- Main categories on bg3.wiki: Tripwires ("trigger themselves or nearby traps when crossed"), Blast Mines (explode; Fire damage or Fire plus Poison), Vents (release a cloud, surface or area effect, e.g. Grease, Cloudkill, Sanguine, Stunner), Gargoyle Statues/Heads (attack creatures that enter their area), Marble Plates (activate connected traps or mechanisms), Trapped Objects (chests, doors, bookshelves), Teleporting Traps (move the victim to a set spot; cannot be destroyed or disarmed) — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Traps can be linked so "one trigger" fires several hazards. Triggering a system usually starts Turn-based mode — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- **Marble Plate (pressure plate):** stepping on it presses a hidden mechanism that sets off nearby devices, possibly several at once (gas vents, gargoyle heads). The wiki calls the plate "technically not a trap itself", only an activator. Plates are hidden among ordinary floor slabs but look distinct (heavily chiseled, floral pattern) even before detection. A disarmed plate shows as a broken slab — [bg3.wiki Marble Plate](https://bg3.wiki/wiki/Marble_Plate)
- **Tripwire:** fires when a party member crosses the line while it is armed (2d6 Fire). Often placed beside other traps, so tearing one can set off a chain reaction. Described as "a tugged cord and a reacting device nearby". It is an environmental object with 5 HP and is vulnerable to Fire — [bg3.wiki Tripwire](https://bg3.wiki/wiki/Tripwire)
- **Vents:** "Triggerable Vents work upon stepping on them (or close to them)", or when a nearby trigger element is used. Constantly issuing vents release clouds without stopping and can cause fuel-air explosions with fire traps. Variants: Grease (DC 12 DEX), Poison (DC 11 CON), Toxin, Void (blind plus 2d8 cold) — [bg3.wiki Vent](https://bg3.wiki/wiki/Vent)
- **Proximity Explosive (mine, Zhentarim Hideout):** proximity-triggered with a colour state machine. Green means armed with no one near. Yellow means a target is within about 1.5 m. Red means a target is adjacent, and if it is still red at the start of the Environmental turn it explodes (2d6 Fire, destroys nearby wooden bridges). It "triggers on any party member, character, or creature" — [bg3.wiki Proximity Explosive](https://bg3.wiki/wiki/Proximity_Explosive)
- **Trapped Object:** "interacting with it before the trap is disarmed sets off the trap", which can damage or apply conditions to nearby party members — [bg3.wiki Trapped Object](https://bg3.wiki/wiki/Trapped_Object)
- **Underground Passage example:** a plate camouflaged as rock makes one of three Guardian Statues fire continuous fire bolts — [Sportskeeda](https://sportskeeda.com/esports/how-unlock-treasure-chest-underground-passage-baldur-s-gate-3)

### Inferences
- Trigger shapes in BG3: a **floor tile** (plate), a **line** (tripwire), a **small radius** (vent "on or close to", mine about 1.5 m, gargoyle "area") and **interaction** (trapped object).
- The mine's Environmental-turn check suggests at least some proximity traps resolve on a turn tick in turn-based mode instead of firing instantly.

### Gaps
- I found no exact trigger radii for gargoyles or blast mines, and no full list of glyph or rune traps placed in the world. The Glyph of Warding pages cover the player spell.

## 2. How a detected trap is displayed

### Takeaway
Once detected, a trap gets an **orange highlight or outline** and becomes interactable: hovering shows a "Disarm" prompt and a tooltip. Some traps also show their armed state with colour (the mine's green, yellow and red). I found no source confirming a red trigger-radius circle on the ground for detected traps.

### Cited Findings
- A detected trap "will briefly glow orange". Hovering over it then shows a "Disarm" prompt — [eip.gg](https://eip.gg/bg3/guides/how-to-disarm-traps/)
- On a trapped object, the trap "is revealed by an orange outline" after any party member passes a skill check, usually Perception — [bg3.wiki Trapped Object](https://bg3.wiki/wiki/Trapped_Object)
- The wiki keeps a tooltip image (faded) and an icon for traps such as the Tripwire, which implies a hover tooltip — [bg3.wiki Tripwire](https://bg3.wiki/wiki/Tripwire)
- Mine colour states (green, yellow, red, plus orange when inactive) — [bg3.wiki Proximity Explosive](https://bg3.wiki/wiki/Proximity_Explosive)
- A disarmed trap shows a distinct broken model (cut cord pieces, broken slab, inactive shell pieces). Disarmed vents look almost the same as freshly spotted ones — [bg3.wiki Tripwire](https://bg3.wiki/wiki/Tripwire); [bg3.wiki Vent](https://bg3.wiki/wiki/Vent); [bg3.wiki Marble Plate](https://bg3.wiki/wiki/Marble_Plate)
- Before detection, the trap is invisible or blends into the scenery. Detection is a passive Perception check made when a character comes within range, "each party member makes the check independently". Some traps use Arcana or Investigation instead (DC 15 examples). Dungeon Delver gives Advantage — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Summons (Find Familiar, Mage Hand) can also roll to detect — [eip.gg](https://eip.gg/bg3/guides/how-to-disarm-traps/)

### Inferences
- From memory of play, not sourced: detected trap objects keep a persistent red or orange highlight, and the cursor turns into a disarm hand. Neither claim is sourced, so verify in game before copying.

### Gaps
- No source describes a red outline of the trigger area or radius on the ground. A search came back empty. The red circles mentioned on the wiki glyph pages mark hostile creatures, not trap footprints.
- No source covers minimap markers for traps.

## 3. Disarming

### Takeaway
To disarm, click the detected trap with a character who carries a **Trap Disarm Toolkit** and roll **Sleight of Hand** against a DC (10+ for most, 14–15+ for some). On success the trap is disabled and the kit is kept. On failure **the trap goes off and the kit is consumed**, and you cannot retry with another kit. Since Patch 5 the disarm has been an active, visible dice roll. Thieves' Tools are a separate item, used only for locks.

### Cited Findings
- Success: the trap is deactivated and "the toolkit is not consumed". Failure: the toolkit is consumed and "the trap is triggered". Unlike lockpicking, "a failed check cannot be retried with another toolkit"; a retry costs an Inspiration point — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Toolkit item: single use, Common, 0.2 kg, 25 gp. On failure "the toolkit breaks, and the trap activates" — [bg3.wiki Trap Disarm Toolkit](https://bg3.wiki/wiki/Trap_Disarm_Toolkit)
- Sleight of Hand DC table: 10+ for Tripwire, Vent, Gargoyle Head and Statue, Marble Plate, Trapped Object, Proximity Explosive, Repulsion Mine and Spike Trap. 14 for Dawnbreaker. 15+ for Blast Mine, Trapped Beacon and Alarm Machine. No DC (cannot be disarmed this way) for Teleporting Trap, Gas Pit, Arcane Turret, Boulder Trap and others — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- The plate DC is "minimum DC 10 … can change depending on circumstances". Disarming a plate that triggers a system **deactivates the entire system** — [bg3.wiki Marble Plate](https://bg3.wiki/wiki/Marble_Plate)
- The toolkit must be in the **disarming character's** inventory. Clicking the trap makes the character walk up, then a Sleight of Hand check appears — [eip.gg](https://eip.gg/bg3/guides/how-to-disarm-traps/)
- Toolkit "+1 bonus": eip.gg says the kit gives +1 — [eip.gg](https://eip.gg/bg3/guides/how-to-disarm-traps/). The bg3.wiki Sleight of Hand and Toolkit pages do not mention a +1 — [bg3.wiki Sleight of Hand](https://bg3.wiki/wiki/Sleight_of_Hand). Unconfirmed.
- Proficiency: Sleight of Hand (DEX) proficiency adds the proficiency bonus. Charlatan and Urchin backgrounds give it, and Bard, Rogue and Ranger (Urban Tracker) can pick it. Advantage comes from Gloves of Thievery, Cat's Grace, Elixir of Halfling Luck and others. Disadvantage comes from Hex, Bestow Curse, Drunk and others — [bg3.wiki Sleight of Hand](https://bg3.wiki/wiki/Sleight_of_Hand)
- Thieves' Tools are for lockpicking (Sleight of Hand) and the Trap Disarm Toolkit is for traps; BG3 has no separate tool proficiency — [bg3.wiki Sleight of Hand](https://bg3.wiki/wiki/Sleight_of_Hand); [Steam discussion via search](https://steamcommunity.com/app/1086940/discussions/1/3808408963762997096)
- Patch 5: "Picking locks and disarming traps are now active rolls" — [Fextralife Patch 5](https://baldursgate3.wiki.fextralife.com/Patch+5+Fixes)
- Trapped objects use the same Sleight of Hand plus toolkit flow, and the object works normally afterwards — [bg3.wiki Trapped Object](https://bg3.wiki/wiki/Trapped_Object)

### Inferences
- Before Patch 5 the disarm roll appears to have been automatic or passive. The note's wording suggests that, but I found no description of the old behaviour.

### Gaps
- I could not confirm the exact DC shown in the roll UI for each trap, or whether the "circumstances" that change the DC are act or level scaling.

## 4. Pathfinding, followers, enemies and pushing things onto traps

### Takeaway
Player reports say characters **do path around traps that are already revealed** when a move order is issued. If a trap is spotted **mid-walk**, though, followers don't re-plan their route and often walk into it. Undetected traps are not avoided. Companions who take trap damage lose approval. Mines and plates react to any creature, so enemies and NPCs can set them off.

### Cited Findings
- A Reddit commenter (Aug 2024) said companions avoid traps, but if a trap is detected after the move order, they won't re-plan their path. Stopping and re-issuing the move makes them path around all revealed traps — [r/BaldursGate3 thread via search snippet](https://lr.sudovanilla.org/r/BaldursGate3/comments/1esoef2/this_happens_literally_every_time/li7r7yw/?context=3) (player report; the page did not load directly)
- Contrary report: "your companions won't walk around traps already detected". This is an Attack of the Fanboy guide that may date from Early Access. There is no auto-pause on detection; the workaround is Shift+Space (turn-based mode) and then G to ungroup — [Attack of the Fanboy](https://attackofthefanboy.com/guides/avoid-baldurs-gate-3s-frustrating-traps-system-using-this-simple-command/)
- Approval: Shadowheart lost 10 approval (100 → 90) after the party regrouped and "came running towards me and set off all the firework traps" in a basement. A test with Wyll also cost 10 approval (Nov 17 2023) — [Dexerto](https://dexerto.com/baldurs-gate/baldurs-gate-3-players-shocked-to-learn-companions-dont-like-being-led-through-traps-2389388)
- A Steam post (June 2024) asked whether losing approval when a companion or summon triggers a spotted trap is intended — [Steam](https://steamcommunity.com/app/1086940/discussions/0/4349995730779105997) (search snippet)
- The Proximity Explosive "triggers on any party member, character, or creature" — [bg3.wiki Proximity Explosive](https://bg3.wiki/wiki/Proximity_Explosive)
- Gargoyle statues attack "creatures that enter their area", wording that is not party-specific — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Guides list shoving an enemy into a trap as a valid tactic, "a little fiddly in terms of logistics". Shove distance depends on Strength and target weight — [TheGamer](https://www.thegamer.com/baldurs-gate-3-shove/); [Scalacube](https://scalacube.com/blog/baldurs-gate-3/best-use-of-shove-in-baldurs-gate-3)
- Placing or throwing a heavy enough object on a vent opening blocks its effect, but only while the object stays there. **Minor Illusion can set off a trap** — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps); [bg3.wiki Vent](https://bg3.wiki/wiki/Vent)
- Players report that party AI won't walk through areas that hurt it, such as lava (player claim) — [Steam via search](https://steamcommunity.com/app/1086940/discussions/0/3819669231698948729/?ctp=2)

### Inferences
- Taken together: the pathfinder treats *revealed* trap volumes as costly or blocked, but routes are computed once per order and not refreshed when a trap is revealed. Formation followers who move to catch up after the leader stops seem to be the main way traps get set off (the Shadowheart case).
- Whether shoving or throwing an *object* onto a plate fires it (pressure by weight) is not sourced. The vent-blocking rule shows objects interact with vent openings, but that is suppression, not triggering.

### Gaps
- No official Larian statement or patch note on trap-aware pathing was found.
- I found no source on whether hostile enemies path around traps they know about, or how enemy-triggered traps behave on a tripwire or plate specifically (only the proximity mine wording covers "any creature").

## 5. Triggers vs traps, levers, trapped containers, destroying traps

### Takeaway
Plates and tripwires are triggers wired to separate devices. Disarming the trigger disables the whole linked system. Many systems also have a world lever or button that turns them off. Traps can be destroyed with attacks (they have HP and resistances), blocked with heavy objects, or set off from range. Trapped containers are disarmed the same way, and some can be destroyed along with their contents.

### Cited Findings
- Other ways to deal with traps: use a nearby interaction or mechanism, destroy the trap with attacks, block it with a heavy object, or set it off with Minor Illusion — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Lever example: in the Zhentarim Hideout, a button controls the mine system, and "pressing it a second time deactivates the whole system" — [bg3.wiki Proximity Explosive](https://bg3.wiki/wiki/Proximity_Explosive)
- Traps have HP: Tripwire 5 HP (Fire vulnerable); Proximity Explosive 5 HP (Bludgeoning and Fire vulnerable) — [bg3.wiki Tripwire](https://bg3.wiki/wiki/Tripwire); [bg3.wiki Proximity Explosive](https://bg3.wiki/wiki/Proximity_Explosive)
- Disarming a plate deactivates the whole system it feeds — [bg3.wiki Marble Plate](https://bg3.wiki/wiki/Marble_Plate)
- "Some trapped containers can be destroyed along with their contents" — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)
- Rigged Fireworks count as an effect triggered by tripwires, not as a trap themselves — [bg3.wiki Trap](https://bg3.wiki/wiki/Traps)

### Inferences
- Design pattern: trigger node, then a system of N effect nodes, with optional off-switches (a lever or the disarmed trigger). Each effect node is also a destructible world object.

### Gaps
- I found no complete list of trap systems that have levers.

## 6. Jumping and stealth interactions

### Takeaway
Jumping over a pressure plate or tripwire is a recommended, working tactic. I found nothing showing that crouching or stealth stops a trap from triggering. Stealth matters only through detection and positioning.

### Cited Findings
- In the Toll House basement, a guide says to "use the Jump action to hop over" the pressure plate just past the secret chamber entrance — [Sportskeeda](https://sportskeeda.com/esports/baldur-s-gate-3-how-solve-stone-chair-puzzle-toll-house-basement)
- General: jumping "can jump over traps or fires" (Z key, radial range shown) — [Gamepressure](https://www.gamepressure.com/baldurs-gate-iii/how-to-and-what-for-jump/zeda36)
- One guide recommends controlling a single character alone through trap areas and watching each step — [Sportskeeda](https://sportskeeda.com/esports/how-unlock-treasure-chest-underground-passage-baldur-s-gate-3)

### Inferences
- Plates and tripwires seem to trigger on ground contact or path crossing, which jump arcs skip. Proximity-radius traps (mines, gargoyles) would likely still trigger if the landing point is inside the radius.

### Gaps
- No source confirms whether crouching or sneaking changes trap triggering. None confirms whether a jump arc that passes over a proximity mine's radius sets it off.
