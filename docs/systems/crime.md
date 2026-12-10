# Crime (ownership, theft)

**Files:** systems/crime_system/owned.gd, crime_manager.gd, return_stolen_effect.gd, holds_stolen_prerequisite.gd; data/dialogue/crime.dlg; ui/cursors/steal_hand.svg. Touches item_instance.gd, item_tooltip.gd, interactable_highlight.gd, click_feedback.gd, ground_click_target.gd, movable_prop.gd, corpse.gd, breakable.gd; the crime callers pick_up_interaction.gd, pick_lock_interaction.gd, prop_drag.gd, throw_ability.gd, pickpocket_interaction.gd; detection_manager.gd (`sees`, `notices`); unit_pockets.gd (`put`); damage_effect.gd, gear_damage_effect.gd, st_damage_effect.gd, area_damage_effect.gd (`Breakable.struck_by`).
**Autoloads owned:** CrimeManager (crime_manager.gd).

## Purpose
BG3's ownership model (reports/BG3 ownership theft and crime.md, approved 2026-12-10 as batch 1): a thing can belong to one character, and laying hands on it is a crime when that character is not in the party. This doc covers who owns what, how it is shown, which acts are crimes and who sees them, and the confrontation when someone does. Noticing and forgetting are added by a later commit of the batch. Not built (open questions): Deception, bribes, guards/jail/bounties, trespass, faction-wide ownership.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Owner of a prop, door, container, corpse, or a unit's future corpse | `Owned.owner_id` (owned.gd), a child node named "Owned" | yes: WorldManager's per-child save for InteractableProp (child name `Owned`); `MovableProp.save_state` key `owner`; Corpse record key `owner` |
| Owner of a loose item | `ItemInstance.owner_id` | yes: item dict key `owner` (ground_items records carry it) |
| Taken from whom | `ItemInstance.stolen_from` | yes: item dict key `stolen_from` |
| The owner's people let the party off once | FlagManager flag `crime_warned_<owner_id>` (`CrimeManager.warn`) | yes: FlagManager |

Owners are named by `persistent_id` (one character; a group's things belong to one of its people). Party ids: a Unit's `persistent_id`, a travelling Character's `body_state["id"]` (`Owned.is_party_id`).

## Derived / cached state
- `CrimeManager._watched` / `_watched_by` / `_watched_owner`: the stash open now (StashManager.stash_opened), whose `item_removed` is listened to; cleared on stash_closed.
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
- **Caught (`react(witness, criminal, owner_id)`, deferred from `commit` so the stash or pickpocket window closes first):** the witness who speaks is the owner if they saw, else the first witness. If the owner's people already warned the party (`is_warned`), it is a fight (`fight`: the TriggerCombatEffect escalation, witness the instigator). Otherwise `confront` closes any open stash and opens data/dialogue/crime.dlg at `crime_caught` ("npc" the witness, "player" the criminal). Answers: give it back (only while the bag holds something stolen from the owner, `holds_stolen`; effect `return_stolen` = `give_back`, which puts every such item in the owner's pockets, or the witness's, as theirs again), Persuasion, Intimidation, or "Make me." A conversation that ends on a node starting `crime_let_go` warns (`warn`); any other ending, including walking off or a failed check, is a fight. A seen lockpick stops the picking (PickLockInteraction does not open the screen).
- **Dialogue words:** `return_stolen` (ReturnStolenEffect), `holds_stolen` (HoldsStolenPrerequisite); both act on the confrontation going on now.
- **Signals:** `CrimeManager.crime_committed(crime)`, crime = {kind, criminal, owner_id, what, witnesses}.

## Depends on
PartyManager.everyone() (party ids), PartyManager.inventory (give back), Conversations / TalkInteraction.start (the confrontation), FlagManager (warned), CombatManager + FactionRelations (the fight), UnitQuery.all_units (unit_with_id), UnitQuery.living_units + DetectionManager.sees (witnesses), StashManager signals, WorldManager child save (props), MovableProp/Corpse save code.

## Assumptions and invariants
- Items never merge into stacks, so a stolen tag can't leak onto a clean copy.
- An item's owner is cleared and `stolen_from` set when it is taken (`CrimeManager.mark_stolen`), seen or not.
- Only the party commits crimes; NPCs moving NPCs' things is not tracked.
- A witness must be able to see the criminal now: a crime done unseen stays unseen (noticing later is the noticing commit).

## Lifecycle
Authored in the inspector (add an Owned child, set owner_id). Saved with the area; new game resets with the area scenes.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | No content owns anything yet: who owns what is the user's call | — | NEW |
| 2 | A seen crime only makes the witness aware; nobody confronts yet | crime_manager.gd `commit` | FIXED (`react`) |
| 4 | Warned is per owner, never forgotten, and talking down costs nothing (BG3 has fines/penalties per crime): open question | crime_manager.gd `warn` | NEW |
| 5 | A crime seen while a conversation or fight is already on is not confronted | crime_manager.gd `react` | NEW |
| 3 | Fire, a trap or a blast with no party member to blame breaks owned things without a crime | breakable.gd `break_apart` | BY DESIGN |

## Tests
- tests/interaction/test_crime.gd: a stolen item keeps `stolen_from` through to_dict/from_dict; the owner witnesses and a stranger of another faction doesn't; a seen theft opens the confrontation; giving it back returns the item and warns; a second seen crime while warned is a fight. Sabotage-checked (no-op `give_back` and `is_warned` → 3 red).
- tests/interaction/test_pickpocket.gd: a lost lift is confronted, and walking off is a fight.
