class_name PartyOverview
extends UIScreen
## The party's "character sheet." Two real sections, both anchored
## 3-column layouts sharing the SAME StatsColumn component (see
## stats_column.gd) on the left, so a unit's stats read identically in
## both places instead of two hand-authored copies drifting apart:
##   Inventory (first tab, default) — Stats | Equipment paperdoll | Items
##     (the member in 3D between the slots: CharacterDoll)
##   Character (second tab)         — Stats | Alignment grid | Skills
## Spellbook/Encyclopedia/Map are the old GURPS-project version's
## remaining tabs, still stubbed, sharing one placeholder. Journal is
## real — a master-detail split (see _refresh_journal_list()): every
## started QuestDatabase.get_all() entry gets a row in the left
## ItemList, and _show_quest_detail() renders the SELECTED one's full
## reached_stages() log on the right, most recent at full brightness,
## earlier ones dimmed. A quest's progress is never stored here or
## anywhere quest-specific — Quest.current_stage()/reached_stages()
## derive it by reading FlagManager directly, the same world state
## dialogue already writes to via DialogueChoice.sets_flag/DialogueEffect.
##
## Toggled by the open_party_overview action (C). Opens on the member to
## look at (_member_to_show), which is not the unit that may act: a downed
## ally, or anyone during an enemy turn, is still worth reading. The sheet
## belongs to the party; the selection only picks the page it opens on.
##
## Every page is a Character, not a Unit, so the sheet works the same on
## the overworld, where a travelling group has no bodies: equipping,
## levelling up and the debug ability grant all write to the Character,
## and its body (if any) follows through the Character's signals.
## open_for(unit)/show_unit(unit) remain for callers holding a Unit.
##
## The Inventory tab's party rail (one button per member of every group,
## PartyManager.everyone(), so a split party shows both halves; demons
## excluded) and Q/E switch the shown member without closing:
## show_character() re-points everything, and _swap_equipment() below
## re-points the 16 shared EquipSlots at the incoming member and rebuilds
## their widgets from what they wear (see UnitEquipment).
## The bag is the party's, so it stays; its All/Gear/Use/Runes buttons
## only dim what doesn't match (Inventory.set_filter).
##
## Alignment display: AlignmentTitle shows the category label (the same
## Chaos/Neutral/Law x Dark/Neutral/Light categories Unit itself owns,
## via alignment_category()/tendency_category()) and AlignmentGrid (see
## alignment_grid.gd) plots a dot at the member's exact raw alignment/
## tendency position underneath it — continuous position, discrete title.
##
## Skills are real — one row per UnitSkills.get_skills() entry, level computed
## through SkillCalculator (the exact same resolution a dialogue skill
## check would use, so this can never disagree with what a real check
## rolls against). Built dynamically each refresh, same "rebuild rather
## than diff" approach party_panel.gd/ability_hotbar.gd already use for
## their own variable-length per-unit lists.
##
## blocks_input_below=true is authored on this scene's instance in
## MainRoot.tscn (see UIScreen's own header) — what makes UIStack.
## can_open() correctly refuse a new C-key open while a stash is up,
## replacing the old hand-rolled "is a dialogue or a stash active"
## guard this file used to check directly.
## hides_hud/closes_on_cancel stay at UIScreen's own defaults.

@onready var _tab_buttons: Dictionary = {
	"inventory": %TabInventory,
	"character": %TabCharacter,
	"demons": %TabDemons,
	"spawn": %TabSpawn,
	"music": %TabMusic,
	"alignment": %TabAlignment,
	"time": %TabTime,
	"spellbook": %TabSpellbook,
	"journal": %TabJournal,
	"encyclopedia": %TabEncyclopedia,
	"map": %TabMap,
}
@onready var _panels: Dictionary = {
	"inventory": %InventoryPanel,
	"character": %CharacterPanel,
	"demons": %DemonPanel,
	"spawn": %SpawnPanel,
	"music": %MusicPanel,
	"alignment": %AlignmentPanel,
	"time": %TimePanel,
	"spellbook": %PlaceholderPanel,
	"journal": %JournalPanel,
	"encyclopedia": %PlaceholderPanel,
	"map": %PlaceholderPanel,
}

