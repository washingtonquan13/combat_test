extends HBoxContainer
## Builds and keeps the initiative order row in sync with
## CombatManager.turn_order. HBoxContainer is exactly the right node for
## this level (unlike a single portrait's internal layers — see
## unit_portrait.gd) since here you genuinely want automatic side-by-side
## flow layout for however many combatants are in the row.
##
## Scene setup: attach this script to an HBoxContainer anywhere in your
## combat UI. Assign portrait_scene to unit_portrait.tscn (a Button root
## with unit_portrait.gd attached, exposing a `unit` property and
## set_highlighted()) — shared with party_panel.gd, not turn-order-specific
## despite living in this file's own vocabulary.
##
## Resyncs on every turn_started rather than trying to special-case each
## kind of change (a delay_turn reorder, a death, a normal advance) —
## turn_started already fires after all of those, so reading
## CombatManager.turn_order fresh each time and reordering children to
## match it is simpler and can't drift out of sync with whatever actually
## changed it.
##
## Delay pick: WAIT sits under the acting unit's portrait. Pressing it (or
## M) hangs a ghost of that unit under the row, snapped to the nearest gap
## it may wait in, with a banner saying what is being asked. A left click
## on the row places it there; Esc or right click backs out. The WAIT
## button, ghost and banner are top_level, so the row's layout skips them,
## and _process places them against the portraits' rects.

@export var portrait_scene: PackedScene
## Applied to every portrait regardless of how many are in the row —
## this row's own "don't overpower the rest of the UI" baseline size,
## independent of the dynamic crowding shrink below. 0.75 = 25% smaller
## than a portrait's own authored size (see unit_portrait.tscn), the
## size it'd otherwise render at with only a handful of combatants (too
## few to ever trigger the width-based shrink on its own).
@export var base_scale: float = 0.75
## The row's own target width cap — as combatants are added beyond what
## fits at each portrait's authored size, every portrait shrinks UNIFORMLY
## (both axes by the same factor, see unit_portrait.gd's set_fit_scale/
## _fit_scale) so the whole row still fits within this width instead of
## running off-screen for a large combat, without ever distorting an
## individual portrait's aspect ratio. Combines multiplicatively with
## base_scale above — never scales UP past base_scale itself, only
## shrinks further from there to make room for a crowded row.
@export var max_total_width: float = 800.0

var _slots: Dictionary = {}  # Unit -> Control (the instanced portrait)

## The acting unit is choosing whom to delay after: clicking a portrait
## places it, Esc or right click backs out. delay_turn_button.gd starts
## it and mirrors this as its pressed state.
signal delay_pick_changed(active: bool)

## Who is delaying while a pick is open, else null.
var _delaying: Unit = null
## Who the delaying unit may wait behind, and the gap nearest the mouse.
var _targets: Array[Unit] = []
var _gap_target: Unit = null
var _fit: float = 1.0
var _wait_button: Button = null
var _ghost: Control = null
var _banner: Label = null


func _ready() -> void:
	add_to_group(&"initiative_row")
	_build_wait_button()
	_build_banner()
	CombatManager.combat_started.connect(_on_combat_started)
	CombatManager.turn_started.connect(_on_turn_started)
	CombatManager.combat_ended.connect(_on_combat_ended)
	CombatManager.unit_joined_combat.connect(_on_unit_joined_combat)
	# Which fight this row is about changes when the SELECTION changes,
	# not only when a fight starts — commanding a party member who is not
	# in the battle should not leave somebody else's initiative order on
	# screen, and with a split party that order can belong to another
	# world entirely.
	SelectionManager.selection_changed.connect(_on_selection_changed)
	# And when the world on screen changes. Every other panel already
	# listened to this — party_panel, interact_prompt, the overworld, the
	# music manager — the initiative row was the one that did not, so
	# looking away from a battle left its turn order sitting on screen
	# until something else happened to fire a refresh.
	WorldManager.world_focused.connect(_on_world_focused)


