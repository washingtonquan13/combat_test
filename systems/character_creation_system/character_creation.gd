extends UIScreen
## Character creation — building the player's own character (the future
## party leader, "THE MAIN CHARACTER" per the roadmap this was scoped
## against), via the point-buy tables verified for Buckets A (attributes)
## and C (skills), plus a portrait pick. Bucket B is deliberately not
## part of this — see PointBuyTable's own header for why.
##
## LAID OUT AS BG3'S (read from its own layout files, 2026-12-28): the
## person stands in the middle the whole time (CreationStage) and three
## pages pass over them.
## - ABILITIES: what to spend on, on the left (its own tab column, then the
##   panel), and a summary of the build on the right.
## - APPEARANCE: the panel on the right, its tabs at the edge, and the
##   camera close on the face.
## - NAMING: a name and nothing else.
## The buttons that go between them stand at the bottom centre, with a line
## over them saying what is still missing; the way out is top right.
## Pages and tabs are nodes in the .tscn. A new choice is a new tab in one of
## the two TabContainers: the tab columns are filled from their children.
##
## The summary's derived stats follow the attribute steppers through
## StatDatabase, the same formulas the spawned unit uses. Which attributes are
## bought is data too: every stat file with a point_buy table gets a row. The
## DEBUG Auto-Fill/Quick Create buttons show in debug builds only.
##
## A UIScreen living permanently under MainRoot's CanvasLayer, NOT a
## world — same reasoning as main_menu.gd's own header. Reached from the
## title screen's Start button; Confirm is the one place in the whole
## front end that actually loads a world, because that's the moment the
## game proper begins. The set the person stands on is a small world inside
## this screen, not one of WorldManager's.
##
## On Confirm, a real Unit can't be built yet — there's no arena loaded
## to place it in — so the result is written into PartyManager.
## pending_leader as a plain PartyMemberData instead, and whichever world
## first spawns (test_arena.gd's own _build_leader(), today) consumes it.
##
## Persistent across visits — this screen is instanced once under
## MainRoot's CanvasLayer and never rebuilt — but it resets to a blank
## form every time it becomes visible (see reset() below), not just
## once at boot. Without that, all of a previous build's state
## (_attribute_values, _skill_values, the name field, the portrait
## selection/preview, the open tab) stayed exactly as the last visit
## left it, and _update_confirm_state() recomputed off that stale data
## and left BEGIN ADVENTURE enabled — one click from silently
## re-committing the PREVIOUS character. Follows the same reset-on-show
## idiom main_menu.gd/esc_menu.gd/stash_panel.gd's own visibility_changed
## handlers already use. This still does NOT read PartyManager.
## pending_leader back in to pre-fill on open — this screen's only
## contact with PartyManager stays writing to it on Confirm.
##
## LEVEL-UP MODE (open_level_up): the same screen, reopened on a party
## member who has unspent points from Progression — but D&D-style plain
## points, not point-buy: every +1 costs 1, whatever the value, so the
## cost tables only set the caps. Each row's floor is the member's
## current value, so nothing already bought can be sold back, and the
## pool is what that member has unspent rather than the table's
## point_pool. The looks and the name are fixed by then, so only the
## abilities page shows; an Abilities tab appears on it — the ONLY place abilities
## are bought (a new character starts with just the basics). Confirm
## writes onto the member's Character (body or not) and hands back what was spent; whatever was
## not spent stays with Progression for next time. Back cancels and
## changes nothing. The mode ends when the screen closes.

## The one budget every bought stat is spent from. Each bought stat's
## file names this same table as its point_buy; a stat naming a different
## one would need its own pool, which nothing here supports yet.
const ATTRIBUTE_TABLE: PointBuyTable = preload("res://data/character_creation/attribute_costs.tres")
const SKILL_TABLE: PointBuyTable = preload("res://data/character_creation/skill_costs.tres")

## Matches unit_portrait.tscn's own authored ratio exactly (80x100) —
## see that scene for why: a TextureRect using expand_mode=EXPAND_IGNORE_
## SIZE + stretch_mode=STRETCH_KEEP_ASPECT_COVERED inside a Control held
## to this ratio is what makes an arbitrarily-sized source image crop
## to fill it consistently, the same way the initiative strip/party
## panel already do. Grid thumbnails and the preview box are just
## different absolute scales of the same 4:5 shape, not two different
## crops.
const PORTRAIT_ASPECT_RATIO: Vector2 = Vector2(80, 100)
const PORTRAIT_GRID_CELL_SCALE: float = 1.0
const FACE_SCALE: float = 1.6
const SWATCH_SIZE := Vector2(52, 44)
## Narrower, for all the skin colours to stand in one row.
const TONE_SIZE := Vector2(34, 44)
const PORTRAITS_DIR: String = "res://assets/portraits/"
const PORTRAIT_EXTENSIONS: Array[String] = ["jpg", "jpeg", "png"]

const POINT_BUY_ROW: PackedScene = preload("res://systems/character_creation_system/point_buy_row.tscn")

## Each skill's "DX/A" tag — the difficulty letters are GURPS's.
const DIFFICULTY_TAGS: Dictionary = {
	Skill.Difficulty.EASY: "E",
	Skill.Difficulty.AVERAGE: "A",
	Skill.Difficulty.HARD: "H",
	Skill.Difficulty.VERY_HARD: "VH",
}

## What the debug fill spends skill points on, round-robin. Any name not
## in SkillDatabase is skipped, and an empty result falls back to every
## skill, so renaming a skill degrades this to a different build rather
## than breaking it.
const QUICK_CREATE_SKILLS: Array[String] = ["Basic Attack", "Athletics", "Perception", "Stealth", "Persuasion"]
const QUICK_CREATE_NAME: String = "Debug Hero"

## The area a new game begins in: B7 of the shelter the story opens in, the floor with the player's room. The
## recorded demos boot through this screen and set it to goblin_quarry
## before confirming, because their scripts are written against the quarry.
var start_area: StringName = &"shelter_b7"

## The debug START IN picker's choices: area id -> label. Picking one sets
## start_area, so BEGIN ADVENTURE / QUICK CREATE land the new game there.
const DEBUG_START_AREAS: Dictionary = {&"shelter_b7": "START: SHELTER", &"goblin_quarry": "START: QUARRY", &"shelter_kit_test": "START: SHELTER KIT"}