## Left as plain NodePaths, not %UniqueName — both StatsColumn instances
## share their sub-scene's own default root name, so marking both unique
## within THIS scene would collide (see stats_column.tscn's own 15
## fields for the ones that WERE safe to convert: each of those is
## scoped to its own instance's independent unique-name namespace,
## unlike these two outer references, which are scoped to this scene).
@onready var _inventory_stats: StatsColumn = $ContentArea/InventoryPanel/StatsColumn
@onready var _character_stats: StatsColumn = $ContentArea/CharacterPanel/StatsColumn

@onready var _doll: CharacterDoll = %CharacterDoll
@onready var _encumbrance_bar: EncumbranceBar = %EncumbranceBar
@onready var _sort_button: Button = %SortButton
@onready var _inventory: Inventory = %Inventory
@onready var _gold_label: Label = %GoldLabel
@onready var _debug_add_gold_button: Button = %DebugAddGoldButton
@onready var _debug_add_xp_button: Button = %DebugAddXpButton
@onready var _party_list: VBoxContainer = %PartyList

const RAIL_BUTTON_SIZE := Vector2(72, 88)
const RAIL_SHOWN := Color(0.851, 0.722, 0.31, 1)
const RAIL_OTHER := Color(0.227, 0.239, 0.275, 1)
const RAIL_HP := Color(0.788, 0.29, 0.29, 1)

## Filter button -> what it lets through, at full brightness.
@onready var _bag_filters: Dictionary = {
	%FilterAll: func(_i: ItemInstance) -> bool: return true,
	%FilterGear: func(i: ItemInstance) -> bool: return i.gear_data != null,
	%FilterUse: func(i: ItemInstance) -> bool: return i.gear_data == null and not (i.definition is RuneItem),
	%FilterRunes: func(i: ItemInstance) -> bool: return i.definition is RuneItem,
}

## All 16 shared equip slots, built once so _swap_equipment() doesn't
## need to re-walk the tree every unit switch — same "gather named nodes
## once" style _alignment_cells already uses.
@onready var _equip_slots: Array[EquipSlot] = [
	%Helmet,
	%Amulet,
	%Cloak,
	%ChestArmor,
	%Undershirt,
	%Bracers,
	%Ring1,
	%Ring2,
	%Gloves,
	%Belt,
	%Legs,
	%Boots,
	%MeleeMainHand,
	%MeleeOffHand,
	%RangedMainHand,
	%RangedOffHand,
]

## (alignment_category, tendency_category) -> display title, matching
## Unit.alignment_category()/tendency_category()'s -1/0/1 output exactly
## so this never needs its own copy of the threshold logic. Tendency
## reads as a modifier on alignment ("Dark Chaos", not "Chaotic Dark"),
## so it leads and alignment takes its noun form (Chaos/Law, not
## Chaotic/Lawful) instead of the adjective form used elsewhere.
const _ALIGNMENT_TITLES: Dictionary = {
	Vector2i(-1, 1): "Light Chaos", Vector2i(0, 1): "Light Neutral", Vector2i(1, 1): "Light Law",
	Vector2i(-1, 0): "Neutral Chaos", Vector2i(0, 0): "True Neutral", Vector2i(1, 0): "Neutral Law",
	Vector2i(-1, -1): "Dark Chaos", Vector2i(0, -1): "Dark Neutral", Vector2i(1, -1): "Dark Law",
}

@onready var _alignment_title: Label = %AlignmentTitle
@onready var _alignment_grid: AlignmentGrid = %AlignmentGrid

@onready var _skill_list: VBoxContainer = %SkillList

@onready var _ability_list: VBoxContainer = %AbilityList
@onready var _debug_grant_section: VBoxContainer = %DebugGrantSection
@onready var _grant_ability_list: ItemList = %GrantAbilityList
@onready var _grant_ability_button: Button = %GrantAbilityButton
## Index-for-index with _grant_ability_list's rows — same "the list item
## is just text, this array is the real reference" convention
## DemonCompendiumPanel's own _grant_species already uses.
var _grantable_abilities: Array[Ability] = []

