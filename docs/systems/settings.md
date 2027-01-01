# Settings (controls, audio, display)

**Files:** `systems/settings_system/game_settings.gd` (245), `ui/settings_panel.gd` (192) + `ui/settings_panel.tscn`; the SettingsPanel instance in MainRoot.tscn (after SaveLoadPanel)
**Autoloads owned:** GameSettings

## Purpose
GameSettings owns the player's preferences: key bindings, master and music volume, fullscreen, vsync and global illumination. It saves them to `user://settings.cfg` and applies them at startup. SettingsPanel is a view over it, opened from SETTINGS on the esc menu and on the main menu. It is not the save game: settings are per install and outlive every save slot, new game and load.

## State it owns (source of truth)
| State | Where (file:line) | Persisted? (save key) |
|---|---|---|
| Key bindings. The truth is Godot's `InputMap`; GameSettings writes it (`_set_events`, :209) and keeps the project.godot defaults it captured at startup in `_defaults` (:59) | game_settings.gd:83 `bind`, :113 `reset_bindings` | `[keys]` in settings.cfg: only actions that differ from the default |
| `master_volume`, `music_volume` (0..1) | game_settings.gd:52-53 | `[audio]` |
| `fullscreen`, `vsync` | game_settings.gd:54-55 | `[display]`, applied only when the file has them, so a missing file leaves project.godot's window settings alone |
| `global_illumination` (OFF, LOW, HIGH; LOW by default; older files may hold 3 and 4, read as LOW and HIGH): makes or frees the one node of emberlight.md (`_apply_global_illumination`), never headless | game_settings.gd | `[display]` |

## Derived / cached state
- **Master volume** is bus 0's volume (`_apply_audio`, :193). **Music volume** is `Music.volume_db` (music.md), not a bus.
- **The hotbar's key labels** (ui/hotbar/dock.gd `_key_name`) are read from GameSettings and redrawn on `changed`.

## Public surface
- **Calls in**
  - SettingsPanel: `keys_of`, `bind(action, slot, key|null)`, `also_bound`, `reset_bindings`, the five `set_*` setters.
  - dock.gd: `keys_of`, `key_name`.
- **Signals out:** `changed` → SettingsPanel `_refresh`, dock `_assign_hotkeys`.
- **Signals in:** none.

## Rebindable actions
`ACTIONS` (:22) lists the actions the Controls tab shows, as `[action, label, group]` rows. An action not in that list is not shown and is never saved. Each action shows `KEYS_PER_ACTION` (2) key slots.
- **Gameplay keys are actions, never keycodes.** V (character view) is `camera_character_mode` (crpg_camera.gd, camera.md); R (make camp) is `make_camp` (rest_key.gd); M (delay turn) is `delay_turn` (delay_turn_button.gd); X (sneak) is `toggle_sneak` and Z (show sneak cones) `show_sneak_cones` (selection_manager.gd, vision_cones.gd); Left Alt (highlight interactables) `highlight_interactables` (interactable_highlight.gd), shared by default with `box_select`, so both rows show the other as a clash; the hotbar keys are `hotbar_1`..`hotbar_10` (1-0), and Shift on any of them reaches the next ten slots (dock.gd).
- **Rebinding.** Click a slot, then press a key. Esc cancels. A modifier pressed alone binds itself; any other key binds with the Shift/Ctrl/Alt held (`SettingsPanel.captured_key`). Right click clears a slot.
- **Clashes are allowed and shown.** A key bound to two actions fires both; the row shows "Also: <other action>" in red (`also_bound`). Nothing is unbound for the player.
- **Mouse and joypad events** on an action are kept as they are. Only key events are rebound and saved.

## Assumptions and invariants
- GameSettings is an autoload that loads before anything reads the InputMap in `_ready`, so the saved keys are live before the first frame.
- Saving happens on every change (`bind`, setters). There is no Apply button.

## Lifecycle
Loaded once at startup (`_ready` → `load_settings`). Untouched by new game, save, load and travel.

## Known issues
| # | Issue | Evidence (file:line) | Status |
|---|---|---|---|
| SET-1 | Some keys are still keycodes, not actions, so they cannot be rebound: the lockpick F (lockpick_screen.gd:299), dialogue-style number picks on the map talk panel (map_talk_panel.gd:165), the terminal minigames (terminal_system/). Move each to an action and add it to `ACTIONS` when touched. | grep `keycode == KEY_` | NEW |
| SET-2 | No resolution, UI scale, or SFX/ambient volume yet (no SFX bus exists). | game_settings.gd | NEW |

## Tests
- tests/project/test_a_rebound_key_survives_a_restart.gd: a bound key fires its action, shows on the hotbar, and comes back from the file after the InputMap is reset to the defaults.