@onready var _tabs: TabContainer = %Tabs
@onready var _name_edit: LineEdit = %NameEdit
@onready var _portrait_grid: GridContainer = %PortraitGrid
@onready var _preview_texture: TextureRect = %PreviewTexture
@onready var _summary: GridContainer = %Summary
@onready var _summary_skills: Label = %SummarySkills
@onready var _checklist: Label = %Checklist
@onready var _debug_tools: Control = %DebugTools
@onready var _start_area_picker: OptionButton = %StartAreaPicker
@onready var _attributes_header: Label = %AttributesHeader
@onready var _attributes_hint: Label = %AttributesHint
@onready var _attributes_list: VBoxContainer = %AttributesList
@onready var _skills_header: Label = %SkillsHeader
@onready var _skills_list: VBoxContainer = %SkillsList
@onready var _confirm_button: Button = %ConfirmButton
@onready var _back_button: Button = %BackButton
@onready var _appearance_button: Button = %AppearanceButton
@onready var _abilities_button: Button = %AbilitiesButton
@onready var _proceed_button: Button = %ProceedButton
@onready var _stage: CreationStage = %Stage
@onready var _looks: TabContainer = %Looks
@onready var _face_grid: GridContainer = %FaceGrid
@onready var _hair_grid: GridContainer = %HairGrid
@onready var _beard_grid: GridContainer = %BeardGrid
@onready var _shaven_button: Button = %Shaven
@onready var _body_buttons: Array[Button] = [%BodyMale, %BodyFemale]
@onready var _physique_buttons: Dictionary[StringName, Button] = {&"slim": %BodySlim, &"regular": %BodyRegular, &"athletic": %BodyAthletic}
@onready var _pages: Dictionary[Page, Control] = {
	Page.ABILITIES: %AbilitiesPage, Page.APPEARANCE: %AppearancePage, Page.NAMING: %NamingPage}
@onready var _title: Label = %Title
@onready var _abilities_header: Label = %AbilitiesHeader
@onready var _abilities_list: VBoxContainer = %AbilitiesList

enum Page { ABILITIES, APPEARANCE, NAMING }

## Tab indices, as the .tscn orders them.
const TAB_ATTRIBUTES: int = 0
const TAB_ABILITIES: int = 2
const LOOK_TAB_HAIR: int = 1
const LOOK_TAB_FACIAL_HAIR: int = 2

## How far a page comes in from its side, and how long it takes: BG3's 0.6 s.
const PAGE_SLIDE: float = 700.0
const PAGE_SECONDS: float = 0.6
## Where the person stands on each page, right of the middle, as a share of
## the screen's height: the middle of what the panels leave free.
const PERSON_ASIDE: Dictionary[Page, float] = {
	Page.ABILITIES: 0.17, Page.APPEARANCE: -0.32, Page.NAMING: 0.0}

## The people a new character can be, by body type. The first is who a new
## one starts as.
@export var male_looks: Array[CharacterPreset] = []
@export var female_looks: Array[CharacterPreset] = []
## Skin colours for the face and body picked. White is their own.
@export var skin_colours: SkinColours = preload("res://data/characters/skin/skin_colours.tres")
## Hairstyles, for everybody they fit. The colour is the wearer's own.
@export var hairs: Array[HairStyle] = []
## For hair, for brows and for beards.
@export var hair_colours: Array[HairColour] = []
@export var eye_colours: Array[EyeColour] = []
## Beards and stubble, for the men. The colour is the wearer's own.
@export var facial_hairs: Array[BeardStyle] = []

var _page: Page = Page.ABILITIES
var _look: CharacterPreset = null
## Slim, regular or athletic. Empty is the face's own, until one is picked.
var _physique: StringName = &""
## Null is shaven. Kept when a woman is looked at in between.
var _facial_hair: BeardStyle = null
## Null is the face's own. One picked stays when another face is picked.
var _hair: HairStyle = null
var _tone: Color = Color.WHITE
var _colours := LookColours.new()
## The buttons of each part of LookColours: colour -> button, null being their own.
var _colour_buttons: Dictionary[StringName, Dictionary] = {&"hair": {}, &"brows": {}, &"beard": {}, &"eyes": {}}
var _tone_buttons: Dictionary[Color, Button] = {}
var _hair_buttons: Dictionary[HairStyle, Button] = {}
var _beard_buttons: Dictionary[BeardStyle, Button] = {}
var _face_buttons: Dictionary[CharacterPreset, Button] = {}
var _tab_columns: Dictionary[TabContainer, VBoxContainer] = {}
var _sliding: Tween = null

## Stat ids with a point_buy table, in display order — the rows.
var _attribute_ids: Array[String] = []
var _attribute_values: Dictionary = {}  # String (stat id) -> int
var _skill_values: Dictionary = {}  # String (skill name) -> int (relative level)
var _attribute_rows: Dictionary = {}  # String -> Dictionary (row's own widgets)
var _skill_rows: Dictionary = {}
var _portrait_buttons: Dictionary = {}  # String (res:// path) -> Button, for selection highlighting
var _selected_portrait_path: String = ""

## Level-up mode: the member being levelled, or null when creating.
var _level_up_member: Character = null
## Each row's value when the screen opened — the floor of its "-".
var _floor_attributes: Dictionary = {}  # String -> int
var _floor_skills: Dictionary = {}  # String -> int
## Progression.unspent(_level_up_member), read once on open.
var _points: Dictionary = {}
var _picked_abilities: Array[Ability] = []
var _ability_boxes: Dictionary = {}  # Ability -> CheckBox
## Advantages bought at level-up, one level each. They spend the same
## ability picks (a placeholder rule until advantages get their own cost).
var _picked_advantages: Array[Advantage] = []
var _advantage_boxes: Dictionary = {}  # Advantage -> CheckBox


func _enter_tree() -> void:
	# So main_menu.gd's Start can find this screen without holding a
	# NodePath to it — same find-by-role idiom party_overview/
	# conversation_log/esc_menu already use. In _enter_tree rather than
	# _ready so it's discoverable regardless of sibling _ready order.
	add_to_group("character_creation")


