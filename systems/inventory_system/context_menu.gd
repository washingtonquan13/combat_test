extends PopupPanel

@onready var open_button: Button = $VBoxContainer/Open
@onready var read_button: Button = $VBoxContainer/Read
@onready var use_button: Button = $VBoxContainer/Use
@onready var pin_button: Button = $VBoxContainer/Pin
@onready var equip_button: Button = $VBoxContainer/Equip
@onready var throw_button: Button = $VBoxContainer/Throw
@onready var drop_button: Button = $VBoxContainer/Drop
@onready var inspect_button: Button = $VBoxContainer/Inspect

var target_item: Item = null

func _ready() -> void:
	open_button.pressed.connect(_on_open_pressed)
	read_button.pressed.connect(_on_read_pressed)
	use_button.pressed.connect(_on_use_pressed)
	pin_button.pressed.connect(_on_pin_pressed)
	equip_button.pressed.connect(_on_equip_pressed)
	throw_button.pressed.connect(_on_throw_pressed)
	drop_button.pressed.connect(_on_drop_pressed)
	inspect_button.pressed.connect(_on_inspect_pressed)
	popup_hide.connect(queue_free)

func setup(item: Item) -> void:
	target_item = item
	var grid := item.owning_inventory()
	var usable: bool = item.instance != null and item.instance.definition != null 			and item.instance.definition.use != null and grid != null 			and Item._usable_where(item)
	use_button.visible = usable
	# Reading needs no body and no turn: it works anywhere, even mid-fight.
	read_button.visible = item.instance != null and item.instance.definition != null 			and item.instance.definition.readable != null
	# A carried crate or body that holds things opens (CarriedPanel).
	open_button.visible = item.instance != null and item.instance.carried != null and item.instance.carried.contents != null
	use_button.disabled = not ItemUse.can_use(_user(), item.instance) if usable else true
	# Pinning needs no body: it is the shown member's hotbar, kept on the
	# Character, so it works on the overworld too.
	var member := _member()
	pin_button.visible = usable and member != null
	if pin_button.visible:
		var pinned: bool = item.instance.definition in member.pinned_items
		pin_button.text = "UNPIN" if pinned else "PIN TO HOTBAR"
	# Dropping needs a body to drop it by: there is none on the overworld.
	drop_button.disabled = _user() == null
	drop_button.tooltip_text = "No one is here to drop it." if drop_button.disabled else ""
	var throw_refusal: String = ThrowAbility.refusal_for(_user(), item.instance) if grid != null else "Take it off first."
	throw_button.disabled = throw_refusal != ""
	throw_button.tooltip_text = throw_refusal


## The member the character sheet is showing.
func _member() -> Character:
	var sheet := get_tree().get_first_node_in_group("party_overview") as PartyOverview
	return sheet._shown if sheet else null


## Who drinks it: the shown member, through their body. Null on the
## overworld, where members have no body.
func _user() -> Unit:
	var member := _member()
	return member.body if member else null


func _on_open_pressed() -> void:
	var sheet := get_tree().get_first_node_in_group("party_overview") as PartyOverview
	if is_instance_valid(target_item) and sheet and target_item.instance.carried.is_locked():
		# Carrying a chest is no way past its lock: put it down to pick it.
		SystemLog.print("It's locked.")
	elif is_instance_valid(target_item) and sheet:
		CarriedPanel.open(target_item.instance.carried, sheet, Vector2(position))
	hide()


## Opens the reader over the sheet. Free: not ItemUse, nothing is spent.
func _on_read_pressed() -> void:
	if is_instance_valid(target_item):
		ReadableView.read(target_item.instance.definition.readable)
	hide()


func _on_use_pressed() -> void:
	if is_instance_valid(target_item):
		var user := _user()
		if ItemUse.can_use(user, target_item.instance):
			ItemUse.use(user, target_item.instance, target_item.owning_inventory().get_container())
	hide()

## Pins or unpins the item's type on the shown member's hotbar.
func _on_pin_pressed() -> void:
	var member := _member()
	if is_instance_valid(target_item) and member:
		var definition: ItemDefinition = target_item.instance.definition
		if definition in member.pinned_items:
			member.unpin_item(definition)
		else:
			member.pin_item(definition)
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

## Arms Throw with this item for the shown member and closes the sheet,
## so the next click in the world throws it. Only for the member being
## commanded: in a fight that is whoever's turn it is.
func _on_throw_pressed() -> void:
	var user := _user()
	if is_instance_valid(target_item) and user:
		SelectionManager.select(user)
		if PlayerInteractionState.get_active_unit() != user:
			SystemLog.print("It is not %s's turn." % LogFormat.unit_name(user))
		else:
			var container: ItemContainer = target_item.owning_inventory().get_container()
			AbilityManager.arm(ThrowAbility.bound(user, target_item.instance, container))
			var sheet := get_tree().get_first_node_in_group("party_overview") as PartyOverview
			if sheet:
				sheet.close()
	hide()

func _on_drop_pressed() -> void:
	# At the shown member's feet. The bag stays open, so several can be
	# dropped one after another.
	var user := _user()
	if is_instance_valid(target_item) and user:
		var instance: ItemInstance = target_item.instance
		target_item.detach_from_current_location()
		GroundItem.drop_at_feet(instance, user)
	hide()

func _on_inspect_pressed() -> void:
	# No inspect panel exists yet.
	hide()
