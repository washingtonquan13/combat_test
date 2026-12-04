extends PopupPanel

@onready var use_button: Button = $VBoxContainer/Use
@onready var equip_button: Button = $VBoxContainer/Equip
@onready var drop_button: Button = $VBoxContainer/Drop
@onready var inspect_button: Button = $VBoxContainer/Inspect

var target_item: Item = null

func _ready() -> void:
	use_button.pressed.connect(_on_use_pressed)
	equip_button.pressed.connect(_on_equip_pressed)
	drop_button.pressed.connect(_on_drop_pressed)
	inspect_button.pressed.connect(_on_inspect_pressed)
	popup_hide.connect(queue_free)

func setup(item: Item) -> void:
	target_item = item
	var grid := item.owning_inventory()
	var usable: bool = item.instance != null and item.instance.definition != null 			and item.instance.definition.use != null and grid != null 			and Item._usable_where(item)
	use_button.visible = usable
	use_button.disabled = not ItemUse.can_use(_user(), item.instance) if usable else true


## Who drinks it: the member the character sheet is showing, through their
## body. Null on the overworld, where members have no body.
func _user() -> Unit:
	var sheet := get_tree().get_first_node_in_group("party_overview") as PartyOverview
	if sheet == null or sheet._shown == null:
		return null
	return sheet._shown.body


func _on_use_pressed() -> void:
	if is_instance_valid(target_item):
		var user := _user()
		if ItemUse.can_use(user, target_item.instance):
			ItemUse.use(user, target_item.instance, target_item.owning_inventory().get_container())
	hide()

func _on_equip_pressed() -> void:
	if is_instance_valid(target_item):
		for slot in get_tree().get_nodes_in_group("equip_slots"):
			if slot.accepts_item(target_item):
				var instance: ItemInstance = target_item.instance
				target_item.detach_from_current_location()
				slot.equip(instance)
				break
	hide()

func _on_drop_pressed() -> void:
	# No world-drop system exists yet, so this discards the item outright.
	if is_instance_valid(target_item):
		target_item.detach_from_current_location()
	hide()

func _on_inspect_pressed() -> void:
	# No inspect panel exists yet.
	hide()