func _ready() -> void:
	# Structural, one-time only: builds the rows/grid and connects their
	# +/-/portrait pressed signals. Must NOT live in reset() — reset() runs
	# on every open, and re-running this would double-connect every one of
	# those signals (or duplicate the rows/buttons outright).
	for definition in StatDatabase.get_bought():
		var id: String = String(definition.id)
		_attribute_ids.append(id)
		_build_row(_attributes_list, definition.display_name, definition.abbreviation, definition.description, id, _attribute_rows, _on_attribute_step)

	for skill in SkillDatabase.get_all():
		var tag: String = "%s/%s" % [skill.controlling_attribute, DIFFICULTY_TAGS.get(skill.difficulty_level, "?")]
		_build_row(_skills_list, skill.skill_name, tag, skill.description, skill.skill_name, _skill_rows, _on_skill_step)

	# Debug builds only (editor runs and debug exports): a release build
	# must not be able to skip character creation.
	_debug_tools.visible = OS.is_debug_build()
	for area_id in DEBUG_START_AREAS:
		_start_area_picker.add_item(DEBUG_START_AREAS[area_id])
		_start_area_picker.set_item_metadata(_start_area_picker.item_count - 1, area_id)
	_start_area_picker.item_selected.connect(func(index: int) -> void:
		start_area = _start_area_picker.get_item_metadata(index))

	_build_portrait_grid()
	_build_faces()
	_build_tones()
	_build_hairs()
	_build_beards()
	_stage.portrait_taken.connect(func(_picture: ImageTexture) -> void:
		if _level_up_member == null:
			_refresh_portrait())
	_build_colours(&"hair", hair_colours, %HairColours, %OwnHairColour)
	_build_colours(&"brows", hair_colours, %BrowColours, %OwnBrowColour)
	_build_colours(&"beard", hair_colours, %BeardColours, %OwnBeardColour)
	_build_colours(&"eyes", eye_colours, %EyeColours, %OwnEyeColour)
	_build_tab_column(_tabs, %TabColumn)
	_build_tab_column(_looks, %LookColumn)
	_looks.tab_changed.connect(func(_tab: int) -> void: _show_whole_figure(false))
	_appearance_button.pressed.connect(go_to.bind(Page.APPEARANCE))
	_abilities_button.pressed.connect(go_to.bind(Page.ABILITIES))
	_proceed_button.pressed.connect(go_to.bind(Page.NAMING))

	# Same reset-on-show idiom as main_menu.gd/esc_menu.gd/stash_panel.gd's
	# own visibility_changed handlers — see this file's header for why a
	# once-at-boot _ready() seed alone isn't enough.
	visibility_changed.connect(_on_visibility_changed)

	# SaveManager.new_game_started is landing in parallel elsewhere in this
	# codebase; guarded both ways (has_signal here, is_connected in
	# _exit_tree) so this file parses and runs whether or not that signal
	# exists yet, and so this persistent screen doesn't leak a connection
	# to an autoload after being freed — see the recorded RefCounted-
	# component/autoload-signal-leak bug class in project memory.
	if SaveManager.has_signal("new_game_started"):
		SaveManager.new_game_started.connect(_on_new_game_started)

	reset()


## Restores every piece of this screen's state to its boot default —
## called once from _ready() (after the structural setup above) and again
## every time the screen becomes visible (_on_visibility_changed below),
## so a second open never shows the previous visit's build. Only ever
## ASSIGNS state; never connects a signal or creates a node — those are
## _ready()'s job, exactly once.
func reset() -> void:
	if not is_instance_valid(_level_up_member):
		_level_up_member = null
	var levelling: bool = _level_up_member != null
	_show_tab(_tabs, TAB_ABILITIES, levelling)
	_name_edit.editable = not levelling
	_debug_tools.visible = OS.is_debug_build() and not levelling
	_back_button.tooltip_text = "Cancel" if levelling else "Back to the title screen"
	_confirm_button.text = "LEVEL UP" if levelling else "VENTURE FORTH"
	_floor_attributes.clear()
	_floor_skills.clear()
	_picked_abilities.clear()
	_picked_advantages.clear()
	if levelling:
		_reset_level_up()
	else:
		_reset_create()
	# Recomputes every row's label/cost/disabled state off the values just
	# reset above, and _update_confirm_state() off all of it together —
	# same refresh calls _on_attribute_step/_on_skill_step already use, so
	# there's no separate "blank state" rendering path to keep in sync.
	_refresh_attributes()
	_refresh_skills()
	_refresh_abilities()
	_update_confirm_state()
	go_to(Page.ABILITIES, false)


func _reset_create() -> void:
	_title.text = "CREATE YOUR CHARACTER"
	_attributes_hint.text = "Every point must be spent. Lowering a score below 10 gives points back."
	_points.clear()
	_name_edit.text = ""

	for id in _attribute_ids:
		_attribute_values[id] = ATTRIBUTE_TABLE.default_value

	for skill in SkillDatabase.get_all():
		_skill_values[skill.skill_name] = SKILL_TABLE.default_value

	_facial_hair = null
	_hair = null
	_physique = &""
	_choose_tone(Color.WHITE)
	for part in _colour_buttons:
		_choose_colour(null, part)
	_choose_look(male_looks[0] if not male_looks.is_empty() else null)
	_tabs.current_tab = TAB_ATTRIBUTES
	_looks.current_tab = 0


## The member as they stand: every row starts at, and cannot go below,
## its current value. The ability list is rebuilt here, not in _ready,
## because what is left to learn depends on who is levelling.
func _reset_level_up() -> void:
	var unit: Character = _level_up_member
	_points = Progression.unspent(unit)
	_title.text = "LEVEL UP  —  %s  (Level %d)" % [unit.get_display_name(), Progression.level]
	_name_edit.text = unit.get_display_name()
	_attributes_hint.text = "Each point raises an attribute by 1."
	_preview_texture.texture = unit.portrait_texture
	if visible:
		_stage.show_person(unit.worn_look())
		_stage.show_beard(unit.facial_hair)
		_stage.show_hair(unit.hair)
		_stage.show_tone(unit.skin_tone)
		_stage.show_colours(unit.colours)

	for id in _attribute_ids:
		var value: int = unit.stats().get_base(StringName(id))
		_attribute_values[id] = value
		_floor_attributes[id] = value

	var known: Dictionary = _known_skills(unit)
	for skill in SkillDatabase.get_all():
		var instance: SkillInstance = known.get(skill.skill_name)
		var value: int = instance.levels_purchased - 1 if instance != null else SKILL_TABLE.default_value
		_skill_values[skill.skill_name] = value
		_floor_skills[skill.skill_name] = value

	for child in _abilities_list.get_children():
		_abilities_list.remove_child(child)
		child.queue_free()
	_ability_boxes.clear()
	var learnable: Array[Ability] = []
	for ability in AbilityDatabase.get_all():
		if Progression.TABLE.is_learnable(ability) and not _knows_ability(unit, ability):
			learnable.append(ability)
	learnable.sort_custom(func(a: Ability, b: Ability) -> bool: return a.ability_name < b.ability_name)
	for ability in learnable:
		var box := CheckBox.new()
		box.text = ability.ability_name
		box.icon = ability.icon
		box.expand_icon = false
		box.toggled.connect(_on_ability_toggled.bind(ability))
		_abilities_list.add_child(box)
		_ability_boxes[ability] = box

	_advantage_boxes.clear()
	var raisable: Array[Advantage] = []
	for advantage in AdvantageDatabase.get_all():
		if unit.advantages().level_of(advantage.id) < advantage.max_level:
			raisable.append(advantage)
	raisable.sort_custom(func(a: Advantage, b: Advantage) -> bool: return a.advantage_name < b.advantage_name)
	if not raisable.is_empty():
		var header := Label.new()
		header.text = "ADVANTAGES"
		_abilities_list.add_child(header)
	for advantage in raisable:
		var level: int = unit.advantages().level_of(advantage.id)
		var box := CheckBox.new()
		box.text = advantage.advantage_name
		if advantage.max_level > 1:
			box.text += "  (level %d → %d)" % [level, level + 1]
		box.tooltip_text = advantage.description
		box.toggled.connect(_on_advantage_toggled.bind(advantage))
		_abilities_list.add_child(box)
		_advantage_boxes[advantage] = box

	_tabs.current_tab = TAB_ATTRIBUTES


