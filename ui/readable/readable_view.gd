class_name ReadableView
extends UIScreen
## The reader: a book or note (ReadableDefinition) shown full screen, the
## way BG3 opens one. Read from the bag's right-click menu (ContextMenu
## "READ") or from one lying on the ground (ReadInteraction). Reading is
## free: no action, no turn, nothing spent, and the game runs on behind it.
##
## The book itself is a ReadableStage in this screen's own World3D (a
## SubViewport with own_world_3d, like LockpickScreen's lock), so it has
## its own camera and light and leaves the game's world and camera alone.
##
## Space, or a left click, turns a book's page forward; R, or a right
## click, turns it back. Escape or the close button closes it; so does a
## fight starting. It sits on its own CanvasLayer (LAYER) over the HUD and
## the character sheet, and blocks input below while it is up.

const SCENE_PATH := "res://ui/readable/readable_view.tscn"
const STAGE_SCENE: PackedScene = preload("res://ui/readable/readable_stage.tscn")
## Over the main UI (MainRoot's CanvasLayer, 1) and the interactable
## highlight (5), under the screen fade (10).
const LAYER := 8

## The reader that is up, or null. One at a time.
static var active: ReadableView = null

var readable: ReadableDefinition
var stage: ReadableStage

@onready var _viewport: SubViewport = $View/Viewport
@onready var _title: Label = $Title
@onready var _hint: Label = $Hint
@onready var _close_button: Button = $Close


## Opens the reader on readable. Null if there is nothing to read or a
## reader is already up. Callers decide whether now is a time to read
## (the bag can always; ReadInteraction checks the world is free).
static func read(what: ReadableDefinition) -> ReadableView:
	if what == null or active != null:
		return null
	var tree := Engine.get_main_loop() as SceneTree
	var layer := CanvasLayer.new()
	layer.name = "ReadableLayer"
	layer.layer = LAYER
	tree.root.add_child(layer)
	var view: ReadableView = (load(SCENE_PATH) as PackedScene).instantiate()
	view.readable = what
	view.visible = false
	layer.add_child(view)
	active = view
	view.open()
	view.grab_focus()
	return view


func _ready() -> void:
	hides_hud = true
	blocks_input_below = true
	stage = STAGE_SCENE.instantiate()
	stage.readable = readable
	_viewport.add_child(stage)
	_title.text = readable.title if readable else ""
	_hint.text = ("Space or click: next page    R or right click: back    Esc: close"
			if stage.is_book() else "Esc: close")
	_close_button.pressed.connect(close)
	CombatManager.combat_starting.connect(_on_combat_starting)
	visibility_changed.connect(func():
		if not visible:
			_finish())


func _gui_input(event: InputEvent) -> void:
	if stage == null:
		return
	var key := event as InputEventKey
	if key and key.pressed and not key.echo:
		if key.physical_keycode == KEY_SPACE:
			stage.turn(true)
			accept_event()
		elif key.physical_keycode == KEY_R:
			stage.turn(false)
			accept_event()
		return
	var button := event as InputEventMouseButton
	if button and button.pressed:
		if button.button_index == MOUSE_BUTTON_LEFT:
			stage.turn(true)
		elif button.button_index == MOUSE_BUTTON_RIGHT:
			stage.turn(false)
		accept_event()


func _on_combat_starting() -> void:
	close()


## Every way out ends here: Escape or the close button (UIStack popping
## the screen), a fight, or a world change (UIStack.close_all).
func _finish() -> void:
	if active == self:
		active = null
	if CombatManager.combat_starting.is_connected(_on_combat_starting):
		CombatManager.combat_starting.disconnect(_on_combat_starting)
	var layer := get_parent()
	if is_instance_valid(layer):
		layer.queue_free()


func _exit_tree() -> void:
	if active == self:
		active = null
		if UIStack.is_open(self):
			UIStack.pop(self)
