# Crime (ownership, theft)

**Files:** systems/crime_system/owned.gd, crime_manager.gd; ui/cursors/steal_hand.svg. Touches item_instance.gd, item_tooltip.gd, interactable_highlight.gd, click_feedback.gd, ground_click_target.gd, movable_prop.gd, corpse.gd, breakable.gd; the crime callers pick_up_interaction.gd, pick_lock_interaction.gd, prop_drag.gd, throw_ability.gd, pickpocket_interaction.gd; detection_manager.gd (`sees`, `notices`); damage_effect.gd, gear_damage_effect.gd, st_damage_effect.gd, area_damage_effect.gd (`Breakable.struck_by`).
**Autoloads owned:** CrimeManager (crime_manager.gd).

## Purpose
BG3's ownership model (reports/BG3 ownership theft and crime.md, approved 2026-12-10 as batch 1): a thing can belong to one character, and laying hands on it is a crime when that character is not in the party. This doc covers who owns what, how it is shown, and which acts are crimes and who sees them. Confrontation, noticing and forgetting are added by later commits of the batch. Not built (open questions): Deception, bribes, guards/jail/bounties, trespass, faction-wide ownership.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Owner of a prop, door, container, corpse, or a unit's future corpse | `Owned.owner_id` (owned.gd), a child node named "Owned" | yes: WorldManager's per-child save for InteractableProp (child name `Owned`); `MovableProp.save_state` key `owner`; Corpse record key `owner` |
| Owner of a loose item | `ItemInstance.owner_id` | yes: item dict key `owner` (ground_items records carry it) |
| Taken from whom | `ItemInstance.stolen_from` | yes: item dict key `stolen_from` |

Owners are named by `persistent_id` (one character; a group's things belong to one of its people). Party ids: a Unit's `persistent_id`, a travelling Character's `body_state["id"]` (`Owned.is_party_id`).

## Derived / cached state
- `CrimeManager._watched` / `_watched_by` / `_watched_owner`: the stash open now (StashManager.stash_opened), whose `item_removed` is listened to; cleared on stash_closed.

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
  - Pickpocketing: a lift marks the item stolen (`mark_stolen`); a caught lift is PickpocketInteraction.caught (the confrontation commit changes it).
- **Witnesses (`witnesses_of`):** living units in the criminal's world who are the owner or of the owner's faction, not in the party, not asleep, downed or in combat, and who spot the criminal by `DetectionManager.sees` (the same cone, range, line of sight, darkness, invisibility and Stealth contest as noticing). Each witness becomes aware of the criminal (`DetectionManager.notices`). The log says who saw, or that nobody did.
- **Signals:** `CrimeManager.crime_committed(crime)`, crime = {kind, criminal, owner_id, what, witnesses}.

## Depends on
PartyManager.everyone() (party ids), UnitQuery.all_units (unit_with_id), UnitQuery.living_units + DetectionManager.sees (witnesses), StashManager signals, WorldManager child save (props), MovableProp/Corpse save code.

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
| 2 | A seen crime only makes the witness aware; nobody confronts yet | crime_manager.gd `commit` | NEW (confrontation commit) |
| 3 | Fire, a trap or a blast with no party member to blame breaks owned things without a crime | breakable.gd `break_apart` | BY DESIGN |

## Tests
Added with the crime commits.
