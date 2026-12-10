# Crime (ownership, theft)

**Files:** systems/crime_system/owned.gd; ui/cursors/steal_hand.svg. Touches item_instance.gd, item_tooltip.gd, interactable_highlight.gd, click_feedback.gd, ground_click_target.gd, movable_prop.gd, corpse.gd, breakable.gd.
**Autoloads owned:** none yet (CrimeManager comes with the crime commits).

## Purpose
BG3's ownership model (reports/BG3 ownership theft and crime.md, approved 2026-12-10 as batch 1): a thing can belong to one character, and laying hands on it is a crime when that character is not in the party. This doc covers who owns what and how it is shown. Witnesses, confrontation, noticing and forgetting are added by later commits of the batch. Not built (open questions): Deception, bribes, guards/jail/bounties, trespass, faction-wide ownership.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Owner of a prop, door, container, corpse, or a unit's future corpse | `Owned.owner_id` (owned.gd), a child node named "Owned" | yes: WorldManager's per-child save for InteractableProp (child name `Owned`); `MovableProp.save_state` key `owner`; Corpse record key `owner` |
| Owner of a loose item | `ItemInstance.owner_id` | yes: item dict key `owner` (ground_items records carry it) |
| Taken from whom | `ItemInstance.stolen_from` | yes: item dict key `stolen_from` |

Owners are named by `persistent_id` (one character; a group's things belong to one of its people). Party ids: a Unit's `persistent_id`, a travelling Character's `body_state["id"]` (`Owned.is_party_id`).

## Derived / cached state
None. `Owned.forbidden(node)` is computed each time: has an owner, the owner is not in the party, and the node is not a living Unit (Owned on a unit names whose its corpse will be).

## Public surface
- **Calls in:** `Owned.find_on`, `owner_of` (reads an `instance` ItemInstance first, else the Owned child), `set_owner_of` (adds the child when needed; an empty id adds nothing), `forbidden`, `is_party_id`, `unit_with_id`.
- **Hand-offs:** a corpse takes the dead unit's Owned (`Corpse._leave_now`); a broken owned container gives its owner to every item that spills (`Breakable` spill loop), unless the item already has one; copies (`ItemInstance.copy`) keep both fields.
- **Shown:** Alt (`InteractableHighlight`) outlines a forbidden thing red (`OWNED_COLOR`) and its label pale red (`OWNED_LABEL_COLOR`) instead of yellow/white. The cursor over a forbidden interactable is the red hand (`ClickFeedback.STEAL_CURSOR`, the HELP shape re-skinned with steal_hand.svg in `ClickFeedback._ready`, hotspot 11,3) instead of the pointing hand (`GroundClickTarget._cursor_shape`). No confirm prompt (BG3 has none). The item tooltip shows a red "Stolen" line when `stolen_from` is set.
- **Signals:** none.

## Depends on
PartyManager.everyone() (party ids), UnitQuery.all_units (unit_with_id), WorldManager child save (props), MovableProp/Corpse save code.

## Assumptions and invariants
- Items never merge into stacks, so a stolen tag can't leak onto a clean copy.
- An item's owner is cleared and `stolen_from` set when it is taken (crime commits).

## Lifecycle
Authored in the inspector (add an Owned child, set owner_id). Saved with the area; new game resets with the area scenes.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| 1 | No content owns anything yet: who owns what is the user's call | — | NEW |

## Tests
Added with the crime commits.
