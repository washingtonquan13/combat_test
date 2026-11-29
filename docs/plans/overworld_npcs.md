# Plan: talking NPCs on the world map

Status: APPROVED 2026-11-29 ("The plan is a go") and BUILT. See "As
built" at the end for what differs from the design below.

## What you asked for

- **Look:** an icon, like the party's spinning overworld icon.
- **Talk:** "It should work like negotiation. No camera or view change."
  A panel opens over the map. There's no camera cut and no stand-ins.
- **Who:** fixed spots. Authored NPCs stand at set places and each one has
  its own dialogue file.
- **Where:** the first NPC is "someone right next to the quarry", by the
  goblin_quarry door in `world/tile_overworld.tscn`. The tile overworld
  is the live map; `world/overworld.tscn` is deprecated and gets nothing.
- **Colour:** NPCs are green. The party's icon is now one fixed blue,
  with spin alone telling alignment (built, e978da41), and chasers stay
  red. So the three colours mean party, NPC and hostile, and nothing
  else.

## What the code already gives us

- **The marker pattern.** `OverworldDoor` is an Area3D:
  - the active avatar entering it registers it with the `interact_prompt`;
  - Space calls `activate()`;
  - it re-offers itself on `WorldManager.world_focused`.
- **The icon.** `person_icon_v4` on a SpinPivot. Encounter chasers already
  reuse it with their own colour.
- **The conversation engine is body-free in its middle.** Trees, flags and
  choices don't need bodies. Only the cast lookups at the edges assume a
  Unit (`as Unit`), and on the map the party is only `Character` nodes in
  `PartyGroup.characters`.
- **A new presentation gets "no camera change" for free.** The 3D
  presenters (gaze, staging, stand-ins, overlay) skip anything that isn't
  `&"dialogue"`. GameMode maps any other presentation to
  `Mode.DIALOGUE` (`game_mode.gd:100`), and nothing keyed on DIALOGUE
  moves the camera. The reviewer checked this.
- **Skill maths already takes a Character.**
  `SkillCalculator.get_skill_level(character, ...)` does, and
  `Unit.roll_vs` only forwards to `SuccessRoll.roll_vs`.

## The gaps (each one checked against the code)

### Gap A. Rules-side cast readers assume a Unit

All of these must work with a Character:

- **Prerequisites.** `PrerequisiteRule.is_satisfied_in` does
  `cast.get("player") as Unit` (`prerequisite_rule.gd:28`). Below it:
  - `passive_skill_prerequisite` (`.character`, `.roll_vs`);
  - `skill_prerequisite`;
  - `alignment_prerequisite` (`alignment_category()`);
  - `attribute_prerequisite` (`get_attribute_value`).

  This path is live: `[passive Insight]` in townsperson.dlg uses it, and
  so does choosing a root.
- **`DialogueChoice`:**
  - `:60` reads the actor;
  - `:62` calls `actor.apply_alignment_tag`, which Character only has
    through `alignment_rules()`;
  - `:78` calls `actor.is_alive()`.
- **Skill checks:**
  - `Conversation.record`;
  - `find_assisting_companion` and `check_target`;
  - `_check_preview` (`:469`);
  - `SkillCheckChoice` (`:25`, `:32`) and `QuickContestChoice`;
  - `DialogueFormat.skill_result(..., assistant: Unit)` (`:128`).
- **`LineChoice`** (`:29`): the NPC's own roots.

The presentation-only readers stay Unit: gaze, staging, stand-ins,
overlay and party_panel. They only run for `&"dialogue"`.

### Gap B. An NPC can't be built from its definition alone

- `Character.apply_definition` never applies `definition.skills`. Only
  `Unit._apply_definition_skills` does (`unit.gd:1488-1502`).
- `UnitDefinition` has `dialogue_options` but no `resolve_dialogue_root`.
  Only Unit has one, and only `resolve_negotiation_root` exists on the
  definition.

### Gap C. The map keeps running under a conversation

- **Walking.** `OverworldAvatar` reads WASD without asking
  `GameMode.input_is_taken()`.
- **Switching groups.** Clicking another group's avatar switches
  `active_group` (`overworld_avatar.gd:377-384`).
- **Chasers.** `OverworldEncounters._physics_process` keeps steering,
  rolling spawns and catching. `_catch` calls `WorldManager.travel_area`,
  which loads the fight even though `can_travel` is false (it only warns,
  `world_manager.gd:938-940`). So a chaser can pull you into a fight in
  the middle of a talk.
