# Crime (ownership, theft)

**Files:** systems/crime_system/owned.gd, crime_manager.gd, return_stolen_effect.gd, holds_stolen_prerequisite.gd, can_bribe_prerequisite.gd, pay_bribe_effect.gd, can_be_arrested_prerequisite.gd, trespass_area.gd, jail.gd, jail_door.gd, jail_cell.tscn; data/dialogue/crime.dlg; ui/cursors/steal_hand.svg. Touches item_instance.gd, item_tooltip.gd, interactable_highlight.gd, click_feedback.gd, ground_click_target.gd, movable_prop.gd, corpse.gd, breakable.gd; the crime callers pick_up_interaction.gd, pick_lock_interaction.gd, prop_drag.gd, throw_ability.gd, pickpocket_interaction.gd; detection_manager.gd (`sees`, `notices`); unit_pockets.gd (`put`); barks.gd (pools `thief`, `trespass`, `guards`); round_clock.gd (`turn_passed`); damage_effect.gd, gear_damage_effect.gd, st_damage_effect.gd, area_damage_effect.gd (`Breakable.struck_by`).
**Autoloads owned:** CrimeManager (crime_manager.gd).

## Purpose
BG3's ownership model (reports/BG3 ownership theft and crime.md, approved 2026-12-10 as batch 1): a thing can belong to one character, and laying hands on it is a crime when that character is not in the party. This doc covers who owns what, how it is shown, which acts are crimes and who sees them, the confrontation when someone does, and an owner noticing an unseen theft later and forgetting it. Batch 2 (approved 2026-12-10): content owners, a minor bribe, killing the owner clears the crime, trespass, and BG3-style guards with a jail, starting in the quarry (user: "start at the quarry with a jail"); no other penalties. Not built: Deception, fines, faction-wide ownership.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Owner of a prop, door, container, corpse, or a unit's future corpse | `Owned.owner_id` (owned.gd), a child node named "Owned" | yes: WorldManager's per-child save for InteractableProp (child name `Owned`); `MovableProp.save_state` key `owner`; Corpse record key `owner` |
| Owner of a loose item | `ItemInstance.owner_id` | yes: item dict key `owner` (ground_items records carry it) |
| Taken from whom | `ItemInstance.stolen_from` | yes: item dict key `stolen_from` |
| The owner's people let the party off once | FlagManager flag `crime_warned_<owner_id>` (`CrimeManager.warn`) | yes: FlagManager |
| Who is serving a sentence, and the time left | `Jail.prisoner`, `Jail._left` (jail.gd) | no: a load finds the cell door open |
| Whether a cell door is open | `JailDoor.is_open` (jail_door.gd) | no: as authored (open) |

