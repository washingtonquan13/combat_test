class_name SocketTool
extends ItemDefinition
## Crafting currency: dragged onto an item, adds one empty socket, up to
## the item's maximum (GearState.max_sockets). Only gear has sockets.


func can_apply_to(target: ItemInstance) -> bool:
	return target.gear != null and target.gear.sockets < target.gear.max_sockets()


func apply_to(target: ItemInstance) -> void:
	target.gear.add_socket()