- **The prompt.** The interact prompt only refreshes on register and on
  world events, never on a mode change. It isn't under the HUD that
  `hides_hud` hides, and Space fires `interact` in any mode. So the prompt
  stays up during a talk, and Space can re-trigger the NPC or a door.

### Gap D. DLG-1: nothing ends a conversation from outside

Load a save mid-talk and `Conversations.current` stays set forever. After
that, travel, saving and new talks are all refused. `dialogue.md` already
has this fix designed.

## Design

### The marker: `OverworldNpc`

- Files: `world/overworld_npc.tscn` and `.gd`.
- It's an Area3D plus `person_icon_v4` on a pivot, at the party's icon
  view scale. It is not an avatar and not a Unit.
- **Exports:**
  - `definition: UnitDefinition`;
  - `colour`, default green, set through the same `body_color`
    instance parameter the party (blue) and chasers (red) use;
  - `prompt_text` (default "Talk to %s").
- **Look:** it turns slowly while idle and shows no alignment.
- **Interact:** the door's flow, with one correction. It registers and
  unregisters only for the **active** avatar. The door unregisters when
  any body leaves, chasers included, and the marker won't copy that.
- **`activate()`:**
  1. Build the NPC's Character from `definition`, once, as a child of the
     marker. It isn't saved: what a talk changes lives in flags, and
     flags already save.
  2. Build the cast (below).
  3. Pick the root with `definition.resolve_dialogue_root(Conversation.new(null, cast))`,
     the same two-step pattern `TalkInteraction` uses.
  4. Start a Conversation with presentation `&"map_talk"` and begin it.

### The cast on the map

- **One resolver, `Conversation.character_of(token) -> Character`.** For a
  Unit it returns `unit.character`, and for a Character it returns the
  Character itself. Every Gap A reader goes through it. Unit
  conversations behave as today, because a Unit resolves to its own
  Character.
- **The tokens:**
  - `"player"`: the global leader's Character if it's in the active
    group, otherwise the active group's first Character. Groups have no
    leader of their own; the leader is `body_state.is_leader`.
  - `"leader"`: the global leader's Character, only when it's in the
    active group.
  - `"npc"`: the marker's Character.
  - Companions: every other Character in **the active group only**,
    keyed by a new stable `Character.token()`. Using only the active group
    avoids the split-party cast leak (dialogue.md row 5).
- **Why the token is new.** Today's key, the unit's node name, doesn't
  survive the trip to the map:
  - spawned units are called "Unit" or "Unit2";
  - records carry no node name;
  - the Character node is renamed "Character".

  Even inside areas, `townsperson.dlg`'s `[present DwarfFighter]` matches
  no node anywhere, so that interjection can never fire today.
- **What the token is.** `token()` returns a new `UnitDefinition.id`
  export, and falls back to the definition file's basename.
  `TalkInteraction._build_participants` switches to it as well, so areas
  and the map share one key. Step 1 points `DwarfFighter` at the real id.
  Which companion that is, I'll ask you.
- **Retyping:**
  - Prerequisite rules are retyped to take a Character, and use
    `stats()` and `alignment_rules()`.
  - `DialogueChoice` uses `alignment_rules().apply_alignment_tag`, and
    runs its alive check only when there's a body.
  - The assistant becomes a Character everywhere.
  - Skill checks call `SuccessRoll.roll_vs` directly.
- **Step 1 checklist.** Every one of these goes through `character_of`
  or takes a Character:
  - **`PrerequisiteRule.is_satisfied(Character)`, with all 14 typed
    overrides changed in one commit.** GDScript won't parse a mismatched
    override, so they can't be done one at a time:
    - advantage, alignment, attribute, count (and its recursion at
      `:22`), flag, gold, item_owned, mood, negotiated_gold,
      passive_skill, skill_category, skill, tag;
    - participant_present.
  - **Unit-only calls inside them change:**
    - `get_attribute_value` → `stats()`;
    - `alignment_category()` → `alignment_rules()`;
    - `.character` → the Character itself;
    - `roll_vs` → `SuccessRoll.roll_vs`.
  - **Choices and checks:**
    - `DialogueChoice` (`:60`, `:62`, `:78`);
    - `SkillCheckChoice` (`:25`, `:32`, `:38`);
    - `QuickContestChoice` (`:22-23`, `:40`);
    - passive_skill (`:38-55`).
  - **The conversation itself:**
    - `Conversation.record` (`:293`, the display name);
    - `find_assisting_companion`, `check_target`, `_check_preview`;
    - `DialogueFormat.skill_result`;
    - `LineChoice`.