## skill name -> SkillInstance.
func _known_skills(unit: Character) -> Dictionary:
	var known: Dictionary = {}
	for instance in unit.skills().get_skills():
		if instance.skill_data != null:
			known[instance.skill_data.skill_name] = instance
	return known


func _knows_ability(unit: Character, ability: Ability) -> bool:
	for owned in unit.abilities:
		if owned != null and owned.ability_name == ability.ability_name:
			return true
	return false


## Level-up mode on `unit`, a member's Character: on the overworld it has
## no body and levels all the same. Returns why it could not open, or ""
## when it did. The state is set BEFORE open(): opening is what runs
## reset(). Only that member's own body being in a running fight refuses.
func open_level_up(unit: Character) -> String:
	if not is_instance_valid(unit):
		return "No one to level up."
	var body: Unit = unit.body
	if is_instance_valid(body) and body.encounter != null and body.encounter.is_running:
		return "Not during a fight."
	if not Progression.has_unspent(unit):
		return "%s has no points to spend." % unit.get_display_name()
	if visible or not UIStack.can_open():
		return "Close the open screen first."
	_level_up_member = unit
	open()
	return ""


func is_levelling_up() -> bool:
	return _level_up_member != null


func _on_visibility_changed() -> void:
	if visible:
		reset()
	else:
		# Whatever closed it, the next open is a new character unless
		# open_level_up says otherwise.
		_level_up_member = null
		_stage.clear()


func _on_new_game_started() -> void:
	_level_up_member = null
	reset()


func _exit_tree() -> void:
	if SaveManager.has_signal("new_game_started") and SaveManager.new_game_started.is_connected(_on_new_game_started):
		SaveManager.new_game_started.disconnect(_on_new_game_started)


## One row per attribute/skill, instanced from point_buy_row.tscn so its
## look is edited in the editor, not here. Only the per-row text and the
## +/- wiring are set from code.
func _build_row(parent: VBoxContainer, label_text: String, tag_text: String, tooltip: String, key: String, row_registry: Dictionary, step_callback: Callable) -> void:
	var row: HBoxContainer = POINT_BUY_ROW.instantiate()
	parent.add_child(row)

	var name_label: Label = row.get_node("NameLabel")
	name_label.text = label_text
	name_label.tooltip_text = tooltip
	var tag_label: Label = row.get_node("TagLabel")
	tag_label.text = tag_text

	var minus: Button = row.get_node("Minus")
	minus.pressed.connect(step_callback.bind(key, -1))
	var plus: Button = row.get_node("Plus")
	plus.pressed.connect(step_callback.bind(key, 1))

	row_registry[key] = {"minus": minus, "plus": plus, "value_label": row.get_node("ValueLabel"), "cost_label": row.get_node("CostLabel")}


func _on_attribute_step(attr: String, delta: int) -> void:
	if not _can_afford_step(ATTRIBUTE_TABLE, _attribute_values, _floor_attributes, ATTRIBUTE_POOL, attr, delta):
		return
	_attribute_values[attr] = _attribute_values[attr] + delta
	_refresh_attributes()


func _on_skill_step(skill_name: String, delta: int) -> void:
	if not _can_afford_step(SKILL_TABLE, _skill_values, _floor_skills, SKILL_POOL, skill_name, delta):
		return
	_skill_values[skill_name] = _skill_values[skill_name] + delta
	_refresh_skills()


## The actual enforcement of "points remaining can never go negative" —
## lives here, not just in the button-disabled state _refresh_* also
## sets. That disabled state exists for real-time UI feedback (so a
## player sees a "+" go dim before ever pressing it), but it's a
## REFLECTION of this rule, not the only thing enforcing it — this
## function has to independently refuse an unaffordable step regardless
## of whether it was reached through a live (non-disabled) button or any
## other future caller.
func _can_afford_step(table: PointBuyTable, values: Dictionary, floors: Dictionary, pool: StringName, key: String, delta: int) -> bool:
	var new_value: int = values[key] + delta
	if new_value < _lowest(table, floors, key) or new_value > _highest(table, floors, key):
		return false
	if delta > 0:
		var marginal_cost: int = _step_cost(table, values[key], new_value)
		if marginal_cost > _remaining(table, values, floors, pool):
			return false
	return true


## Which of Progression's pools a table spends from in level-up mode.
const ATTRIBUTE_POOL := &"attributes"
const SKILL_POOL := &"skills"


## A row's bounds. Creating: the table's. Levelling: from the member's
## current value (no selling back) up to the table's cap — or no higher
## than they already are, for a member authored past it, since the
## table has no price for those values.
func _lowest(table: PointBuyTable, floors: Dictionary, key: String) -> int:
	return floors.get(key, table.min_value)


## Skills and attributes have no cap at level-up (2026-12-09): each +1
## is a plain point, so there is no table price to run out of. Creation
## keeps the table's.
const LEVEL_UP_CAP: int = 99


func _highest(table: PointBuyTable, floors: Dictionary, key: String) -> int:
	if _level_up_member != null:
		return LEVEL_UP_CAP
	return maxi(table.max_value, floors.get(key, table.min_value))


## Points left. Creating: the table's own pool less the whole build.
## Levelling: what the member has unspent less what this visit raised —
## the cost of each row now over its cost at the floor.
func _remaining(table: PointBuyTable, values: Dictionary, floors: Dictionary, pool: StringName) -> int:
	if _level_up_member == null:
		return table.points_remaining(values)
	return int(_points.get(pool, 0)) - _spent(table, values, floors)


func _spent(table: PointBuyTable, values: Dictionary, floors: Dictionary) -> int:
	var spent: int = 0
	for key in values:
		spent += _step_cost(table, floors.get(key, values[key]), values[key])
	return spent


