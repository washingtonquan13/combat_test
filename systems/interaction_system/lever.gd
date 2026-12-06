class_name Lever
extends Node
## Drop this under a prop to make it a lever: "Pull" (PullLeverInteraction)
## throws it once, and it unlocks the Lock on `target` (a chest today; a
## door later). A secret lever is the same prop with a Hidden beside this.
## Saved through the prop's persistent_id, as Lock is.

signal pulled_by(actor: Unit)

## The prop whose Lock this lever releases, from this node.
@export var target: NodePath
@export var pulled: bool = false


static func find_on(node: Node) -> Lever:
	if node == null:
		return null
	for child in node.get_children():
		if child is Lever:
			return child
	return null


func pull(actor: Unit) -> void:
	if pulled:
		return
	pulled = true
	var lock: Lock = Lock.find_on(get_node_or_null(target))
	if lock:
		lock.unlock()
	SystemLog.print("%s pulls the lever. Something clicks open." % LogFormat.unit_name(actor))
	pulled_by.emit(actor)


func save_state() -> Dictionary:
	return {"pulled": pulled}


func load_state(state: Dictionary) -> void:
	pulled = bool(state.get("pulled", pulled))