## The fight the COMMANDED unit is in, or null when it is not in one.
##
## Unit.encounter, not CombatManager.turn_order: the latter is the
## FOCUSED encounter's order, which has nothing to do with whoever the
## player is actually directing. Reads the selection rather than
## PlayerInteractionState.get_active_unit() on purpose — during an enemy
## turn there is no commandable unit, but the player is still watching
## that fight and the row should stay.
func _commanded_encounter() -> Encounter:
	# A SELECTION is an opinion: if the player has picked somebody, this
	# row is about their fight, and about nothing if they are not in one.
	# That is what keeps commanding a straggler mid-battle from leaving
	# somebody else's initiative order on screen.
	#
	# Scoped to the world ON SCREEN, because that rule was written when
	# there was one world. Focusing another does not deselect whoever was
	# selected in the one you left, so an unscoped read keeps reporting a
	# fight the player is no longer looking at.
	var context: WorldContext = WorldManager.context()
	var selected_here: bool = false
	for unit in SelectionManager.selected_units:
		if not is_instance_valid(unit):
			continue
		if context and not context.contains(unit):
			continue
		selected_here = true
		if unit.encounter and unit.encounter.is_running:
			return unit.encounter

	# An opinion about THIS world: they picked somebody here and that
	# person is not fighting, so there is no row. A selection left behind
	# in another world is not an opinion about this one, and falls through.
	if selected_here:
		return null

	# NO selection is no opinion, which is not the same thing. Travelling
	# clears the selection, so a group that walks into a fight and joins it
	# had nothing selected and no row appeared until the player clicked
	# somebody — with a battle already running in front of them.
	return _party_fight_on_screen()


## A running fight in the world on screen that the party is actually in.
## Deliberately not "any fight here": a brawl between two NPC factions
## the player is watching is not their initiative order.
func _party_fight_on_screen() -> Encounter:
	var context: WorldContext = WorldManager.context()
	for unit in PartyManager.members:
		if not is_instance_valid(unit) or unit.encounter == null:
			continue
		if not unit.encounter.is_running:
			continue
		if context and not context.contains(unit):
			continue
		return unit.encounter
	return null


## turn_order, minus anyone already freed, as a PLAIN array.
##
## turn_order can hold a combatant freed but not yet pruned — a death
## and the fight's own bookkeeping need not land in the same frame. Two
## hazards follow, and both are errors at the CALL rather than something
## a guard inside could catch: _add_slot takes a typed Unit, which
## rejects a freed object before its body runs, and TypedArray.has()
## rejects one outright. Reported from play as a crash while clicking
## quickly during a fight.
##
## Plain Array, not Array[Unit], on purpose: the point is to stop the
## static Unit type travelling with these values into calls that will
## re-validate it.
func _live_turn_order(encounter: Encounter) -> Array:
	var live: Array = []
	for unit in encounter.turn_order:
		if is_instance_valid(unit):
			live.append(unit)
	return live


func _refresh() -> void:
	# Whatever changed (a turn, the selection, the world on screen), the
	# question the pick was asking is stale.
	cancel_delay_pick()
	var encounter: Encounter = _commanded_encounter()
	if encounter == null:
		_clear_all()
		visible = false
		return

	var live: Array = _live_turn_order(encounter)

	for unit in _slots.keys():
		if is_instance_valid(unit) and live.has(unit):
			continue
		var stale: Control = _slots[unit]
		_slots.erase(unit)
		if is_instance_valid(stale):
			stale.queue_free()

	for unit in live:
		if not _slots.has(unit):
			_add_slot(unit)

	visible = true
	_sync_order()
	_update_highlight()


func _on_world_focused(_world: Node) -> void:
	_refresh()


func _on_selection_changed(_selected_units: Array[Unit]) -> void:
	_refresh()


func _on_combat_started(_turn_order: Array[Unit]) -> void:
	_refresh()


func _on_turn_started(_unit: Unit) -> void:
	_refresh()


func _on_combat_ended(_winning_faction: StringName) -> void:
	cancel_delay_pick()
	_clear_all()


func is_picking_delay() -> bool:
	return _delaying != null


## Opens the pick for `unit`. Refused (false) when it cannot delay or
## its fight is not the one on this row.
func begin_delay_pick(unit: Unit) -> bool:
	cancel_delay_pick()
	var targets: Array[Unit] = CombatManager.delay_targets(unit)
	if targets.is_empty() or unit.encounter != _commanded_encounter():
		return false
	_delaying = unit
	_targets = targets
	for other in _slots:
		var slot: Control = _slots[other]
		if is_instance_valid(slot):
			slot.set_delay_pick(true, targets.has(other))
	if portrait_scene:
		_ghost = portrait_scene.instantiate()
		_ghost.unit = unit
		_ghost.top_level = true
		_ghost.modulate.a = 0.8
		_ignore_mouse(_ghost)
		add_child(_ghost)
		_ghost.set_fit_scale(_fit)
		# top_level: no container sizes it, and a smaller minimum never
		# shrinks a Control on its own.
		_ghost.reset_size()
	_banner.visible = true
	_update_ghost(get_global_mouse_position().x)
	delay_pick_changed.emit(true)
	return true


func cancel_delay_pick() -> void:
	if _delaying == null:
		return
	_delaying = null
	_targets.clear()
	_gap_target = null
	for other in _slots:
		var slot: Control = _slots[other]
		if is_instance_valid(slot):
			slot.set_delay_pick(false)
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	_banner.visible = false
	delay_pick_changed.emit(false)