- **Gap B fixes:**
  - The definition-skills loop moves into `Character.apply_definition`,
    and runs only when the Skills node is empty.
  - `apply_record` clears the Skills node before it appends, so the
    record has the last word, the same as abilities. Otherwise
    `from_record` (apply_definition, then apply_record) would hold the
    baseline twice, and progression would be silently lost.
  - The stale comment at `unit_definition.gd:188` gets updated.
  - `UnitDefinition.resolve_dialogue_root(c)` is added, mirroring
    `resolve_negotiation_root`. LineChoice falls back to it when "npc"
    has no body.

**Body-only effects** (start a fight, lose HP, lose FP) have no script
words and appear in no tree today (DLG-9), so nothing on the map can reach
them. No guard is built. When one gets script words, it should refuse
without a body; that note goes in dialogue.md.

### The panel: `MapTalkPanel`

- `ui/map_talk_panel.gd` and `.tscn`, a new UIScreen in MainRoot.tscn.
  It hides the HUD, blocks input below, and doesn't close on cancel.
- It follows `Conversations` and draws only `&"map_talk"`.
- This is new work. The negotiation panel is only the style reference,
  because it has no portrait, no previews and no number keys.
- **What it shows:**
  - the NPC's portrait and name;
  - the current lines, including `flows` and multi-line `continues`
    nodes (`conversation.gd:252`);
  - **asides** (roll results, alignment notes), because SystemLog is
    hidden with the HUD;
  - a numbered choice list (mouse, or keys 1-9) with check previews from
    `describe_choice`.
- **Ending:** through `choose(builtin_id)`, the way DialogueOverlay ends a
  talk (`dialogue_overlay.gd:172-177`, `:210-217`), not by calling
  `advance()` directly.
- **Rolls:** the live wheel popup (`skill_check_wheel_popup`) attaches to
  every presentation. Its 170 px band clearance is fitted to the panel's
  height so the two don't overlap.
- **Why not reuse the negotiation panel:** it reads the demon's mood from
  `cast.npc as Unit`, and its presentation drives `Mode.NEGOTIATION` and
  the music. Keeping them apart means neither has to learn the other's
  case.

### The map holds still

These fix the causes in Gap C:

- `OverworldAvatar` ignores WASD and group-switch clicks while
  `GameMode.input_is_taken()`.
- `OverworldEncounters._physics_process` returns early while
  `input_is_taken()`. That one gate stops steering, spawn rolls and
  catches.
- `interact_prompt`:
  - refreshes on `GameMode.mode_changed`, the way `area_label.gd:29` does;
  - ignores `interact` outside `Mode.OVERWORLD`, which is its only live
    mode.

  This covers doors and rest spots too. The panel also marks its own Space
  and Enter as handled.
- `OverworldNpc.activate()` refuses to start while the active avatar is
  entering (a door or a catch already in flight) or while input is
  already taken.
- **Root cause, fixed:** `WorldManager.travel_area` returns without
  loading when `can_travel` is false. Today it warns and loads anyway
  (`world_manager.gd:938-941`). That closes the gap for every caller,
  not just this one.
- The overworld camera stops following outside OVERWORLD
  (`overworld_camera.gd:78`, `:97`). That's harmless while the avatar is
  frozen, and gets a note in mode_and_ui_stack.md.
- The panel never waits on `&"spoken"`. Only staging attaches it, so on
  the map it returns at once.

### DLG-1: abort on load

- Add `Conversations.abort()`, which calls `current.end(&"aborted")`.
- Connect it to `WorldManager.world_loading` (`:82`) and
  `SaveManager.new_game_started` (`:104`).

This fixes the bug for every presentation.

## Steps

Each step is its own scoped commit, staged by file name, with its docs in
the same commit. Nothing is pushed.

