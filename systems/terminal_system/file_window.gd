class_name FileWindow
extends DeskWindow
## The desktop's one file viewer: a file opened from a FolderWindow shows
## here, its name on the title bar and its text below. Opening another file
## replaces it. Backspace goes back to the folder it came from.

## Backspace was pressed: DesktopOs raises the folder the file came from.
signal back_requested

const SIZE := Vector2(400, 356)

var document: PcDocument
var _text: RichTextLabel


func _init() -> void:
	super("", SIZE)
	var r := content_rect()
	_text = RichTextLabel.new()
	_text.bbcode_enabled = false
	_text.scroll_active = true
	_text.selection_enabled = false
	# Takes the keyboard so the arrows and Page keys scroll it.
	_text.focus_mode = Control.FOCUS_ALL
	_text.position = r.position
	_text.size = r.size
	_text.gui_input.connect(_on_text_input)
	add_child(_text)


func show_document(doc: PcDocument) -> void:
	document = doc
	title = doc.title
	_text.text = ("Dated " + doc.date + "\n\n" if doc.date else "") + doc.body
	_text.scroll_to_line(0)


func focus_content() -> void:
	_text.grab_focus()


func _on_text_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_BACKSPACE:
		_text.accept_event()
		back_requested.emit()
