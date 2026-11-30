class_name NightScreen
extends UIScreen
## Before the night: one row per living member, each with a job to pick
## (Night.offered: sleep, tend wounds, cook, keep watch) and the odds of
## its roll, then Sleep (Rest.sleep) or Cancel. Opened by a Bed's Sleep
## (SleepInteraction). Built in code, as LockpickScreen is. Part of the
## rest system; see docs/systems/rest.md.

static var active: NightScreen

var bed: Bed
var night: Night
var _summary: Label


## Opens the night for bed. False when it can't open now.
static func begin(on_bed: Bed) -> bool:
	if active != null or on_bed == null or not UIStack.can_open():
		return false
	var layer := CanvasLayer.new()
	layer.name = "NightLayer"
	on_bed.add_child(layer)
	var screen := NightScreen.new()
	screen.name = "NightScreen"
	screen._setup(on_bed)
	layer.add_child(screen)
	active = screen
	CombatManager.combat_started.connect(screen._on_combat_started)
	screen.open()
	return true


func _setup(on_bed: Bed) -> void:
	bed = on_bed
	night = Rest.night_in(bed)
	hides_hud = true
	blocks_input_below = true
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_panel()
	visibility_changed.connect(func():
		if not visible:
			_finish())


func _on_combat_started(_turn_order: Array[Unit]) -> void:
	close()


func _sleep() -> void:
	var on_bed := bed
	var this_night := night
	close()
	Rest.sleep(on_bed, this_night)


## Every way out ends here: Escape or Cancel (UIStack popping the
## screen), Sleep, or a fight.
func _finish() -> void:
	if active == self:
		active = null
	if CombatManager.combat_started.is_connected(_on_combat_started):
		CombatManager.combat_started.disconnect(_on_combat_started)
	var layer := get_parent()
	if is_instance_valid(layer):
		layer.queue_free()


func _exit_tree() -> void:
	if active == self:
		active = null
		if UIStack.is_open(self):
			UIStack.pop(self)


func _build_panel() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.text = "The night"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_summary = Label.new()
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary.modulate = Color(1, 1, 1, 0.75)
	box.add_child(_summary)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	box.add_child(grid)
	for unit: Unit in night.jobs:
		var name_label := Label.new()
		name_label.text = unit.get_display_name()
		grid.add_child(name_label)
		grid.add_child(_job_picker(unit))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var sleep_button := Button.new()
	sleep_button.text = "Sleep" if bed.price <= 0 else "Sleep (%d gold)" % bed.price
	sleep_button.pressed.connect(_sleep)
	buttons.add_child(sleep_button)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.pressed.connect(close)
	buttons.add_child(cancel)
	_update_summary()


func _job_picker(unit: Unit) -> OptionButton:
	var picker := OptionButton.new()
	picker.custom_minimum_size.x = 220
	var offered := night.offered_to(unit)
	for i in offered.size():
		var job: StringName = offered[i]
		var text: String = Night.JOB_NAMES[job]
		if job != Night.SLEEP:
			var level := Night.skill_of(unit, job)
			text += "  (%s)" % ("can't" if level < 0 else "%d%%" % roundi(Night.odds(unit, job) * 100.0))
		picker.add_item(text, i)
		picker.set_item_tooltip(i, Night.JOB_HINTS[job])
	picker.select(offered.find(night.job_of(unit)))
	picker.item_selected.connect(func(index: int) -> void:
		night.jobs[unit] = offered[index]
		_update_summary())
	return picker


func _update_summary() -> void:
	var text: String = "Sleeping in %s." % Night.BED_NAMES.get(night.bed, "a bed")
	if night.bed == &"inn":
		text += " The meal is served."
	var working := 0
	for unit: Unit in night.jobs:
		if night.job_of(unit) != Night.SLEEP:
			working += 1
	if working > 0:
		text += " %d working the night: they recover less." % working
	_summary.text = text
