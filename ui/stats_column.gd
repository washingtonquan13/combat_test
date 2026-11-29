class_name StatsColumn
extends MarginContainer
## Reusable character-stats block — shown in BOTH party_overview.tscn's
## Inventory and Character tabs (same data, same component, matching
## unit_portrait.gd's own "one shared component instanced wherever it's
## needed" precedent rather than two copies of the same onready refs
## silently drifting out of sync with each other).
##
## The party's level and XP (with LEVEL UP under it while this member has
## points to spend, so the button is wherever the bar is), HP/FP, ST/DX/IQ/HT/Will/Per, Basic Speed, Move (with Air Move for a
## member that can fly), Thrust/Swing; the active defenses and DR; every
## attack the member has now, both weapon sets at once since both are
## always live; its advantages; and its conditions. Hovering a number shows how it is
## reached (stat_tip.gd), so the sheet itself carries no footnotes.
##
## Reads a Character, so a member travelling the overworld (no body) has
## the same sheet. With a body, Parry counts this turn's parries and an
## attack's number its statuses, as the body's own targets do.

@onready var _name_label: Label = %NameLabel
@onready var _hp_value: Label = %HPValue
@onready var _hp_fill: ColorRect = %HPFill
@onready var _fp_value: Label = %FPValue
@onready var _fp_fill: ColorRect = %FPFill
@onready var _xp_value: Label = %XPValue
@onready var _xp_fill: ColorRect = %XPFill
@onready var _level_up_row: HBoxContainer = %LevelUpRow
@onready var _level_up_note: Label = %LevelUpNote
@onready var _st_value: Label = %STValue
@onready var _dx_value: Label = %DXValue
@onready var _iq_value: Label = %IQValue
@onready var _ht_value: Label = %HTValue
@onready var _will_value: Label = %WillValue
@onready var _per_value: Label = %PerValue
@onready var _dr_value: Label = %DRValue
@onready var _move_value: Label = %MoveValue
@onready var _thrust_value: Label = %ThrustValue
@onready var _swing_value: Label = %SwingValue
@onready var _basic_speed_value: Label = %BasicSpeedValue
@onready var _dodge_value: Label = %DodgeValue
@onready var _parry_value: Label = %ParryValue
@onready var _block_value: Label = %BlockValue
@onready var _attack_list: VBoxContainer = %AttackList
@onready var _advantage_list: HFlowContainer = %AdvantageList
@onready var _condition_list: HFlowContainer = %ConditionList

const DIM := Color(1, 1, 1, 0.5)

## LEVEL UP was pressed. The owner opens the level-up screen.
signal level_up_requested


func _ready() -> void:
	%LevelUpButton.pressed.connect(level_up_requested.emit)


func refresh(c: Character) -> void:
	_name_label.text = c.get_display_name()

	_hp_value.text = "%d / %d" % [c.stats().get_current(StatIds.HP), c.stats().get_value(StatIds.HP)]
	_hp_fill.anchor_right = _fraction(c.stats().get_current(StatIds.HP), floori(c.stats().get_value(StatIds.HP)))
	_fp_value.text = "%d / %d" % [c.stats().get_current(StatIds.FP), c.stats().get_value(StatIds.FP)]
	_fp_fill.anchor_right = _fraction(c.stats().get_current(StatIds.FP), floori(c.stats().get_value(StatIds.FP)))
	_refresh_xp()
	_refresh_level_up(c)

	_st_value.text = StatDefinition.format(c.stats().get_value(StatIds.ST))
	_dx_value.text = StatDefinition.format(c.stats().get_value(StatIds.DX))
	_iq_value.text = StatDefinition.format(c.stats().get_value(StatIds.IQ))
	_ht_value.text = StatDefinition.format(c.stats().get_value(StatIds.HT))
	_will_value.text = StatDefinition.format(c.stats().get_value(StatIds.WILL))
	_per_value.text = StatDefinition.format(c.stats().get_value(StatIds.PER))

	_dr_value.text = StatDefinition.format(c.stats().get_value(StatIds.DR))
	_move_value.text = StatDefinition.format(c.stats().get_value(StatIds.MOVE))
	if GrantFlightEffect.granted_by(c.abilities):
		_move_value.text += ", Air %s" % StatDefinition.format(c.stats().get_value(StatIds.AIR_MOVE))

	_thrust_value.text = c.combat_math().describe_damage(UnitCombat.DamageType.THRUST, 0)
	_swing_value.text = c.combat_math().describe_damage(UnitCombat.DamageType.SWING, 0)
	_basic_speed_value.text = "%.2f" % c.stats().get_value(StatIds.BASIC_SPEED)

	_dodge_value.text = str(c.combat_math().dodge_target())
	_parry_value.text = str(_parry(c))
	_block_value.text = str(c.combat_math().block_target()) if c.combat_math().holds_shield() else "–"

	_refresh_tips(c)
	_refresh_attacks(c)
	_refresh_advantages(c)
	_refresh_conditions(c)