## What raising a row from one value to another costs. Creating: the
## table's price difference. Levelling: plain points, 1 per +1.
func _step_cost(table: PointBuyTable, from: int, to: int) -> int:
	if _level_up_member != null:
		return to - from
	return table.cost_for(to) - table.cost_for(from)


## A row's price column. Creating: what the value costs from the
## table. Levelling: how much this visit has raised it, if anything.
func _cost_text(table: PointBuyTable, floors: Dictionary, key: String, value: int) -> String:
	if _level_up_member == null:
		return "cost %d" % table.cost_for(value)
	var raised: int = value - int(floors.get(key, value))
	return "+%d" % raised if raised > 0 else ""


func _picks_left() -> int:
	return int(_points.get(&"abilities", 0)) - _picked_abilities.size() - _picked_advantages.size()


## Refuses a "+" the instant the NEXT step's marginal cost would exceed
## what's left to spend — points_remaining must never go negative and
## then need clawing back, it should simply not be reachable through the
## UI at all. "-" needs no equivalent guard: lowering a value only ever
## refunds or holds cost steady on both of these tables, it can never
## itself cause an overspend.
func _refresh_attributes() -> void:
	var remaining: int = _remaining(ATTRIBUTE_TABLE, _attribute_values, _floor_attributes, ATTRIBUTE_POOL)
	for id in _attribute_ids:
		var value: int = _attribute_values[id]
		var row: Dictionary = _attribute_rows[id]
		row["value_label"].text = str(value)
		row["cost_label"].text = _cost_text(ATTRIBUTE_TABLE, _floor_attributes, id, value)
		row["minus"].disabled = value <= _lowest(ATTRIBUTE_TABLE, _floor_attributes, id)
		var next_step_cost: int = _step_cost(ATTRIBUTE_TABLE, value, value + 1)
		row["plus"].disabled = value >= _highest(ATTRIBUTE_TABLE, _floor_attributes, id) or next_step_cost > remaining

	_attributes_header.text = "ATTRIBUTES  —  Points remaining: %d" % remaining
	_refresh_summary()
	_update_confirm_state()


## The right-hand summary: every stat of the build so far, bought ones
## first, and the skills that have had anything spent on them.
func _refresh_summary() -> void:
	for child in _summary.get_children():
		_summary.remove_child(child)
		child.queue_free()
	for id in _attribute_ids:
		_add_summary_line(StatDatabase.find(StringName(id)), str(_attribute_values[id]), &"AccentLabel")
	for definition in StatDatabase.get_all():
		if definition.is_derived():
			_add_summary_line(definition, StatDefinition.format(_preview_value(definition.id)), &"")
	var trained: PackedStringArray = []
	for skill_name in _skill_values:
		if _skill_values[skill_name] > SKILL_TABLE.default_value:
			trained.append("%s %+d" % [skill_name, _skill_values[skill_name]])
	_summary_skills.text = "\n".join(trained) if not trained.is_empty() else "None yet"


func _add_summary_line(definition: StatDefinition, value: String, variation: StringName) -> void:
	var line := Label.new()
	line.text = definition.display_name
	line.tooltip_text = definition.description
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.add_child(line)
	var number := Label.new()
	number.text = value
	number.theme_type_variation = variation
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_summary.add_child(number)


## A stat's value for the build so far — the bought values, every other
## stat at its default, nothing applied. What the unit will spawn with.
func _preview_value(id: StringName) -> float:
	var base_of := func(stat_id: StringName) -> int:
		var definition := StatDatabase.find(stat_id)
		return _attribute_values.get(String(stat_id), definition.default_value if definition else 0)
	return StatDatabase.value_of(id, base_of, func(_id: StringName) -> int: return 0)


func _refresh_skills() -> void:
	var remaining: int = _remaining(SKILL_TABLE, _skill_values, _floor_skills, SKILL_POOL)
	for skill_name in _skill_values:
		var value: int = _skill_values[skill_name]
		var row: Dictionary = _skill_rows[skill_name]
		row["value_label"].text = "%+d" % value
		row["cost_label"].text = _cost_text(SKILL_TABLE, _floor_skills, skill_name, value)
		row["minus"].disabled = value <= _lowest(SKILL_TABLE, _floor_skills, skill_name)
		var next_step_cost: int = _step_cost(SKILL_TABLE, value, value + 1)
		row["plus"].disabled = value >= _highest(SKILL_TABLE, _floor_skills, skill_name) or next_step_cost > remaining

	_skills_header.text = "SKILLS  —  Points remaining: %d" % remaining
	_refresh_summary()
	_update_confirm_state()


## A box can be ticked while picks remain; once they are used up only
## the ticked ones stay live, so a pick can always be taken back.
func _refresh_abilities() -> void:
	var left: int = _picks_left()
	for ability in _ability_boxes:
		var box: CheckBox = _ability_boxes[ability]
		box.set_pressed_no_signal(ability in _picked_abilities)
		box.disabled = left <= 0 and not box.button_pressed
	for advantage in _advantage_boxes:
		var box: CheckBox = _advantage_boxes[advantage]
		box.set_pressed_no_signal(advantage in _picked_advantages)
		box.disabled = left <= 0 and not box.button_pressed
	_abilities_header.text = "ABILITIES  —  Picks remaining: %d" % left
	if _level_up_member != null and _ability_boxes.is_empty() and _advantage_boxes.is_empty():
		_abilities_header.text += "  (nothing left to learn)"
	_update_confirm_state()


func _on_ability_toggled(on: bool, ability: Ability) -> void:
	if on and not ability in _picked_abilities and _picks_left() > 0:
		_picked_abilities.append(ability)
	elif not on:
		_picked_abilities.erase(ability)
	_refresh_abilities()


func _on_advantage_toggled(on: bool, advantage: Advantage) -> void:
	if on and not advantage in _picked_advantages and _picks_left() > 0:
		_picked_advantages.append(advantage)
	elif not on:
		_picked_advantages.erase(advantage)
	_refresh_abilities()


## Scans PORTRAITS_DIR directly rather than any authored list — "they're
## all resources already" was the whole point (per the user's own
## framing): a new file dropped in that folder shows up here with no
## code change, same "theoretically infinite by scanning a folder"
## convention SkillDatabase/DemonDatabase already use.
func _build_portrait_grid() -> void:
	# First their own picture, which _refresh_portrait keeps up to date.
	var own := _picture_button(null, PORTRAIT_GRID_CELL_SCALE)
	own.tooltip_text = "As they look"
	own.pressed.connect(_on_portrait_selected.bind(""))
	_portrait_grid.add_child(own)
	_portrait_buttons[""] = own
	for file_name in DirAccess.get_files_at(PORTRAITS_DIR):
		var extension: String = file_name.get_extension().to_lower()
		if extension not in PORTRAIT_EXTENSIONS:
			continue

		var path: String = PORTRAITS_DIR + file_name
		var texture: Texture2D = load(path)
		if not texture:
			continue

		var button := _picture_button(texture, PORTRAIT_GRID_CELL_SCALE)
		button.pressed.connect(_on_portrait_selected.bind(path))
		_portrait_grid.add_child(button)
		_portrait_buttons[path] = button


