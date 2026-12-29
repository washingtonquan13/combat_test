extends OverworldNpc
## A peaceful demon in Bellay: the live game's NPC icon, but there is nobody to talk to. It shows its name while the party is near.
## Under a PathFollow3D it strolls along that path, anywhere else it stands. bellay_play.gd moves it.

## Metres a second along its path.
@export var pace := 9.0

@onready var _way := get_parent() as PathFollow3D
@onready var _name_label: Label3D = $NameLabel


func _ready() -> void:
	super()
	_name_label.text = definition.display_name
	_name_label.hide()


func stroll(delta: float) -> void:
	if _way:
		_way.progress += pace * delta


func _on_body_entered(body: Node3D) -> void:
	if body is OverworldAvatar and (body as OverworldAvatar).active:
		_offered_to = body
		_name_label.show()


func _on_body_exited(body: Node3D) -> void:
	if body == _offered_to:
		_offered_to = null
		_name_label.hide()
