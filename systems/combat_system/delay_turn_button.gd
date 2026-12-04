extends "res://systems/combat_system/end_turn_button.gd"
## WAIT: delay this turn until after somebody later in the round, the
## way Wrath of the Righteous does it. Press it (or the delay_turn key,
## M by default), then click a gap on the initiative row; the unit acts
## in that gap, this round and from then on. Esc or right click backs
## out. The row builds this button itself, under the acting unit's
## portrait (initiative_row.gd _build_wait_button).
##
## Shown on the same turns as END TURN (same _acting_unit), greyed out
## once the unit has moved or attacked, or when nobody is left to wait
## for. The rule lives in Encounter.delay_targets; this only asks.
##
## A toggle: pressed while the row is picking. The row owns the pick
## (it has the portraits) and reports it back through delay_pick_changed,
## so backing out on the row un-presses this.

var _row: Node = null


func _ready() -> void:
	super._ready()
	toggle_mode = true
	toggled.connect(_on_toggled)


func _refresh() -> void:
	var unit: Unit = _acting_unit()
	visible = unit != null
	disabled = unit == null or not CombatManager.can_delay(unit)
	set_process(visible)


## Whether delaying is still allowed changes with things no signal here
## covers (the first step of a walk, an attack), so while shown it is
## read each frame. One dictionary lookup and a short loop.
func _process(_delta: float) -> void:
	var unit: Unit = _acting_unit()
	var can: bool = unit != null and CombatManager.can_delay(unit)
	disabled = not can
	if not can and button_pressed:
		var row: Node = _initiative_row()
		if row:
			row.cancel_delay_pick()
		else:
			set_pressed_no_signal(false)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or disabled or not event.is_action_pressed(&"delay_turn", false, true):
		return
	get_viewport().set_input_as_handled()
	button_pressed = not button_pressed


## END TURN's press handler is inherited through _ready; a toggle acts on
## toggled instead.
func _on_pressed() -> void:
	pass


func _on_toggled(on: bool) -> void:
	var row: Node = _initiative_row()
	if row == null:
		set_pressed_no_signal(false)
		return
	if not on:
		row.cancel_delay_pick()
		return
	var unit: Unit = _acting_unit()
	if unit == null or not row.begin_delay_pick(unit):
		set_pressed_no_signal(false)


func _initiative_row() -> Node:
	if _row == null or not is_instance_valid(_row):
		_row = get_tree().get_first_node_in_group(&"initiative_row")
		if _row != null and not _row.delay_pick_changed.is_connected(_on_pick_changed):
			_row.delay_pick_changed.connect(_on_pick_changed)
	return _row


func _on_pick_changed(active: bool) -> void:
	set_pressed_no_signal(active)