## A toggle showing a picture, its frame left visible round it so the chosen
## one stands out.
func _picture_button(texture: Texture2D, scale_of_frame: float) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"ChoiceButton"
	button.custom_minimum_size = PORTRAIT_ASPECT_RATIO * scale_of_frame
	button.toggle_mode = true
	var thumb := TextureRect.new()
	thumb.texture = texture
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(thumb)
	thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
	return button


func _on_portrait_selected(path: String) -> void:
	# Pressing the picture already chosen goes back to their own.
	_selected_portrait_path = "" if _selected_portrait_path == path else path
	_refresh_portrait()
	_update_confirm_state()


## The picture this character goes by: one picked from the folder, else their
## own.
func _portrait() -> Texture2D:
	if _selected_portrait_path != "":
		return load(_selected_portrait_path)
	return _own_portrait()


## Taken on the stage as they look now; until it is, the face's own.
func _own_portrait() -> Texture2D:
	if _stage.portrait:
		return _stage.portrait
	if _look and ResourceLoader.exists(_look.portrait):
		return load(_look.portrait)
	return null


func _refresh_portrait() -> void:
	for path in _portrait_buttons:
		_portrait_buttons[path].set_pressed_no_signal(path == _selected_portrait_path)
	(_portrait_buttons[""].get_child(0) as TextureRect).texture = _own_portrait()
	_preview_texture.texture = _portrait()


## One button for each person of both body types, showing their own portrait.
func _build_faces() -> void:
	for look in male_looks + female_looks:
		var button := _picture_button(load(look.portrait) if ResourceLoader.exists(look.portrait) else null, FACE_SCALE)
		button.pressed.connect(func() -> void:
			_choose_look(look)
			_show_whole_figure(false))
		_face_grid.add_child(button)
		_face_buttons[look] = button
	_body_buttons[0].pressed.connect(_choose_body.bind(male_looks))
	_body_buttons[1].pressed.connect(_choose_body.bind(female_looks))
	for physique in _physique_buttons:
		_physique_buttons[physique].pressed.connect(_choose_physique.bind(physique))


func _build_beards() -> void:
	_shaven_button.pressed.connect(_choose_facial_hair.bind(null))
	for style in facial_hairs:
		if not style.is_available():
			continue
		var button := _picture_button(load(style.picture) if ResourceLoader.exists(style.picture) else null, FACE_SCALE)
		button.tooltip_text = style.display_name
		button.pressed.connect(_choose_facial_hair.bind(style))
		_beard_grid.add_child(button)
		_beard_buttons[style] = button


func _build_tones() -> void:
	%OwnSkinColour.pressed.connect(_choose_tone.bind(Color.WHITE))
	_tone_buttons[Color.WHITE] = %OwnSkinColour
	for tone in skin_colours.choices:
		var button := _swatch_button(tone)
		button.custom_minimum_size = TONE_SIZE
		button.pressed.connect(_choose_tone.bind(tone))
		%SkinColours.add_child(button)
		_tone_buttons[tone] = button


func _swatch_button(colour: Color) -> Button:
	var button := _picture_button(null, 1.0)
	button.custom_minimum_size = SWATCH_SIZE
	var swatch := ColorRect.new()
	swatch.color = colour
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(swatch)
	swatch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	return button


func _choose_tone(tone: Color) -> void:
	_tone = tone
	for other in _tone_buttons:
		_tone_buttons[other].set_pressed_no_signal(other == tone)
	if visible:
		_stage.show_tone(tone)


func _build_colours(part: StringName, colours: Array, grid: GridContainer, own: Button) -> void:
	own.pressed.connect(_choose_colour.bind(null, part))
	_colour_buttons[part][null] = own
	for colour: Resource in colours:
		var button := _swatch_button(colour.swatch)
		button.tooltip_text = colour.display_name
		button.pressed.connect(_choose_colour.bind(colour, part))
		grid.add_child(button)
		_colour_buttons[part][colour] = button


func _choose_colour(colour: Resource, part: StringName) -> void:
	_colours.set(part, colour)
	for other in _colour_buttons[part]:
		_colour_buttons[part][other].set_pressed_no_signal(other == colour)
	if visible:
		_stage.show_colours(_colours)


func _build_hairs() -> void:
	for style in hairs:
		if not style.is_shaved() and not ResourceLoader.exists(style.cut_path()):
			continue
		var button := _picture_button(load(style.picture) if ResourceLoader.exists(style.picture) else null, FACE_SCALE)
		button.tooltip_text = style.display_name
		button.pressed.connect(_choose_hair.bind(style))
		_hair_grid.add_child(button)
		_hair_buttons[style] = button


func _choose_hair(style: HairStyle) -> void:
	_hair = style
	var worn: HairStyle = style if style or not _look else _look.hair
	for other in _hair_buttons:
		_hair_buttons[other].set_pressed_no_signal(other == worn)
	if visible:
		_stage.show_hair(style)


func _choose_facial_hair(style: BeardStyle) -> void:
	_facial_hair = style
	_shaven_button.set_pressed_no_signal(style == null)
	for other in _beard_buttons:
		_beard_buttons[other].set_pressed_no_signal(other == style)
	if visible:
		_stage.show_beard(_worn_facial_hair())


func _worn_facial_hair() -> BeardStyle:
	return null if _look in female_looks else _facial_hair


func _choose_body(looks: Array[CharacterPreset]) -> void:
	if looks.is_empty() or _look in looks:
		_choose_look(_look)
	else:
		_choose_look(looks[0])
	_show_whole_figure(true)


func _choose_physique(physique: StringName) -> void:
	_physique = physique
	_choose_look(_look)
	_show_whole_figure(true)


## The appearance page is close on the face, which shows nothing of a body.
func _show_whole_figure(whole: bool) -> void:
	if _page == Page.APPEARANCE:
		_stage.frame(not whole, PERSON_ASIDE[_page])


## The face picked, in the body type picked.
func _worn_look() -> CharacterPreset:
	return _look.in_physique(_physique) if _look and _physique else _look