@onready var _demon_panel: DemonCompendiumPanel = %DemonPanel
@onready var _spawn_panel: DebugSpawnPanel = %SpawnPanel
@onready var _music_panel: DebugMusicPanel = %MusicPanel
@onready var _alignment_panel: DebugAlignmentPanel = %AlignmentPanel
# Untyped: a new class_name (DebugTimePanel) is unknown to headless runs
# until an editor scan refreshes the global class cache.
@onready var _time_panel = %TimePanel

@onready var _quest_list: ItemList = %QuestList
@onready var _quest_detail_title: Label = %DetailTitle
@onready var _quest_detail_list: VBoxContainer = %DetailList

## The member on the page.
var _shown: Character = null
## The world half of a drag onto the PlaceBox, while one is going on.
var _placer: ItemPlacer = null
## _quest_list's items are just text/index — this is the actual Quest
## each row refers to, index-for-index, so a click on row i can look up
## _journal_quests[i] without QuestDatabase needing to expose "the Nth
## quest" as a concept of its own.
var _journal_quests: Array[Quest] = []


func _ready() -> void:
	visible = false
	visibility_changed.connect(_on_visibility_changed)
	# So a Resource with no scene-tree position of its own (GiveItemEffect)
	# can still find its way to the party's shared inventory — see that
	# file's header for why a group, not a direct reference.
	add_to_group("party_overview")

	# The party's items live in PartyManager.inventory, which also saves
	# them; this widget only draws that container.
	_inventory.bind(PartyManager.inventory)

	for tab_name in _tab_buttons:
		_tab_buttons[tab_name].pressed.connect(_show_tab.bind(tab_name))
	%TabSpawn.visible = OS.is_debug_build()
	%TabMusic.visible = OS.is_debug_build()
	%TabAlignment.visible = OS.is_debug_build()
	%TabTime.visible = OS.is_debug_build()
	%CloseButton.pressed.connect(close)
	_sort_button.pressed.connect(_inventory.sort_items)
	for button in _bag_filters:
		button.pressed.connect(func(): _inventory.set_filter(_bag_filters[button]))
	PartyManager.member_added.connect(func(_u): _refresh_party_rail())
	PartyManager.member_removed.connect(func(_u): _refresh_party_rail())
	_quest_list.item_selected.connect(_on_quest_selected)

	_debug_add_gold_button.visible = OS.is_debug_build()
	_debug_add_gold_button.pressed.connect(func(): CurrencyManager.add_gold(50))
	CurrencyManager.gold_changed.connect(_on_gold_changed)
	_on_gold_changed(CurrencyManager.gold)

	_debug_add_xp_button.visible = OS.is_debug_build()
	_debug_add_xp_button.pressed.connect(func(): Progression.award_xp(100, "debug"))
	_inventory_stats.level_up_requested.connect(_on_level_up_pressed)
	_character_stats.level_up_requested.connect(_on_level_up_pressed)
	Progression.xp_changed.connect(func(_xp, _level): _on_progression_changed())
	Progression.points_changed.connect(func(_id): _on_progression_changed())

	_debug_grant_section.visible = OS.is_debug_build()
	if OS.is_debug_build():
		_grantable_abilities = AbilityDatabase.get_all()
		for ability in _grantable_abilities:
			_grant_ability_list.add_item(ability.ability_name)
		_grant_ability_button.pressed.connect(_on_grant_ability_pressed)
		_build_debug_advantages()

	_show_tab("inventory")


