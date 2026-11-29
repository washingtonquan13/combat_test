class_name OverworldNpc
extends Area3D
## Someone standing on the overworld map you can talk to: the same person
## icon the party walks as, coloured green, at a fixed authored spot.
## Walk into range, press Space (see interact_prompt.gd), and a
## conversation opens in the map's own talk band (MapTalkPanel,
## presentation &"map_talk"). Nothing on the map moves for it — no camera,
## no stand-ins — and nobody gets a body: the cast is Characters only, the
## NPC's built here from `definition`, the party's from the travelling
## group (see PartyManager.active).
##
## Offering itself works exactly as OverworldDoor does: to the active
## avatar only, and again when this world gets focus back with the avatar
## still standing in range.

const PROMPT_GROUP: StringName = &"interact_prompt"
## Every NPC on a map, so the map can size them without searching itself.
const GROUP: StringName = &"overworld_npcs"

## Who this is: name, portrait and dialogue_options. The conversation
## opens on the first option that applies (UnitDefinition
## .resolve_dialogue_root).
@export var definition: UnitDefinition
## Overworld NPCs are green; the party is SMT blue, chasers red.
@export var colour: Color = Color(0.2, 0.85, 0.3)
## "Talk to <display name>" when left empty.
@export var prompt_text: String = ""
## How many times larger the icon is drawn. The overworld sets this to its
## avatar_icon_scale, so the NPC and the party are the same size.
@export var icon_scale: float = 1.0
## The edge glow's pulse while the avatar is out of range, then in it —
## livelier when it is the one the prompt is offering.
@export var pulse_depth_idle: float = 0.15
@export var pulse_rate_idle: float = 1.2
@export var pulse_depth_hot: float = 0.55
@export var pulse_rate_hot: float = 3.6

var _prompt: Node
## The avatar the prompt was offered to, so only its leaving withdraws it.
var _offered_to: OverworldAvatar
var _character: Character
var _view_scale := 1.0
var _pivot_height: float
@onready var _spin_pivot: Node3D = $SpinPivot
@onready var _body: GeometryInstance3D = $SpinPivot/person_icon/geometry_0


func _ready() -> void:
	add_to_group(GROUP)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	WorldManager.world_focused.connect(_on_world_focused)
	_pivot_height = _spin_pivot.position.y
	_body.set_instance_shader_parameter(&"body_color", Vector3(colour.r, colour.g, colour.b))
	_set_hot(false)
	set_view_scale(1.0)


## Drawn f times larger again for a camera pulled f times farther away,
## the same rule as OverworldAvatar.set_view_scale (overworld.gd calls both).
func set_view_scale(f: float) -> void:
	_view_scale = f
	var s := icon_scale * _view_scale
	_spin_pivot.scale = Vector3.ONE * s
	_spin_pivot.position.y = _pivot_height * s


func _on_world_focused(_world: Node) -> void:
	if _active_avatar():
		_on_body_entered(_active_avatar())


func _on_body_entered(body: Node3D) -> void:
	if not body is OverworldAvatar or not (body as OverworldAvatar).active:
		return
	_set_hot(true)
	_offered_to = body
	_prompt = get_tree().get_first_node_in_group(PROMPT_GROUP)
	if _prompt:
		_prompt.register(self, _prompt_label())


## Only the avatar the offer was made to: a chaser or another group
## walking through must not take the prompt away from the party.
func _on_body_exited(body: Node3D) -> void:
	if body != _offered_to:
		return
	_offered_to = null
	_set_hot(false)
	if _prompt:
		_prompt.unregister(self)
		_prompt = null


func _set_hot(on: bool) -> void:
	_body.set_instance_shader_parameter(&"pulse_depth", pulse_depth_hot if on else pulse_depth_idle)
	_body.set_instance_shader_parameter(&"pulse_rate", pulse_rate_hot if on else pulse_rate_idle)


## Called by interact_prompt.gd when this NPC is the current candidate.
## Refused while the avatar is on its way into a door, and while anything
## else holds input (Conversations.begin asks that too).
func activate() -> void:
	var avatar := _active_avatar()
	if definition == null or avatar == null or avatar.is_entering() or GameMode.input_is_taken():
		return
	var cast := _cast()
	if cast.is_empty():
		return
	var root: DialogueNode = definition.resolve_dialogue_root(Conversation.new(null, cast))
	if root == null:
		SystemLog.print("%s has nothing to say yet." % definition.display_name)
		return
	var c := Conversation.new(root, cast)
	c.presentation = &"map_talk"
	Conversations.begin(c)


## The same tokens a talk in an area uses (TalkInteraction
## ._build_participants): "npc", "player" and "leader", then every other
## member of the travelling group under its Character's token.
func _cast() -> Dictionary:
	var group: PartyGroup = PartyManager.active()
	if group == null or group.characters.is_empty():
		return {}
	var lead: Character = group.characters[0]
	for member in group.characters:
		if is_instance_valid(member) and member.body_state.get("is_leader", false):
			lead = member
			break
	var cast: Dictionary = {"npc": _npc_character(), "player": lead, "leader": lead}
	for member in group.characters:
		if member == lead or not is_instance_valid(member):
			continue
		var key: String = member.token()
		if cast.has(key):
			key = String(member.name)
		cast[key] = member
	return cast


## Built once, the first time anyone talks to this NPC, and kept as a
## child so it goes when the map does.
func _npc_character() -> Character:
	if _character == null:
		_character = Character.new()
		_character.name = "Character"
		add_child(_character)
		_character.apply_definition(definition)
	return _character


func _active_avatar() -> OverworldAvatar:
	for body in get_overlapping_bodies():
		if body is OverworldAvatar and (body as OverworldAvatar).active:
			return body
	return null


func _prompt_label() -> String:
	if prompt_text != "":
		return prompt_text
	return "Talk to %s" % definition.display_name if definition else "Talk"