func _place_delay() -> void:
	var unit: Unit = _delaying
	var target: Unit = _gap_target
	cancel_delay_pick()
	if unit != null and is_instance_valid(unit) and target != null and is_instance_valid(target):
		CombatManager.delay_turn(unit, target)


## Esc or right click backs out of a pick, before the esc menu or a
## right-click move order can take it; a left click on the row (or the
## ghost under it) places. _input, not _unhandled_input: both of those
## are read earlier in the unhandled pass, and a portrait would take the
## click as a select.
func _input(event: InputEvent) -> void:
	if _delaying == null:
		return
	var back_out: bool = event.is_action_pressed(&"ui_cancel")
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		back_out = true
	if back_out:
		get_viewport().set_input_as_handled()
		cancel_delay_pick()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and _pick_area().has_point(event.position):
		get_viewport().set_input_as_handled()
		_update_ghost(event.position.x)
		_place_delay()


func _process(_delta: float) -> void:
	if not visible:
		return
	_place_wait_button()
	if _delaying != null:
		_update_ghost(get_global_mouse_position().x)


## Snaps the ghost to the gap nearest mouse_x. A gap is the space right
## after a unit the actor may wait behind. A click passes its own event
## position: the OS cursor can lag a fast or synthetic click by a frame.
func _update_ghost(mouse_x: float) -> void:
	var separation: float = get_theme_constant("separation")
	var best_x: float = 0.0
	_gap_target = null
	for target in _targets:
		var slot: Control = _slots.get(target)
		if not is_instance_valid(slot):
			continue
		var x: float = slot.global_position.x + slot.size.x + separation * 0.5
		if _gap_target == null or absf(mouse_x - x) < absf(mouse_x - best_x):
			_gap_target = target
			best_x = x
	if _gap_target == null:
		return
	var row: Rect2 = get_global_rect()
	var ghost_bottom: float = row.end.y + 8.0
	if is_instance_valid(_ghost):
		_ghost.global_position = Vector2(best_x - _ghost.size.x * 0.5, row.end.y + 8.0)
		ghost_bottom += _ghost.size.y
	_banner.reset_size()
	_banner.global_position = Vector2(row.get_center().x - _banner.size.x * 0.5, ghost_bottom + 10.0)


## Where a left click places: the row and the strip the ghost hangs in.
func _pick_area() -> Rect2:
	var ghost_h: float = _ghost.size.y if is_instance_valid(_ghost) else 80.0
	return get_global_rect().grow_individual(24.0, 8.0, 24.0, ghost_h + 16.0)


## WAIT under the acting unit's portrait, at its width. Hidden by the
## button itself when it is not a player turn (delay_turn_button.gd).
func _place_wait_button() -> void:
	var encounter: Encounter = _commanded_encounter()
	var current: Unit = encounter.current_unit if encounter else null
	var slot: Control = _slots.get(current) if current != null and is_instance_valid(current) else null
	if not is_instance_valid(slot):
		return
	var rect: Rect2 = slot.get_global_rect()
	_wait_button.size = Vector2(rect.size.x, _wait_button.get_combined_minimum_size().y)
	_wait_button.global_position = Vector2(rect.position.x, rect.end.y + 3.0)


## Same look the button had on the dock.
func _build_wait_button() -> void:
	_wait_button = load("res://systems/combat_system/delay_turn_button.gd").new()
	_wait_button.name = "DelayTurnButton"
	_wait_button.top_level = true
	_wait_button.text = "WAIT"
	_wait_button.focus_mode = Control.FOCUS_NONE
	_wait_button.tooltip_text = "Delay turn (M): choose where in the turn order to act"
	_wait_button.add_theme_font_size_override("font_size", 11)
	_wait_button.add_theme_color_override("font_color", Color(0.878, 0.714, 0.353, 1))
	_wait_button.add_theme_color_override("font_hover_color", Color(1, 0.94, 0.78, 1))
	_wait_button.add_theme_color_override("font_pressed_color", Color(1, 0.94, 0.78, 1))
	_wait_button.add_theme_color_override("font_disabled_color", Color(0.45, 0.4, 0.32, 1))
	var plain := _box(Color(0.114, 0.09, 0.055, 1), Color(0.431, 0.353, 0.22, 1))
	var lit := _box(Color(0.29, 0.212, 0.106, 1), Color(0.949, 0.831, 0.541, 1))
	_wait_button.add_theme_stylebox_override("normal", plain)
	_wait_button.add_theme_stylebox_override("disabled", plain)
	_wait_button.add_theme_stylebox_override("hover", lit)
	_wait_button.add_theme_stylebox_override("pressed", lit)
	_wait_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	add_child(_wait_button)