func _unhandled_input(event: InputEvent) -> void:
	# The cameras leave Q/E alone while this is open (UIStack.can_open()).
	if UIStack.is_open(self) and _shown:
		var step := -1 if event.is_action_pressed("camera_rotate_left") else 				(1 if event.is_action_pressed("camera_rotate_right") else 0)
		if step != 0:
			_cycle_member(step)
			get_viewport().set_input_as_handled()
			return

	if not event.is_action_pressed("open_party_overview"):
		return

	if UIStack.is_open(self):
		close()
		return

	if not UIStack.can_open():
		return

	var member := _member_to_show()
	if member:
		open_for_character(member)


## The selected member (whether or not they can act), else the one last
## shown, else the leader, else the active group's first, else anyone.
## Null only with no party at all. Not get_active_unit(): that asks who
## may act right now, and is null on an enemy turn or with the selection
## on a downed ally — the cases where looking at the sheet matters most.
## On the overworld nothing is selected and there are no bodies, so this
## lands on the travelling group's first Character.
func _member_to_show() -> Character:
	var members: Array[Character] = _members()
	for unit in SelectionManager.selected_units:
		# is_commandable() keeps a selected demon or summon (not in
		# members) opening its own sheet, as it always has.
		if is_instance_valid(unit) and (unit.character in members or unit.is_commandable()):
			return unit.character
	if is_instance_valid(_shown) and _shown in members:
		return _shown
	var leader: Unit = PartyManager.leader
	if is_instance_valid(leader) and leader.character in members:
		return leader.character
	# active_group read, not active(): that one MAKES a group when there
	# is none, and opening a sheet must not add a party group.
	var group: PartyGroup = PartyManager.active_group
	if group != null and group in PartyManager.groups:
		for unit in group.live_units():
			return unit.character
		for c in group.characters:
			if is_instance_valid(c):
				return c
	return members[0] if not members.is_empty() else null


## Every member of every group as a Character, bodies or not, in the
## order the rail shows them.
func _members() -> Array[Character]:
	var out: Array[Character] = []
	for member in PartyManager.everyone():
		var c: Character = member.character if member is Unit else member
		if c != null:
			out.append(c)
	return out


## Lets StashPanel borrow the party's shared Inventory node while a chest
## is open (see stash_panel.gd) — reparented out and back rather than a
## second Inventory instance, so there's only ever one real set of items.
## Equipping, or socketing a rune into something worn, changes the
## shown member's stats while the sheet is open.
func _on_equipment_changed() -> void:
	if not is_instance_valid(_shown):
		return
	_inventory_stats.refresh(_shown)
	_encumbrance_bar.refresh(_shown)
	_character_stats.refresh(_shown)


func get_inventory() -> Inventory:
	return _inventory


## Whether an item can be put down in the world: only by a member who
## has a body here (no one does on the overworld).
func can_place() -> bool:
	return _placer == null and is_instance_valid(_shown) and _shown.body != null


## A held item reached the PlaceBox. The sheet hides (still open, so the
## world stays unclickable and the HUD stays away) and the drag goes on
## over the ground; when it ends, however it ends, the sheet comes back.
func begin_place(item: Item) -> void:
	if not can_place() or not get_viewport().gui_is_dragging():
		return
	_placer = ItemPlacer.new(item, _shown.body)
	_placer.finished.connect(_end_place)
	get_parent().add_child(_placer)
	visible = false


## The figure goes when the screen closes, whichever way it was closed:
## on the overworld nothing else needs its files. Hidden for a drag onto the
## ground is not closed.
func _on_visibility_changed() -> void:
	if not visible and not UIStack.is_open(self):
		_doll.clear()


func _end_place() -> void:
	_placer = null
	visible = UIStack.is_open(self)


## Where get_inventory()'s node belongs when nothing has borrowed it —
## StashPanel reparents it back here on close.
func get_inventory_slot() -> VBoxContainer:
	return %BagSlot


func open_for(unit: Unit) -> void:
	open_for_character(unit.character)


func open_for_character(member: Character) -> void:
	show_character(member)
	_refresh_party_rail()
	open()
	_show_tab("inventory")


func show_unit(unit: Unit) -> void:
	show_character(unit.character)