Owners are named by `persistent_id` (one character; a group's things belong to one of its people). Party ids: a Unit's `persistent_id`, a travelling Character's `body_state["id"]` (`Owned.is_party_id`).

## Derived / cached state
- `CrimeManager._watched` / `_watched_by` / `_watched_owner`: the stash open now (StashManager.stash_opened), whose `item_removed` is listened to; cleared on stash_closed.
- `CrimeManager._searching`: owner_id -> {owner, what, noticed, rounds_left}, owners who will notice or are searching; not saved (a load forgets the search).
- `CrimeManager._summoned`: a guard on the way to a crime {guard, criminal, owner_id, t, repath}; not saved.
- `CrimeManager._confronting`: the confrontation going on now {conversation, witness, criminal, owner_id}; cleared when it ends (not saved: a load ends it).

None else. `Owned.forbidden(node)` is computed each time: has an owner, the owner is not in the party, and the node is not a living Unit (Owned on a unit names whose its corpse will be).

## Public surface
- **Calls in:** `Owned.find_on`, `owner_of` (reads an `instance` ItemInstance first, else the Owned child), `set_owner_of` (adds the child when needed; an empty id adds nothing), `forbidden`, `is_party_id`, `unit_with_id`.
- **Hand-offs:** a corpse takes the dead unit's Owned (`Corpse._leave_now`); a broken owned container gives its owner to every item that spills (`Breakable` spill loop), unless the item already has one; copies (`ItemInstance.copy`) keep both fields.
- **Shown:** Alt (`InteractableHighlight`) outlines a forbidden thing red (`OWNED_COLOR`) and its label pale red (`OWNED_LABEL_COLOR`) instead of yellow/white. The cursor over a forbidden interactable is the red hand (`ClickFeedback.STEAL_CURSOR`, the HELP shape re-skinned with steal_hand.svg in `ClickFeedback._ready`, hotspot 11,3) instead of the pointing hand (`GroundClickTarget._cursor_shape`). No confirm prompt (BG3 has none). The item tooltip shows a red "Stolen" line when `stolen_from` is set.
- **Crimes (CrimeManager):** `laid_hands(kind, criminal, thing)` reports a crime against a forbidden thing; `commit(kind, criminal, owner_id, what)` is the crime itself (no-op unless the criminal is in the party and the owner is not); `took_item(criminal, item, owner_id)` for a loose item into the bag; `mark_stolen(item, owner_id)` sets `stolen_from` and clears the owner. Kinds and callers:
  - THEFT: picking up an owned ground item (PickUpInteraction), carrying an owned prop off (PickUpInteraction._carry), taking from an open owned stash (`_on_stash_item_removed`: the item's own owner, else the stash holder's).
  - DESECRATE: the same on an owned corpse (carried off, or robbed through its stash).
  - LOCKPICK: starting to pick an owned lock (PickLockInteraction.execute).
  - MOVE: dropping a dragged owned prop (PropDrag.drop), throwing an owned thing from the world (ThrowAbility.launched).
  - BREAK: an owned breakable breaks (Breakable.break_apart) and the last party member to hit it or set it off is blamed (`Breakable.struck_by` from the damage effects and a thrown prop's landing; `_blame` from fire).
  - Pickpocketing: a lift marks the item stolen (`mark_stolen`); a caught lift (PickpocketInteraction.caught) goes to `react` with the victim as witness and owner.
- **Witnesses (`witnesses_of`):** living units in the criminal's world who are the owner or of the owner's faction, not in the party, not asleep, downed or in combat, and who spot the criminal by `DetectionManager.sees` (the same cone, range, line of sight, darkness, invisibility and Stealth contest as noticing). Each witness becomes aware of the criminal (`DetectionManager.notices`). The log says who saw, or that nobody did.
- **Caught (`react(witness, criminal, owner_id)`, deferred from `commit` so the stash or pickpocket window closes first):** the witness who speaks is the owner if they saw, else the first witness. If the owner's people already warned the party (`is_warned`), it is a fight (`fight`: the TriggerCombatEffect escalation, witness the instigator). Otherwise `confront` closes any open stash and opens data/dialogue/crime.dlg at `crime_caught` ("npc" the witness, "player" the criminal). Answers: give it back (only while the bag holds something stolen from the owner, `holds_stolen`; effect `return_stolen` = `give_back`, which puts every such item in the owner's pockets, or the witness's, as theirs again), Persuasion, a bribe (only with the gold, `can_bribe`; effect `pay_bribe`, the price shown on the choice: `bribe_price()` = BRIBE_FLOOR 10 gold, or the value of the stolen goods held if more; the goods stay in the bag), Intimidation, or "Make me." A conversation that ends on a node starting `crime_let_go` warns (`warn`); any other ending, including walking off or a failed check, is a fight. A seen lockpick stops the picking (PickLockInteraction does not open the screen).
- **Noticing later:** a THEFT nobody saw, not from a container (`commit`'s `from_container`, set by the stash path), makes the owner, if alive and in the thief's world, notice it on their next quiet turn (`RoundClock.turn_passed`, 0-6 s): bark `thief` (WARNING), log "finds the X gone". They then look out for `SEARCH_ROUNDS` (5) more rounds, 30 s: every `SEARCH_LOOK_SECONDS` (0.5 s) and on each turn, a party member they `sees` while the party bag holds something stolen from them is caught (`react`, so the confrontation or, if warned, a fight); otherwise they give up ("gives up looking"). Another unseen theft from them while searching restarts the count. `is_searching(owner_id)`.
- **Witnesses dying (`_on_unit_died`, every Unit's `died` hooked through `node_added`):** a dead non-party unit's search ends and the warning it gave (`crime_warned_<its persistent_id>`) is cleared: killing the owner clears the crime. Killing them where others see is its own crime through the ordinary attack escalation (`attacked_non_hostile_unit`), not through CrimeManager. Other unseen crimes (lockpick, move, break, a container) are never noticed.
- **Dialogue words:** `return_stolen` (ReturnStolenEffect), `holds_stolen` (HoldsStolenPrerequisite); both act on the confrontation going on now.
- **Trespass (TrespassArea, trespass_area.gd):** a Node3D box (`size`, centred, in its own axes) belonging to `owner_id`. Every LOOK_SECONDS (0.5 s), `look()` checks each living party member inside and out of combat against `CrimeManager.witnesses_of(member, owner_id)` (so sneaking past unseen works). The first time someone sees them, the witness barks `trespass`, notices them and the log says so. Still inside and seen GRACE_ROUNDS (2) rounds, 12 s, later, the witness attacks (`CrimeManager.fight`). Leaving, or dying, forgets the warning. Not saved. `has_warned(unit)`, `contains(point)`. In the quarry: TrespassCampStore, the camp's store corner, owner `goblin_quarry_guard_gate`.
- **Guards and the jail (Jail, jail.gd; JailDoor, jail_door.gd; jail_cell.tscn):** a Jail (group `jails`) keeps order for `owner_ids`, with `guard_ids` its guards. In `react`, where `Jail.for_owner` finds one and the witness isn't a guard (`is_guard`), the witness barks `guards` and the nearest free guard within GUARD_REACH (40 m, `guard_near`) walks to the criminal (`_send_guard`; re-pathed each second); within GUARD_TALK_REACH (3 m), or after GUARD_COME_SECONDS (15 s) wherever they are, the guard confronts instead of the witness. The guard gone, fighting or the criminal fighting drops it. With no free guard the witness confronts as before. In the confrontation, `can_be_arrested` (CanBeArrestedPrerequisite, `CrimeManager.can_be_arrested`) offers "I'll come quietly" in `caught` and in `refused`; ending on a node starting `crime_arrested` calls `arrest`, which is `Jail.imprison`: behind a fade (`WorldManager.behind_black`) the criminal is put in the Cell (`nearest_valid_point`), everything the bag holds stolen from the jail's owners goes into the EvidenceChest (a locked_chest owned by `goblin_quarry_guard_gate`, so taking it back is theft), the cell door shuts and locks (`shut_and_lock`), and the owners are forgiven (`CrimeManager.forgive`: warning and search cleared). After SENTENCE_ROUNDS (10) rounds, 60 s, `serve_out` unlocks the door, which swings open (`Lock.unlocked` -> `JailDoor.open`) and re-bakes the nav grid over its swing. Picking the door's lock (it has no owner, so no crime) gets out sooner; the sentence then ends quietly. "Make me." stays a fight. In the quarry: JailCell at (63, 2.99, -14) by the camp gate, owners `goblin_quarry_guard_gate` and `goblin_quarry_watchman`, guards the gate guard and the fire guard.
- **Signals:** `CrimeManager.crime_committed(crime)`, crime = {kind, criminal, owner_id, what, witnesses}.

## Depends on
PartyManager.everyone() (party ids), PartyManager.inventory (give back), Conversations / TalkInteraction.start (the confrontation), FlagManager (warned), CombatManager + FactionRelations (the fight), UnitQuery.all_units (unit_with_id), UnitQuery.living_units + DetectionManager.sees (witnesses), StashManager signals, WorldManager child save (props), MovableProp/Corpse save code.

## Assumptions and invariants
- Items never merge into stacks, so a stolen tag can't leak onto a clean copy.
- An item's owner is cleared and `stolen_from` set when it is taken (`CrimeManager.mark_stolen`), seen or not.
- Only the party commits crimes; NPCs moving NPCs' things is not tracked.
- A witness must be able to see the criminal now. Done unseen, only a theft in the open is noticed later, and only by the owner; it costs the party nothing unless the owner spots them still holding the goods.

## Lifecycle
Authored in the inspector (add an Owned child, set owner_id). Saved with the area; new game resets with the area scenes.

Authored owners in content: the goblin quarry's town props (MovableBox, QuarryCrate, QuarryBarrel, both oil barrels, LockedChest) belong to `goblin_quarry_watchman`; the human camp's supply crates (RaidCrateGate1-4, RaidCrateStore1-4, RaidCrateFire) to `goblin_quarry_guard_gate`. Both are townsfolk, so the watchman and every camp guard witness for each other. The goblin camp's crates, the hidden stash and the reading crate by the party spawn have no owner.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | No content owns anything yet: who owns what is the user's call | — | FIXED (quarry owners, Lifecycle) |
| 2 | A seen crime only makes the witness aware; nobody confronts yet | crime_manager.gd `commit` | FIXED (`react`) |
| 4 | Warned is per owner and forgotten only when the owner dies; no penalties beyond the bribe (user: "no penalties, keep it simple") | crime_manager.gd `warn`, `_on_unit_died` | BY DESIGN |
| 5 | A crime seen while a conversation or fight is already on is not confronted | crime_manager.gd `react` | NEW |
| 6 | A searching owner does not walk about looking (BG3's NPCs do); they only watch from where they stand | crime_manager.gd `_look_for_thief` | NEW |
| 7 | SEARCH_ROUNDS = 5 (30 s) is a placeholder: the user's call | crime_manager.gd | NEW |
| 8 | A TrespassArea is invisible in the editor (no gizmo) and shown nowhere in game; BG3 shows nothing either beyond the warning | trespass_area.gd | BY DESIGN |
| 9 | Whether any camp guard can see TrespassCampStore from their post is unchecked (needs a look in the editor) | goblin_quarry.tscn TrespassCampStore | NEW |
| 10 | A sentence and the cell door are not saved: a save and load mid-sentence lets the prisoner out | jail.gd, jail_door.gd | NEW |
| 11 | The cell was placed by a headless flat-ground probe, never looked at: walls, door swing and the evidence chest need a look in the editor | goblin_quarry.tscn JailCell | NEW |
| 12 | Other party members are not taken in; only the one confronted serves time, and the rest can open the door at once by picking it | jail.gd `imprison` | NEW |
| 13 | SENTENCE_ROUNDS = 10 and the guard's 15 s are placeholders: the user's call | jail.gd, crime_manager.gd | NEW |
| 3 | Fire, a trap or a blast with no party member to blame breaks owned things without a crime | breakable.gd `break_apart` | BY DESIGN |

## Tests
- tests/interaction/test_crime.gd: a stolen item keeps `stolen_from` through to_dict/from_dict; the owner witnesses and a stranger of another faction doesn't; a seen theft opens the confrontation; giving it back returns the item and warns; a second seen crime while warned is a fight; the bribe costs the floor or the goods' worth, keeps the goods and warns; killing the owner clears the warning; a trespasser seen in a TrespassArea is warned, then fought after the grace; an unseen theft is noticed on the owner's next turn, forgotten after SEARCH_ROUNDS, and a searching owner who turns to see the thief confronts them; where a Jail keeps order the owner calls a guard, who does the talking, and coming quietly locks the thief in the cell with the goods in the evidence chest, forgiven, until the sentence ends and the door opens. Sabotage-checked (no-op `give_back` and `is_warned` → 3 red; no countdown, no notice, no react from the search → each its check red; no gold spent, no flag cleared on death → 2 red; no warning, no fight in TrespassArea → 2 red; no guard sent, no evidence kept, the door kept shut at the end of the sentence → each its check red).
- tests/interaction/test_pickpocket.gd: a lost lift is confronted, and walking off is a fight.