func _build_banner() -> void:
	_banner = Label.new()
	_banner.top_level = true
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.text = "Choose where in the turn order to wait"
	_banner.add_theme_font_size_override("font_size", 15)
	_banner.add_theme_color_override("font_color", Color(0.949, 0.831, 0.541, 1))
	var box := _box(Color(0.114, 0.09, 0.055, 0.94), Color(0.878, 0.714, 0.353, 1))
	box.content_margin_left = 16.0
	box.content_margin_right = 16.0
	box.content_margin_top = 5.0
	box.content_margin_bottom = 5.0
	_banner.add_theme_stylebox_override("normal", box)
	_banner.visible = false
	add_child(_banner)


func _box(fill: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.content_margin_left = 2.0
	box.content_margin_right = 2.0
	return box


static func _ignore_mouse(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_ignore_mouse(child)


## A unit joining a fight already in progress (a summon, most likely —
## see CombatManager.unit_joined_combat) — _add_slot() alone would just
## append its portrait to the end of the row regardless of where it
## actually landed in turn_order, so _sync_order() runs right after to
## place it correctly immediately rather than leaving it visually
## misordered until whatever the next natural turn_started happens to be.
## A full refresh, not just a slot. Somebody joining can be the moment
## this row becomes relevant at all — a group walking into a fight makes
## it the party's fight — and adding one portrait to a row that is not
## being shown changes nothing.
func _on_unit_joined_combat(_unit: Unit) -> void:
	_refresh()


func _add_slot(unit: Unit) -> void:
	if not portrait_scene:
		return

	var slot: Control = portrait_scene.instantiate()
	# unit must be assigned BEFORE add_child — add_child triggers the
	# slot's _ready() synchronously, and unit_portrait.gd's
	# _ready() reads unit immediately (portrait texture, signal hookups).
	# Setting it after add_child means _ready() already ran and bailed
	# out on a still-null unit by the time this line executes.
	slot.unit = unit
	add_child(slot)
	_slots[unit] = slot

	if not unit.died.is_connected(_on_unit_died):
		unit.died.connect(_on_unit_died)

	_update_fit_scale()


## Removes the slot the instant its unit dies, rather than waiting for
## the next turn boundary — CombatManager doesn't actually filter a dead
## unit out of turn_order until its next _advance_turn(), which could be
## a full round away if the death happened on someone else's turn, so
## relying on that alone would leave a dead unit's portrait sitting in
## the row for a while after the fact.
func _on_unit_died(unit: Unit) -> void:
	if unit not in _slots:
		return
	var slot: Control = _slots[unit]
	if is_instance_valid(slot):
		slot.queue_free()
	_slots.erase(unit)
	_update_fit_scale()


## Computes one shared scale factor from however many portraits are
## currently in the row and applies it to all of them — a single number
## for the whole row rather than per-portrait, since they need to shrink
## TOGETHER to stay the same size as each other, not independently.
## Accounts for HBoxContainer's own inter-child separation, not just raw
## portrait width, so max_total_width is actually respected rather than
## slightly overshot once separation adds up across many combatants.
func _update_fit_scale() -> void:
	var count: int = _slots.size()
	if count == 0:
		return

	var any_slot: Control = _slots.values()[0]
	if not is_instance_valid(any_slot):
		return

	var base_width: float = any_slot.get_base_min_size().x
	if base_width <= 0.0:
		return

	var separation: float = get_theme_constant("separation")
	var natural_total_width: float = base_width * count + separation * max(count - 1, 0)
	var crowding_scale: float = min(1.0, max_total_width / natural_total_width)
	var scale: float = base_scale * crowding_scale
	_fit = scale

	for unit in _slots:
		var slot: Control = _slots[unit]
		if is_instance_valid(slot):
			slot.set_fit_scale(scale)


func _sync_order() -> void:
	var encounter: Encounter = _commanded_encounter()
	if encounter == null:
		return
	for i in encounter.turn_order.size():
		var unit: Unit = encounter.turn_order[i]
		if is_instance_valid(unit) and unit in _slots:
			move_child(_slots[unit], i)


func _update_highlight() -> void:
	for unit in _slots:
		var slot: Control = _slots[unit]
		if not is_instance_valid(slot) or not is_instance_valid(unit):
			continue
		var encounter: Encounter = _commanded_encounter()
		slot.set_highlighted(encounter != null and unit == encounter.current_unit)


func _clear_all() -> void:
	for unit in _slots:
		var slot: Control = _slots[unit]
		if is_instance_valid(slot):
			slot.queue_free()
	_slots.clear()