## Points every tab at member, staying on whichever tab is showing.
func show_character(member: Character) -> void:
	_swap_equipment(member)
	if is_instance_valid(_shown) and _shown.equipment_changed.is_connected(_on_equipment_changed):
		_shown.equipment_changed.disconnect(_on_equipment_changed)
	_shown = member
	member.equipment_changed.connect(_on_equipment_changed)
	_inventory_stats.refresh(member)
	_encumbrance_bar.refresh(member)
	_character_stats.refresh(member)
	_doll.show_character(member)
	_refresh_alignment_grid(member)
	_refresh_skill_list(member)
	_refresh_ability_list(member)
	_refresh_debug_advantages()
	_refresh_journal_list()
	_demon_panel.refresh()
	# The spawn panel works on bodies in this world; with none there is
	# nothing for it to do.
	var spawn_usable: bool = OS.is_debug_build() and member.body != null
	%TabSpawn.visible = spawn_usable
	if spawn_usable:
		_spawn_panel.refresh()
	elif _spawn_panel.visible:
		_show_tab("inventory")
	_music_panel.refresh()
	_alignment_panel.refresh()
	_time_panel.refresh()
	%PlaceBox.set_usable(member.body != null)
	_highlight_rail()


## Next (step 1) or previous (-1) party member, wrapping.
func _cycle_member(step: int) -> void:
	var members: Array[Character] = _members()
	if members.is_empty():
		return
	var index := members.find(_shown)
	show_character(members[posmod(index + step, members.size())])


## Rebuilt on open and when the party changes; a switch only moves the
## highlight. Out of the list at once: a queued-free button would still
## count toward the rail's height, and an anchored rail never shrinks back.
func _refresh_party_rail() -> void:
	for child in _party_list.get_children():
		_party_list.remove_child(child)
		child.queue_free()
	for member in _members():
		_party_list.add_child(_rail_button(member))
	_highlight_rail()


func _highlight_rail() -> void:
	for button in _party_list.get_children():
		var frame: StyleBoxFlat = button.get_theme_stylebox("normal")
		frame.border_color = RAIL_SHOWN if button.get_meta("character") == _shown else RAIL_OTHER


## Portrait and name, an HP bar under it, gold-framed for the shown member.
func _rail_button(member: Character) -> Button:
	var button := Button.new()
	button.custom_minimum_size = RAIL_BUTTON_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = member.get_display_name()
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.118, 0.125, 0.153, 1)
	frame.set_corner_radius_all(6)
	frame.set_border_width_all(2)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, frame)
	button.set_meta("character", member)
	button.pressed.connect(show_character.bind(member))

	var art := TextureRect.new()
	art.texture = member.portrait_texture
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 2)

	var name_label := Label.new()
	name_label.text = member.get_display_name()
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_constant_override("outline_size", 4)
	name_label.add_theme_color_override("font_outline_color", Color.BLACK)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(name_label)
	name_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 4)

	var max_hp: float = member.stats().get_value(StatIds.HP)
	var hp := ColorRect.new()
	hp.color = RAIL_HP
	hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(hp)
	hp.anchor_top = 1.0
	hp.anchor_bottom = 1.0
	hp.anchor_right = clampf(member.stats().get_current(StatIds.HP) / max_hp, 0.0, 1.0) if max_hp > 0 else 0.0
	hp.offset_top = 3
	hp.offset_bottom = 7
	return button


## Re-points the 16 shared EquipSlots at member and shows what they wear
## — via EquipSlot.display_instance()/clear_display(), the visual-only
## pair, NOT equip()/unequip(), so nothing gets re-registered or reverted
## just because it became visible/invisible. The worn instances live on
## each Character (UnitEquipment); the widgets are rebuilt every time.
func _swap_equipment(member: Character) -> void:
	for slot in _equip_slots:
		slot.clear_display()
		slot.character = member
		slot.display_instance(member.equipment().get_item(slot.slot))


## Opens this screen already showing one tab, for a caller that knows
## which part of it the player asked for — the Cathedral's Fuse option
## wants the demons tab, not whatever was last looked at.
func open_on_tab(tab_name: String) -> void:
	open()
	_show_tab(tab_name)


