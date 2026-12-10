extends AiTestCase
## Reading a note lying on the ground (ReadInteraction) opens the reader
## and leaves the note where it was: nothing picked up, nothing spent.

const NOTE: ItemDefinition = preload("res://data/items/tams_note.tres")


func run() -> void:
	var ada: Unit = spawn_unit(&"player", 10, 10, 20, [melee()], Vector3.ZERO)
	await get_tree().process_frame
	var note := ItemInstance.new(NOTE)
	var ground: GroundItem = GroundItem.drop_at_feet(note, ada)
	var read: InteractionOption = null
	for option in ground.get_interactions(ada):
		if option is ReadInteraction:
			read = option
	check("a note on the ground offers Read", read != null)
	if read == null:
		free_spawned()
		return
	read.execute(ada, ground)
	var view := ReadableView.active
	check("the reader opens", view != null and UIStack.is_open(view))
	await get_tree().process_frame
	check("the note is still where it lay, whole", ground.instance == note and note.count == 1 \
			and not ground.is_queued_for_deletion())
	if view:
		view.close()
	await get_tree().process_frame
	check("closing lets go", ReadableView.active == null and not is_instance_valid(view))
	ground.queue_free()
	free_spawned()