## The party's XP, not this member's: WotR-style, everyone shares one total
## and one level (see Progression). Full at the level cap.
func _refresh_xp() -> void:
	var into: Vector2i = Progression.progress()
	if into.y > 0:
		_xp_value.text = "Level %d  ·  %d / %d" % [Progression.level, into.x, into.y]
		_xp_fill.anchor_right = _fraction(into.x, into.y)
		_set_tip(_xp_value, "Party XP %d\nShared by the whole party. %d more for level %d." % [
			Progression.xp, into.y - into.x, Progression.level + 1])
	else:
		_xp_value.text = "Level %d  ·  max" % Progression.level
		_xp_fill.anchor_right = 1.0
		_set_tip(_xp_value, "Party XP %d\nThe highest level there is." % Progression.xp)


## LEVEL UP while this member has points left, with what is left to spend.
## The only way in: levelling happens in this menu, never from a prompt
## over the world.
func _refresh_level_up(c: Character) -> void:
	_level_up_row.visible = Progression.has_unspent(c)
	if not _level_up_row.visible:
		return
	var points: Dictionary = Progression.unspent(c)
	var parts: PackedStringArray = []
	for entry in [[Progression.ATTRIBUTES, "attribute"], [Progression.SKILLS, "skill"],
			[Progression.ABILITIES, "ability"]]:
		var count: int = points.get(entry[0], 0)
		if count > 0:
			parts.append("%d %s" % [count, entry[1]])
	_level_up_note.text = "%s to spend" % "  ·  ".join(parts)


## Why LEVEL UP could not open ("Not during a fight."), in place of what
## is left to spend until the next refresh.
func show_level_up_refusal(why: String) -> void:
	_level_up_note.text = why