func _show_tab(tab_name: String) -> void:
	for panel in _panels.values():
		panel.visible = false
	_panels[tab_name].visible = true

	for key in _tab_buttons:
		_tab_buttons[key].disabled = (key == tab_name)


func _refresh_alignment_grid(member: Character) -> void:
	var rules: UnitAlignment = member.alignment_rules()
	var category: Vector2i = Vector2i(rules.alignment_category(), rules.tendency_category())
	_alignment_title.text = _ALIGNMENT_TITLES.get(category, "True Neutral")
	_alignment_grid.set_alignment(member.alignment, member.tendency)


func _refresh_skill_list(member: Character) -> void:
	for child in _skill_list.get_children():
		child.queue_free()

	var skills: Array[SkillInstance] = member.skills().get_skills()
	if skills.is_empty():
		var empty_label := Label.new()
		empty_label.modulate = Color(1, 1, 1, 0.5)
		empty_label.text = "No skills trained yet."
		_skill_list.add_child(empty_label)
		return

	for skill in skills:
		var result: SkillCheckResult = SkillCalculator.get_skill_level(member, skill.skill_data.skill_name)

		var row := HBoxContainer.new()
		var name_label := Label.new()
		name_label.text = skill.skill_data.skill_name
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var level_label := Label.new()
		level_label.text = str(result.skill_level)

		row.add_child(name_label)
		row.add_child(spacer)
		row.add_child(level_label)
		_skill_list.add_child(row)


## Both stat columns draw the party's XP bar and LEVEL UP under it.
func _on_progression_changed() -> void:
	if is_instance_valid(_shown):
		_inventory_stats.refresh(_shown)
		_character_stats.refresh(_shown)


## The level-up screen opens over the world, not over this one, so this
## closes first (UIStack.can_open() is false while it is up). A refusal
## ("Not during a fight.") brings this back, on the same tab, with the
## reason where the points were.
func _on_level_up_pressed() -> void:
	var member: Character = _shown
	var tab: String = "character" if %CharacterPanel.visible else "inventory"
	close()
	var why: String = Progression.open_level_up(member)
	if not why.is_empty():
		open_for_character(member)
		_show_tab(tab)
		_inventory_stats.show_level_up_refusal(why)
		_character_stats.show_level_up_refusal(why)


func _refresh_ability_list(member: Character) -> void:
	for child in _ability_list.get_children():
		child.queue_free()

	if member.abilities.is_empty():
		var empty_label := Label.new()
		empty_label.modulate = Color(1, 1, 1, 0.5)
		empty_label.text = "No abilities."
		_ability_list.add_child(empty_label)
		return

	for ability in member.abilities:
		var label := Label.new()
		label.text = ability.ability_name if ability else "(unknown)"
		_ability_list.add_child(label)


## Appends to the member's own abilities array — every ability list is
## already a plain per-instance Array[Ability] (see Character.abilities),
## so "grant an ability" needs nothing more than this; there's no
## separate registration step the way summoning/skills have. Refreshes
## the read-only list above immediately so the grant is visible without
## reopening the sheet, same "the debug action's effect should be
## immediately observable" standard DemonCompendiumPanel's own grant
## button already holds itself to.
func _on_grant_ability_pressed() -> void:
	if not _shown:
		return
	var selected: PackedInt32Array = _grant_ability_list.get_selected_items()
	if selected.is_empty():
		return
	_shown.add_ability(_grantable_abilities[selected[0]])
	_refresh_ability_list(_shown)


## Debug: every advantage in data/advantages with the shown member's
## level of it; + raises it one level (to its max), - lowers it (0 takes
## it away, and the abilities it gave). Built in code under the ability
## grant, so it shares that section's debug-only visibility.
var _advantage_rows: VBoxContainer


func _build_debug_advantages() -> void:
	var header := Label.new()
	header.text = "Advantages (debug)"
	_debug_grant_section.add_child(header)
	_advantage_rows = VBoxContainer.new()
	_debug_grant_section.add_child(_advantage_rows)


