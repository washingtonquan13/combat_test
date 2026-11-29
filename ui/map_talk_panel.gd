class_name MapTalkPanel
extends UIScreen
## The talk band for a conversation on the overworld map: presentation
## &"map_talk" (see OverworldNpc.activate). Nothing moves for it — no
## stand-ins, no staging, no camera — because every one of those presenters
## draws &"dialogue" only. Like NegotiationPanel it is a thin reader: it
## redraws from snapshot() and new transcript entries on `changed`, and
## touches the conversation only through choose().
##
## Shows the speaker's portrait and name, their latest line, the latest
## aside under it (a roll result, an alignment note), and a numbered list:
## the authored choices with their check and cost previews, or the built-in
## Continue / End entry when the node offers nothing. A node that flows
## into the next one shows Continue too, rather than reading on a timer.
## Pick by click, or keys 1-9; Space/Enter takes the built-in entry.
##
## Added by main_root.gd under the HUD CanvasLayer, just above the dice
## popup in draw order, which centres itself above a bottom band of about
## this height (skill_check_dice_popup.gd _BAND_CLEARANCE).

const ASIDE_COLOR: String = "#9a9a9a"
const CHECK_COLOR: String = "#c8b273"

@onready var _portrait: TextureRect = %Portrait
@onready var _speaker_label: Label = %Speaker
@onready var _line_text: RichTextLabel = %LineText
@onready var _aside_text: RichTextLabel = %AsideText
@onready var _choices_text: RichTextLabel = %ChoicesText

var _conversation: Conversation = null
var _seen: int = 0
var _shown_visit: int = -1
## Row number -> the choice's stable id; row 0 is key 1.
var _current_ids: Array[StringName] = []
## The built-in continue/end id on screen, or &"" when the node has
## authored choices.
var _builtin_id: StringName = &""


func _init() -> void:
	hides_hud = true
	blocks_input_below = true
	closes_on_cancel = false


func _ready() -> void:
	visible = false
	_choices_text.meta_clicked.connect(_on_meta_clicked)
	Conversations.follow(self, _on_conversation_began)


func _exit_tree() -> void:
	_release()


func _on_conversation_began(c: Conversation) -> void:
	if c.presentation != &"map_talk":
		return
	_release()
	_conversation = c
	_seen = 0
	_shown_visit = -1
	_current_ids.clear()
	_builtin_id = &""
	_speaker_label.text = ""
	_line_text.text = ""
	_aside_text.text = ""
	_show_portrait("npc")
	c.changed.connect(_on_changed)
	open()
	_on_changed()


func _on_changed() -> void:
	var c: Conversation = _conversation
	if c == null:
		return
	if c.ended:
		_release()
		close()
		return

	while _seen < c.transcript.size():
		_draw_entry(c.transcript[_seen])
		_seen += 1

	var snap: Dictionary = c.snapshot()
	if snap.visit != _shown_visit:
		_shown_visit = snap.visit
		_show_choices(snap)
	# Rows stay up but go quiet while a choice resolves or the dice play;
	# choose() refuses a second pick anyway.
	_choices_text.modulate.a = 0.45 if snap.busy or not snap.waiting.is_empty() else 1.0


## A line replaces the speaker row and clears the aside under it; an
## aside (speaker "") only ever writes the dim line.
func _draw_entry(entry: Dictionary) -> void:
	if entry.kind != &"line":
		_aside_text.text = "[color=%s]%s[/color]" % [ASIDE_COLOR, entry.text]
		return
	_speaker_label.text = entry.name if entry.name != "" else String(entry.speaker).capitalize()
	_line_text.text = entry.text
	_aside_text.text = ""
	_show_portrait(entry.speaker)


func _show_portrait(token: String) -> void:
	var who: Character = _conversation.character_of(token) if _conversation else null
	_portrait.texture = who.portrait_texture if who else null
	_portrait.visible = _portrait.texture != null


func _show_choices(snap: Dictionary) -> void:
	_current_ids.clear()
	_builtin_id = &""
	var lines: Array[String] = []
	for entry in snap.choices:
		if entry.get("builtin", false):
			_builtin_id = entry.id
			continue
		lines.append(_row_text(_current_ids.size(), entry))
		_current_ids.append(entry.id)
	if _current_ids.is_empty() and _builtin_id != &"":
		var last: Dictionary = snap.choices[snap.choices.size() - 1]
		lines.append(_row_text(0, last))
		_current_ids.append(_builtin_id)
	_choices_text.text = "\n".join(lines)


func _row_text(i: int, entry: Dictionary) -> String:
	var tags: Array[String] = []
	if entry.alignment != "":
		tags.append(entry.alignment)
	var check: Dictionary = entry.check
	if not check.is_empty():
		tags.append(_check_text(check))
	for cost in entry.costs:
		tags.append(cost)
	var tag_text: String = ""
	if not tags.is_empty():
		tag_text = "[color=%s][%s][/color] " % [CHECK_COLOR, "] [".join(tags)]
	return "[url=%d]%d. %s%s[/url]" % [i, i + 1, tag_text, entry.text]


## The preview describe_choice computed — the same numbers the roll uses.
## A hidden check names its skill and nothing else.
func _check_text(check: Dictionary) -> String:
	var label: String = str(check.get("skill", "Check"))
	if check.get("hidden", false):
		return label
	return "%s %d" % [label, int(check.target)]


func _unhandled_key_input(event: InputEvent) -> void:
	# Not from behind a screen opened over it (the Esc menu).
	if _conversation == null or not visible or not UIStack.is_top(self):
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	# Physical keys, as the hotbar reads them, so the number row works on
	# any layout.
	var code: Key = key.physical_keycode
	if code >= KEY_1 and code <= KEY_9:
		var row: int = code - KEY_1
		if row < _current_ids.size():
			get_viewport().set_input_as_handled()
			_conversation.choose(_current_ids[row])
	elif code in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		if _builtin_id != &"":
			_conversation.choose(_builtin_id)


func _on_meta_clicked(meta) -> void:
	var row: int = int(meta)
	if _conversation and row >= 0 and row < _current_ids.size():
		_conversation.choose(_current_ids[row])


func _release() -> void:
	if _conversation and _conversation.changed.is_connected(_on_changed):
		_conversation.changed.disconnect(_on_changed)
	_conversation = null
