class_name MaintainedStrip
extends HFlowContainer
## The maintained spells on a portrait (MaintainedSpell.of_unit): one
## small icon each along the portrait's bottom edge, for what is held on
## this unit and for what this unit pays for elsewhere — the caster's
## side of a spell, as BG3 marks concentration on the caster's portrait.
## Hovering one says what it is, on whom or by whom, and what it costs;
## right-clicking one whose payer the player commands opens a one-line
## menu, End, which ends it then and there (MaintainedSpell.end): free,
## no action, on or off anyone's turn.
##
## Built by UnitPortrait for a live unit. A left click falls through to
## the portrait (the icons pass the mouse on), so clicking an icon still
## selects the unit.
##
## Read, not told: what a unit pays for sits on other units and on the
## ground, and no one signal covers all of it, so the strip looks again a
## few times a second and rebuilds only when the list changed.

const ICON_SIZE := Vector2(18, 18)
const LOOK_EVERY: float = 0.25
## The border of an icon: maintained, unlike any other mark on a portrait.
const RIM := Color(0.55, 0.8, 1.0, 0.95)

var unit: Unit
var _spells: Array[MaintainedSpell] = []
## What the icons were built from, to tell when to rebuild.
var _shown: Array = []


func _init(p_unit: Unit) -> void:
	unit = p_unit
	name = "MaintainedStrip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("h_separation", 2)
	add_theme_constant_override("v_separation", 2)


func _ready() -> void:
	# Along the bottom edge, growing up as it wraps.
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = 3.0
	offset_right = -3.0
	offset_bottom = -3.0
	var timer := Timer.new()
	timer.wait_time = LOOK_EVERY
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)
	refresh()


func refresh() -> void:
	if not is_instance_valid(unit):
		return
	var spells: Array[MaintainedSpell] = MaintainedSpell.of_unit(unit)
	var shown: Array = []
	for spell in spells:
		shown.append([spell.status if spell.status else spell.patch, spell.payer])
	if shown == _shown:
		return
	_shown = shown
	_spells = spells
	for child in get_children():
		if child is PanelContainer:
			child.queue_free()
	for spell in spells:
		add_child(_icon_for(spell))


func _icon_for(spell: MaintainedSpell) -> Control:
	var box := PanelContainer.new()
	box.custom_minimum_size = ICON_SIZE
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	box.tooltip_text = spell.describe(unit)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.1, 0.85)
	style.border_color = RIM
	style.set_border_width_all(1)
	style.set_content_margin_all(1)
	box.add_theme_stylebox_override("panel", style)
	var texture: Texture2D = spell.icon()
	if texture:
		var art := TextureRect.new()
		art.texture = texture
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(art)
	else:
		var letter := Label.new()
		letter.text = spell.spell_name().left(1)
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		letter.add_theme_font_size_override("font_size", 11)
		letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(letter)
	box.gui_input.connect(_on_icon_input.bind(box, spell))
	return box


func _on_icon_input(event: InputEvent, box: Control, spell: MaintainedSpell) -> void:
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_RIGHT or not click.pressed:
		return
	box.accept_event()
	if not spell.can_end() or not spell.is_live():
		return
	var popup := PopupMenu.new()
	add_child(popup)
	popup.add_item("End %s" % spell.spell_name(), 0)
	popup.id_pressed.connect(func(_id: int) -> void:
		spell.end()
		refresh())
	popup.popup_hide.connect(popup.queue_free)
	popup.popup(Rect2(box.get_screen_position() + Vector2(0.0, box.size.y), Vector2.ZERO))