func _refresh_debug_advantages() -> void:
	if _advantage_rows == null:
		return
	for child in _advantage_rows.get_children():
		child.queue_free()
	if not _shown:
		return
	var levels: UnitAdvantages = _shown.advantages()
	for advantage in AdvantageDatabase.get_all():
		var level: int = levels.level_of(advantage.id)
		var row := HBoxContainer.new()
		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text = "%s  %d/%d" % [advantage.advantage_name, level, advantage.max_level]
		label.tooltip_text = advantage.description
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(label)
		for step in [-1, 1]:
			var button := Button.new()
			button.text = "-" if step < 0 else "+"
			button.disabled = level + step < 0 or level + step > advantage.max_level
			button.pressed.connect(_on_advantage_step.bind(advantage, level + step))
			row.add_child(button)
		_advantage_rows.add_child(row)


func _on_advantage_step(advantage: Advantage, level: int) -> void:
	if not _shown:
		return
	_shown.advantages().set_level(advantage, level)
	_refresh_ability_list(_shown)
	_refresh_debug_advantages()


## Unlike _refresh_skill_list/_refresh_alignment_grid, takes no unit — a
## quest's progress is FlagManager world state, not per-character, so
## the Journal reads the same regardless of which party member's
## overview is open (the same "which unit is asking doesn't change the
## answer" reason FlagPrerequisite ignores its own unit argument).
##
## Left/right master-detail split (ItemList + a separate detail pane),
## matching how quest journals actually read elsewhere (a list of
## quests, and the full step-by-step log for whichever one is
## selected) rather than one flat list of single-line summaries. No
## quest-chain grouping or a "show completed" filter yet — this project
## has exactly one quest right now, so building either would be guessing
## at a shape with nothing real to guess from; add them once a second
## quest actually makes flat-list-of-one-quest feel cramped.
func _refresh_journal_list() -> void:
	_quest_list.clear()
	_journal_quests.clear()

	for quest in QuestDatabase.get_all():
		if not quest.is_started():
			continue
		_journal_quests.append(quest)
		_quest_list.add_item(quest.title + ("  (Complete)" if quest.is_complete() else ""))

	if _journal_quests.is_empty():
		_show_quest_detail(null)
		return

	_quest_list.select(0)
	_show_quest_detail(_journal_quests[0])


func _on_quest_selected(index: int) -> void:
	_show_quest_detail(_journal_quests[index])


## quest is null for the "nothing started yet" empty state — shows a
## dimmed placeholder in the detail pane instead of leaving it stuck on
## whatever the previously-open character's Journal last selected.
func _show_quest_detail(quest: Quest) -> void:
	for child in _quest_detail_list.get_children():
		child.queue_free()

	if not quest:
		_quest_detail_title.text = ""
		var empty_label := Label.new()
		empty_label.modulate = Color(1, 1, 1, 0.5)
		empty_label.text = "No quests yet."
		_quest_detail_list.add_child(empty_label)
		return

	_quest_detail_title.text = quest.title + ("  (Complete)" if quest.is_complete() else "")

	var reached: Array[QuestStage] = quest.reached_stages()
	for i in reached.size():
		var stage: QuestStage = reached[i]
		var is_current: bool = i == reached.size() - 1

		var entry := VBoxContainer.new()
		entry.add_theme_constant_override("separation", 2)
		# Earlier stages read as history once superseded — only the
		# current (latest-reached) one stays at full brightness, same
		# "what's active vs. what's done" distinction a real quest log
		# marks with an icon; a dim/bright split is the simplest version
		# of that with plain Labels, no new art needed.
		if not is_current:
			entry.modulate = Color(1, 1, 1, 0.6)

		var text_label := Label.new()
		text_label.text = stage.journal_text
		text_label.autowrap_mode = TextServer.AUTOWRAP_WORD

		entry.add_child(text_label)
		_quest_detail_list.add_child(entry)


func _on_gold_changed(new_amount: int) -> void:
	_gold_label.text = "%d g" % new_amount