## Every hover breakdown. A stat's comes from its own parts; the
## defenses' from UnitCombat's, which the defense targets are built from.
func _refresh_tips(c: Character) -> void:
	for pair in [[_hp_value, StatIds.HP], [_fp_value, StatIds.FP], [_st_value, StatIds.ST],
			[_dx_value, StatIds.DX], [_iq_value, StatIds.IQ], [_ht_value, StatIds.HT],
			[_will_value, StatIds.WILL], [_per_value, StatIds.PER], [_basic_speed_value, StatIds.BASIC_SPEED],
			[_move_value, StatIds.MOVE], [_dr_value, StatIds.DR]]:
		_set_tip(pair[0], _stat_tip(c, pair[1]))
	_set_tip(_dodge_value, StatTip.tip_text("Dodge %d" % c.combat_math().dodge_target(),
			StatDatabase.find(StatIds.DODGE).description, c.combat_math().dodge_parts()))
	_set_tip(_parry_value, StatTip.tip_text("Parry %d" % _parry(c),
			"Against a melee attack: half the attack skill, plus 3. The sheet assumes an armed foe.",
			_parry_parts(c)))
	if c.combat_math().holds_shield():
		_set_tip(_block_value, StatTip.tip_text("Block %d" % c.combat_math().block_target(),
				"With a shield, once a turn: half the attack skill, plus 3.", c.combat_math().block_parts()))
	else:
		_set_tip(_block_value, "Block
Needs a shield in the melee set.")


func _stat_tip(c: Character, id: StringName) -> String:
	var definition := StatDatabase.find(id)
	return StatTip.tip_text("%s %s" % [definition.display_name, StatDefinition.format(c.stats().get_value(id))],
			definition.description, c.stats().breakdown(id))


## On the hover target the value belongs to: a defense tile, the HP/FP
## header row, or the value and its name label in the attribute grid.
func _set_tip(value_label: Label, text: String) -> void:
	var target: Control = value_label.get_parent()
	if target is VBoxContainer:
		target = target.get_parent()
	if target is GridContainer:
		value_label.tooltip_text = text
		target = target.get_child(value_label.get_index() - 1)
	target.tooltip_text = text


## One row per weapon attack: name, damage, the number to roll against
## (no target, so no range or SM), and ½D/Max for a ranged one. Abilities
## with no attack row behind them (Reload) are not attacks.
func _refresh_attacks(c: Character) -> void:
	for child in _attack_list.get_children():
		child.queue_free()
	for ability in c.combat_math().combat_abilities():
		var gear: GearDamageEffect = null
		for effect in ability.effects:
			if effect is GearDamageEffect:
				gear = effect
		if not gear or not gear.row:
			continue
		var detail: String = "%s · %d" % [gear.row.describe_damage(c), _to_hit(c, ability)]
		if gear.row.kind == AttackRow.Kind.RANGED:
			detail += " · %s/%s" % [StatDefinition.format(gear.row.half_damage_range), StatDefinition.format(gear.row.max_range)]
		_attack_list.add_child(_row(ability.ability_name, detail))
	if _attack_list.get_child_count() == 0:
		var none := Label.new()
		none.text = "No attacks."
		none.modulate = DIM
		_attack_list.add_child(none)


## One chip each, with its level where it has levels; hovering says what
## it does.
func _refresh_advantages(c: Character) -> void:
	for child in _advantage_list.get_children():
		child.queue_free()
	var held: Array[AdvantageInstance] = c.advantages().get_all()
	if held.is_empty():
		var none := Label.new()
		none.text = "None"
		none.modulate = DIM
		_advantage_list.add_child(none)
	for instance in held:
		var chip := Label.new()
		chip.text = instance.advantage.advantage_name
		if instance.advantage.max_level > 1:
			chip.text += " %d" % instance.level
		chip.set_script(StatTip)
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		chip.tooltip_text = StatTip.tip_text(chip.text, instance.advantage.description, [])
		_advantage_list.add_child(chip)


func _refresh_conditions(c: Character) -> void:
	for child in _condition_list.get_children():
		child.queue_free()
	var statuses: Array[StatusEffect] = c.statuses().temporary_effects()
	if statuses.is_empty():
		var none := Label.new()
		none.text = "None"
		none.modulate = DIM
		_condition_list.add_child(none)
	for status in statuses:
		var chip := Label.new()
		chip.text = status.status_name
		_condition_list.add_child(chip)


## Parry counts the parries a body has made this turn; a member with no
## body has made none.
func _parry(c: Character) -> int:
	return c.body.parry_target() if c.body else c.combat_math().parry_target(null)


func _parry_parts(c: Character) -> Array[Dictionary]:
	return c.body.parry_parts() if c.body else c.combat_math().parry_parts(null)


## The number to roll with no target. A body adds its statuses' to-hit
## modifiers; without one there are none to add.
func _to_hit(c: Character, ability: Ability) -> int:
	return c.body.to_hit_target(null, ability) if c.body else c.combat_math().base_to_hit(ability)


func _row(left: String, right: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var name_label := Label.new()
	name_label.text = left
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	var value_label := Label.new()
	value_label.text = right
	row.add_child(name_label)
	row.add_child(value_label)
	return row


func _fraction(current: int, maximum: int) -> float:
	if maximum <= 0:
		return 0.0
	return clampf(float(current) / float(maximum), 0.0, 1.0)
