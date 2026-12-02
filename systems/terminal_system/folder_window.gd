class_name FolderWindow
extends DeskWindow
## A window showing what is in a PcFolder: its folders first, then its
## files, each as an icon with its name. A double click (or Enter) opens a
## folder in place or a file in the desktop's viewer; Up (or Backspace)
## goes back out. Closed, it starts again from the top.
## The path along the top says where it is (a folder with no sub-folders
## has neither path nor Up).
##
## It only shows: nothing here moves, renames or deletes. The Recycling is
## one of these with a note along the bottom.

## A file was opened. DesktopOs shows it in its FileWindow.
signal open_file(doc: PcDocument)

const SIZE := Vector2(420, 316)
const ROW_HEIGHT := 28
const STATUS_HEIGHT := 24.0

var _root: PcFolder
var _path: Array[PcFolder] = []
var _note := ""
var _up: Button
var _where: Label
var _list: ItemList
var _empty: Label
var _status: Label


func _init(window_title: String, note: String = "") -> void:
	super(window_title, SIZE)
	_note = note
	var r := content_rect()

	_up = Button.new()
	_up.text = "Up"
	_up.focus_mode = Control.FOCUS_NONE
	_up.position = r.position
	_up.size = Vector2(52, ROW_HEIGHT)
	_up.pressed.connect(go_up)
	add_child(_up)

	_where = Label.new()
	_where.position = r.position + Vector2(60, 0)
	_where.size = Vector2(r.size.x - 60, ROW_HEIGHT)
	_where.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_where.clip_text = true
	_where.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_where)

	var list_top := r.position.y + ROW_HEIGHT + 6
	_list = ItemList.new()
	_list.position = Vector2(r.position.x, list_top)
	_list.size = Vector2(r.size.x, r.end.y - list_top - STATUS_HEIGHT - 2)
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.same_column_width = true
	_list.fixed_column_width = 108
	_list.fixed_icon_size = Vector2i(32, 32)
	_list.max_text_lines = 2
	_list.add_theme_constant_override("h_separation", 10)
	_list.add_theme_constant_override("v_separation", 6)
	_list.item_activated.connect(_on_activated)
	_list.gui_input.connect(_on_list_input)
	add_child(_list)

	_empty = Label.new()
	_empty.text = "This folder is empty."
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.add_theme_color_override("font_color", Color(0.45, 0.45, 0.43))
	_empty.position = _list.position
	_empty.size = _list.size
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_empty)

	_status = Label.new()
	_status.position = Vector2(r.position.x + 2, r.end.y - STATUS_HEIGHT)
	_status.size = Vector2(r.size.x - 4, STATUS_HEIGHT)
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_status)


## Shows `folder` from its top. Null shows an empty folder.
func set_folder(folder: PcFolder) -> void:
	_root = folder if folder else PcFolder.new()
	_path = [_root]
	# A folder with nothing inside to open needs neither Up nor a path (the
	# title bar names it): the list takes the row.
	var flat := _root.folders.is_empty()
	_up.visible = not flat
	_where.visible = not flat
	var r := content_rect()
	var list_top := r.position.y + (0.0 if flat else ROW_HEIGHT + 6.0)
	_list.position.y = list_top
	_list.size.y = r.end.y - list_top - STATUS_HEIGHT - 2
	_empty.position = _list.position
	_empty.size = _list.size
	_refresh()


## The folder being shown.
func current() -> PcFolder:
	return _path[-1]


## Back out to the folder this one is in (nothing at the top).
func go_up() -> void:
	if _path.size() > 1:
		var left: PcFolder = _path.pop_back()
		_refresh()
		# The folder just left stays picked, so Enter goes straight back in.
		for i in _list.item_count:
			if _list.get_item_metadata(i) == left:
				_list.select(i)
				_list.ensure_current_is_visible()


func open_folder(folder: PcFolder) -> void:
	_path.append(folder)
	_refresh()


func on_closed() -> void:
	if _root:
		set_folder(_root)


func set_active(on: bool) -> void:
	super.set_active(on)
	DeskWindow.dim_selection(_list, not on)


func focus_content() -> void:
	_list.grab_focus()


func _refresh() -> void:
	var folder := current()
	_list.clear()
	for sub in folder.folders:
		var i := _list.add_item(sub.name, PcIcons.get_picture(PcIcons.Picture.FOLDER))
		_list.set_item_metadata(i, sub)
	for doc in folder.documents:
		var i := _list.add_item(doc.title, PcIcons.get_picture(PcIcons.Picture.FILE))
		_list.set_item_metadata(i, doc)
	_list.get_v_scroll_bar().value = 0
	_empty.visible = folder.is_empty()
	_up.disabled = _path.size() <= 1
	if _list.item_count > 0:
		_list.select(0)
	var names: PackedStringArray = []
	for step in _path:
		names.append(step.name if step.name else title)
	_where.text = " > ".join(names)
	var count := _list.item_count
	var counted := "%d item%s" % [count, "" if count == 1 else "s"]
	_status.text = counted + (". " + _note if _note else "")


func _on_list_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_BACKSPACE:
		go_up()
		_list.accept_event()


func _on_activated(index: int) -> void:
	var picked: Variant = _list.get_item_metadata(index)
	if picked is PcFolder:
		open_folder(picked)
	elif picked is PcDocument:
		open_file.emit(picked)
