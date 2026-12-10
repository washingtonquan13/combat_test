extends Node
## Opens the real reader (ReadableView) on `readable`. Open
## tools/book/book_demo.tscn and run it (F6). Space / click turns the
## page; R / right click turns it back; Escape closes it. Point `readable`
## at data/readables/tams_note.tres for the note.

@export var readable: ReadableDefinition


func _ready() -> void:
	# The root is still busy adding this scene during its _ready.
	await get_tree().process_frame
	ReadableView.read(readable)