func _choose_look(look: CharacterPreset) -> void:
	_look = look
	var female: bool = look in female_looks
	_body_buttons[0].set_pressed_no_signal(not female)
	_body_buttons[1].set_pressed_no_signal(female)
	for other in _face_buttons:
		_face_buttons[other].set_pressed_no_signal(other == look)
		_face_buttons[other].visible = (other in female_looks) == female
	var worn: CharacterPreset = _worn_look()
	for physique in _physique_buttons:
		_physique_buttons[physique].set_pressed_no_signal(worn != null and worn.physique == physique)
		_physique_buttons[physique].disabled = look == null or not look.has_physique(physique)
	# A picture picked for one face is not another's.
	_selected_portrait_path = ""
	_refresh_portrait()
	if visible:
		_stage.show_person(_worn_look())
	_choose_hair(_hair)
	_show_tab(_looks, LOOK_TAB_HAIR, not _hair_buttons.is_empty())
	_show_tab(_looks, LOOK_TAB_FACIAL_HAIR, not female and not _beard_buttons.is_empty())
	_choose_facial_hair(_facial_hair)


## The buttons down the side of a TabContainer, one for each of its tabs.
func _build_tab_column(tabs: TabContainer, column: VBoxContainer) -> void:
	for index in tabs.get_tab_count():
		var button := Button.new()
		button.text = tabs.get_tab_title(index)
		button.theme_type_variation = &"ChoiceButton"
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(0, 44)
		button.pressed.connect(func() -> void:
			tabs.current_tab = index
			# Pressing the open tab's own button would let it up.
			button.set_pressed_no_signal(true))
		column.add_child(button)
	_tab_columns[tabs] = column
	var mark := func(index: int) -> void:
		for other in column.get_child_count():
			(column.get_child(other) as Button).set_pressed_no_signal(other == index)
	tabs.tab_changed.connect(mark)
	mark.call(tabs.current_tab)


func _show_tab(tabs: TabContainer, index: int, shown: bool) -> void:
	tabs.set_tab_hidden(index, not shown)
	(_tab_columns[tabs].get_child(index) as Button).visible = shown


## Brings one page in and sends the others off to their side.
func go_to(page: Page, moving: bool = true) -> void:
	_page = page
	if _sliding:
		_sliding.kill()
	_sliding = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC) if moving and is_inside_tree() else null
	for other in _pages:
		var node: Control = _pages[other]
		var on: bool = other == page
		var at := Vector2.ZERO
		if not on:
			at = Vector2(0.0, PAGE_SLIDE) if other == Page.NAMING else Vector2(PAGE_SLIDE * (-1.0 if other == Page.ABILITIES else 1.0), 0.0)
		if on:
			node.visible = true
		if _sliding == null:
			node.position = at
			node.modulate.a = 1.0 if on else 0.0
			node.visible = on
			continue
		_sliding.tween_property(node, "position", at, PAGE_SECONDS)
		_sliding.tween_property(node, "modulate:a", 1.0 if on else 0.0, PAGE_SECONDS * 0.6)
		if not on:
			_sliding.tween_callback(node.hide).set_delay(PAGE_SECONDS)
	_stage.frame(page == Page.APPEARANCE, PERSON_ASIDE[page])
	_update_confirm_state()
	if page == Page.NAMING and moving:
		_name_edit.grab_focus()
		_name_edit.caret_column = _name_edit.text.length()


## Also writes the line over the buttons, from the same conditions, so a
## dimmed button always says what it is waiting for. PROCEED waits for the
## points, VENTURE FORTH for the name as well.
func _update_confirm_state() -> void:
	if _level_up_member != null:
		_update_level_up_confirm_state()
		return
	var name_given: bool = not _name_edit.text.strip_edges().is_empty()
	var attributes_done: bool = ATTRIBUTE_TABLE.is_valid(_attribute_values)
	var skills_done: bool = SKILL_TABLE.is_valid(_skill_values)
	_confirm_button.disabled = not (name_given and attributes_done and skills_done)
	_confirm_button.visible = _page == Page.NAMING
	_proceed_button.disabled = not (attributes_done and skills_done)
	_proceed_button.visible = _page != Page.NAMING
	_appearance_button.visible = _page == Page.ABILITIES
	_abilities_button.visible = _page != Page.ABILITIES

	var missing: PackedStringArray = []
	if not attributes_done:
		missing.append("%d attribute points" % ATTRIBUTE_TABLE.points_remaining(_attribute_values))
	if not skills_done:
		missing.append("%d skill points" % SKILL_TABLE.points_remaining(_skill_values))
	var said: PackedStringArray = []
	if not missing.is_empty():
		said.append("Still to spend: " + " and ".join(missing))
	if _page == Page.NAMING and not name_given:
		said.append("A name is needed")
	_checklist.text = ".  ".join(said)


## Levelling has nothing it MUST spend — points carry over — so LEVEL UP
## is live as soon as anything changed.
func _update_level_up_confirm_state() -> void:
	var attributes_spent: int = _spent(ATTRIBUTE_TABLE, _attribute_values, _floor_attributes)
	var skills_spent: int = _spent(SKILL_TABLE, _skill_values, _floor_skills)
	for button in [_proceed_button, _appearance_button, _abilities_button]:
		button.visible = false
	_confirm_button.visible = true
	_confirm_button.disabled = attributes_spent == 0 and skills_spent == 0 and _picked_abilities.is_empty() and _picked_advantages.is_empty()
	var lines: PackedStringArray = []
	lines.append("Attributes: %d left" % _remaining(ATTRIBUTE_TABLE, _attribute_values, _floor_attributes, ATTRIBUTE_POOL))
	lines.append("Skills: %d left" % _remaining(SKILL_TABLE, _skill_values, _floor_skills, SKILL_POOL))
	lines.append("Abilities: %d picks left" % _picks_left())
	lines.append("Unspent points carry over.")
	_checklist.text = "   ".join(lines)


func _on_name_text_changed(_new_text: String) -> void:
	_update_confirm_state()