| Step | What | Docs | Estimate |
|---|---|---|---|
| 1 | `character_of` plus the Step 1 checklist (14 prerequisite overrides in one commit); `Character.token()`, `UnitDefinition.id` and TalkInteraction on it; definition skills onto Character, plus the `apply_record` clear; `UnitDefinition.resolve_dialogue_root`. Full suite: Unit talk must behave exactly as today. | dialogue.md, skills/prerequisites doc, unit.md, party.md | 8-10 h |
| 2 | DLG-1 `abort()` | dialogue.md (close DLG-1) | 1 h |
| 3 | The map holds still: avatar, group switch, encounters, prompt, activate guard; `travel_area` refuses for real | world.md, mode_and_ui_stack.md, overworld_kit.md (input section only; I'll show you the diff first, because that file has your uncommitted edits) | 2-3 h |
| 4 | `MapTalkPanel` | ui.md, dialogue.md | 4-6 h |
| 5 | `OverworldNpc` plus the first NPC beside the goblin_quarry door in `tile_overworld.tscn` (I'll show you that scene's diff first, because the file is yours and in progress); on `test.dlg` until you name them. Also fix `elf_ranger.tres` pointing at `test_greeting` when the node is `greeting` | world.md | 2-3 h |
| 6 | Tests (below), then you play it | | 1-2 h |

**Total: about 18-25 h.** Step 1 is where the risk is, because it touches
every Unit conversation's rules path.

## Checks

Tests come last and are kept minimal. Each one is sabotage-checked: break
the fix and confirm the test goes red.

1. **A Characters-only conversation:** a cast with no Units passes a
   passive check, applies an alignment tag, runs a skill check with an
   assistant, records the right names, and ends.
2. **Abort on load:** begin, then `world_loading`; assert
   `current == null` and that no StandIn is left in the tree.
3. **Holding still:** with a conversation current, held WASD doesn't move
   the avatar, a chaser at contact range doesn't catch, and Space doesn't
   re-activate the marker.

By hand, which is for you:

- walk up, see the prompt, press Space;
- the panel opens with no camera change and the prompt hides;
- pick lines and pass or fail a check;
- end the talk, and the prompt returns;
- save and load, and the flags stick.

## Questions for you

1. **Who is the NPC by the quarry?** A name, who they are, and what they
   say, or a rough idea I can draft a tree from for you to correct. I won't
   invent characters or canon. Until you say, they speak `test.dlg`.
2. **Which companion is "DwarfFighter"?** The townsperson's
   `[present DwarfFighter]` reaction matches no one today, so it never
   plays. I'll point it at the right companion's id.
3. **Should a marker show or hide by story flags** (someone who leaves
   after a quest)? It's a small add, and I'd leave it out until a real NPC
   needs it.

Answered 2026-11-29: the map is `tile_overworld.tscn` (the old overworld
is deprecated); the first NPC stands right next to the quarry; NPCs are
green.

Answered 2026-11-29, second round: the NPC says meta jokes about the game
being in development (no canon); DwarfFighter was a test companion and
is deprecated, so its reaction goes; the plan is a go. Question 3 stays
out until a real NPC needs it.

## As built (2026-11-29)

- **The NPC** is "The Placeholder" (`data/units/npcs/placeholder.tres`,
  `data/dialogue/placeholder.dlg`), green, at Npcs/Placeholder beside
  the goblin_quarry door in `world/tile_overworld.tscn`. Its tree is a
  menu of in-dev jokes with one Perception check and one Chaotic line.
- **Prerequisite overrides:** 12, not 14.
- **`UnitDefinition.id`** already existed, so `Character.token()` uses
  it as it is; tokens are definition ids.
- **DwarfFighter:** the `[present DwarfFighter]` reaction is removed from
  `townsperson.dlg` rather than repointed.
- **`elf_ranger.tres`** was not wrong: `.dlg` node ids are prefixed with
  the file stem, so `== greeting` in test.dlg is `test_greeting`. It is
  unchanged. The plan's Step 5 fix was a misreading.
- **`travel_area` under a talk** is already refused by `load_world`'s own
  `can_travel` check; nothing new was needed there.
- **The panel** is added from `main_root.gd`, so `MainRoot.tscn` is not
  touched.
- **Definition skills** are applied in `Character._ready`, so a Character
  built outside a Unit gets them too.
- **Tests:** one, `tests/world/test_an_npc_talks_on_the_map.gd` (Checks 1-3
  in one: Characters-only cast, the band, a held key, ending through the
  rows, abort on `world_loading`). Sabotage-checked three ways. Not
  covered by it: assist and alignment on a Characters-only cast, chaser
  catches and Space re-activation while talking; those are left to the
  by-hand pass.
