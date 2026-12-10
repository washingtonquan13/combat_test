extends PopupPanel
## The right-click menu of an item in the bag. It has no verbs of its
## own: it shows the ones the item offers (Item.get_interactions), one
## button each, named after the verb's label, greyed with the reason
## when the verb says it can't be run right now
## (InteractionOption.refusal).

@onready var _list: VBoxContainer = $VBoxContainer

var target_item: Item = null


func _ready() -> void:
	popup_hide.connect(queue_free)


func setup(item: Item) -> void:
	target_item = item
	var actor: Unit = BagVerb.user()
	for option in item.get_interactions(actor):
		var button := Button.new()
		button.name = option.label
		button.text = option.label_for(actor, item).to_upper()
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var why: String = option.refusal(actor, item)
		button.disabled = why != ""
		button.tooltip_text = why
		button.pressed.connect(_run.bind(option))
		_list.add_child(button)


func _run(option: InteractionOption) -> void:
	if is_instance_valid(target_item):
		option.execute(BagVerb.user(), target_item)
	hide()