func _on_confirm_pressed() -> void:
	if _confirm_button.disabled:
		return
	if _level_up_member != null:
		_confirm_level_up()
		return

	var record := PartyMemberData.new()
	# A body, like every other unit in the game has. Every stat below is
	# applied over the top of this definition's cascade by
	# PartyManager.spawn_member, so what it actually supplies is the model —
	# which is the whole reason a chargen character had no visuals at all.
	#
	# The body picked here goes on top of it, as record.look.
	record.definition = load("res://data/units/companions/player_character.tres")
	record.is_leader = true
	record.display_name = _name_edit.text.strip_edges()
	record.look = _worn_look()
	record.facial_hair = _worn_facial_hair()
	record.hair = _hair
	record.skin_tone = _tone
	record.colours = _colours.duplicate()
	record.portrait_texture = _portrait()
	record.faction = Unit.PLAYER_FACTION
	# A new character starts whole: every pool at the maximum this build
	# gives it, not the species' — an ST 14 character is not born at 10 HP.
	var pools: Dictionary = {}
	for definition in StatDatabase.get_all():
		if definition.is_pool:
			pools[String(definition.id)] = floori(_preview_value(definition.id))
	record.stats = {"stats": _attribute_values.duplicate(), "pools": pools}
	# Matches the other 3 hand-placed party members' own shared color,
	# authored directly on each of them in test_arena.tscn — visual party
	# consistency, not a Unit-script default. Belongs on the record itself
	# (not patched on after spawning, as this used to be) so it survives
	# every subsequent world reload the same way every other field does —
	# see PartyManager.spawn_member(), which now restores it unconditionally.
	record.selected_color = Color(0.156863, 1, 1, 0.627451)
	# Only the 4 abilities named as "standard for every unit" — a freshly
	# created blank character hasn't earned a spellbook by design; richer
	# abilities come from a future debug menu, not chargen.
	record.abilities = [
		load("res://data/abilities/basic_attack_melee.tres"),
		load("res://data/abilities/jump.tres"),
		load("res://data/abilities/shove.tres"),
		load("res://data/abilities/hide.tres"),
	]

	for skill_name in _skill_values:
		var relative_level: int = _skill_values[skill_name]
		if relative_level == 0:
			continue  # no investment -- matches how an untrained skill just
			# defaults off the controlling attribute
		var skill: Skill = SkillDatabase.find(skill_name)
		if not skill:
			continue
		var skill_record := PartySkillRecord.new()
		skill_record.skill = skill
		# SkillInstance's own baseline is levels_purchased=1 ("just the base
		# attribute+difficulty roll"); Bucket C's own notation calls that
		# same baseline "+0" — the +1 reconciles those two conventions.
		skill_record.levels_purchased = relative_level + 1
		record.skills.append(skill_record)

	PartyManager.pending_leader = record

	# The one place the front end actually loads a world — this is the
	# moment the game proper begins. Nothing here touches GameMode: once a
	# world is focused, the mode reads that world's own get_base_mode().
	# Not close(): travel_area() closes this screen behind the fade.
	WorldManager.travel_area(start_area)


## Writes the visit onto the member's Character — a body, if it has one,
## reads it from there like any other change — and hands Progression what
## was spent.
## Raising a pool's maximum raises its current value by the same amount
## (more ST is more HP now, not after a rest); nothing is ever lowered.
func _confirm_level_up() -> void:
	var unit: Character = _level_up_member
	if not is_instance_valid(unit):
		close()
		return
	var attributes_spent: int = _spent(ATTRIBUTE_TABLE, _attribute_values, _floor_attributes)
	var skills_spent: int = _spent(SKILL_TABLE, _skill_values, _floor_skills)
	if not Progression.spend(unit, attributes_spent, skills_spent, _picked_abilities.size() + _picked_advantages.size()):
		push_warning("Level up: spent more than %s had." % unit.get_display_name())
		return

	var pool_maxes: Dictionary = {}
	for definition in StatDatabase.get_all():
		if definition.is_pool:
			pool_maxes[definition.id] = floori(unit.stats().get_value(definition.id))
	for id in _attribute_ids:
		if _attribute_values[id] != _floor_attributes[id]:
			unit.stats().set_base(StringName(id), _attribute_values[id])
	for pool_id in pool_maxes:
		var gained: int = floori(unit.stats().get_value(pool_id)) - pool_maxes[pool_id]
		if gained > 0:
			unit.stats().set_current(pool_id, unit.stats().get_current(pool_id) + gained)

	var known: Dictionary = _known_skills(unit)
	for skill_name in _skill_values:
		var value: int = _skill_values[skill_name]
		if value == _floor_skills[skill_name]:
			continue
		if known.has(skill_name):
			(known[skill_name] as SkillInstance).levels_purchased = value + 1
			continue
		var skill: Skill = SkillDatabase.find(skill_name)
		if skill == null:
			continue
		var instance := SkillInstance.new()
		instance.skill_data = skill
		instance.levels_purchased = value + 1  # see _on_confirm_pressed's +1
		add_child(instance)  # add_skill reparents, so it needs a parent first
		unit.skills().add_skill(instance)

	for ability in _picked_abilities:
		unit.add_ability(ability)
	for advantage in _picked_advantages:
		unit.advantages().set_level(advantage, unit.advantages().level_of(advantage.id) + 1)

	SystemLog.print("[b]%s levelled up.[/b]" % unit.get_display_name())
	close()


## Debug: a valid build in every field, through the same step and
## selection functions the buttons use, so it can never produce a
## character the UI itself could not. Starts from reset() so it is
## deterministic regardless of what was typed before.
func _on_auto_fill_pressed() -> void:
	_level_up_member = null
	reset()
	_name_edit.text = QUICK_CREATE_NAME

	var attributes: Array[String] = []
	attributes.assign(_attribute_ids)
	_spend_round_robin(attributes, _on_attribute_step, ATTRIBUTE_TABLE, _attribute_values, _floor_attributes, ATTRIBUTE_POOL)

	var skills: Array[String] = []
	for skill_name in QUICK_CREATE_SKILLS:
		if skill_name in _skill_values:
			skills.append(skill_name)
	if skills.is_empty():
		skills.assign(_skill_values.keys())
	_spend_round_robin(skills, _on_skill_step, SKILL_TABLE, _skill_values, _floor_skills, SKILL_POOL)

	_update_confirm_state()


## +1 to each key in turn until the pool is empty or nothing more is
## affordable. Spreads points evenly instead of maxing one stat.
func _spend_round_robin(keys: Array[String], step: Callable, table: PointBuyTable, values: Dictionary, floors: Dictionary, pool: StringName) -> void:
	var progressed: bool = true
	while progressed and table.points_remaining(values) > 0:
		progressed = false
		for key in keys:
			if table.points_remaining(values) <= 0:
				break
			if _can_afford_step(table, values, floors, pool, key, 1):
				step.call(key, 1)
				progressed = true


## Debug: auto-fill, then straight into the game.
func _on_quick_create_pressed() -> void:
	_on_auto_fill_pressed()
	if _confirm_button.disabled:
		push_warning("Quick create: auto-fill did not produce a valid build — %s" % _checklist.text.replace("\n", "; "))
		return
	_on_confirm_pressed()


func _on_back_pressed() -> void:
	if _level_up_member != null:
		close()  # cancel: nothing was written
		return
	# close() first: with no world loaded the mode is read off which front
	# end screen is open, so closing this one is what makes it MAIN_MENU.
	close()
	UIStack.push(get_tree().get_first_node_in_group("main_menu"))
