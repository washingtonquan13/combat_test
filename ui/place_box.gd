class_name PlaceBox
extends PanelContainer
## The small box in the party bag's footer an item is dragged onto to put it down in the
## world. The bag fills the screen, so there is no world to drag onto:
## the moment a held item is over this box the bag hides (PartyOverview.
## begin_place) and the same drag goes on over the ground (ItemPlacer).
##
## Greyed out when the shown member has no body to place it by (the
## overworld).

const TEXT: String = "Place in world"
const TIP: String = "Drag an item here to place it in the world"
const TIP_NO_BODY: String = "No one is here to place an item"

var _label: Label


func _ready() -> void:
	custom_minimum_size = Vector2(150.0, 30.0)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 13)
	_label.text = TEXT
	add_child(_label)
	set_usable(true)


func set_usable(usable: bool) -> void:
	tooltip_text = TIP if usable else TIP_NO_BODY
	modulate.a = 1.0 if usable else 0.45


## Never a drop target itself: a held item arriving is the signal.
func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	var sheet := get_tree().get_first_node_in_group("party_overview") as PartyOverview
	if data is Item and sheet and sheet.can_place():
		sheet.begin_place.call_deferred(data)
	return false
