class_name ThrowPickIntent
extends PlayerIntent
## What a click means while the hotbar's Throw picker is choosing what to
## throw: a left click on a thing lying in the world (an item on the
## ground, a prop that can be moved) picks it, exactly as its right-click
## Throw would (ThrowInteraction). Any other click only ends the picking.
##
## Pushed by DockSlot when the picker opens (begin) and popped by the
## first click, by a pick from the list, by the list closing without a
## world click, or by any ability being armed. The throw itself is
## ThrowAbility's; this only picks.

## Loaded on use, as GroundItem does: the option names this script's users.
const THROW_PATH: String = "res://data/interactions/throw.tres"

var thrower: Unit
var _router: Node


## Starts picking for `thrower`. Null when there is no world to click in.
static func begin(for_unit: Unit) -> ThrowPickIntent:
	var router: Node = for_unit.get_tree().get_first_node_in_group(&"click_router")
	if router == null:
		return null
	var picking := ThrowPickIntent.new()
	picking.thrower = for_unit
	picking._router = router
	router.push_intent(picking)
	AbilityManager.ability_armed.connect(picking._on_ability_armed)
	return picking


## Ends the picking. Safe to call twice.
func end() -> void:
	if is_instance_valid(_router):
		_router.pop_intent(self)
	if AbilityManager.ability_armed.is_connected(_on_ability_armed):
		AbilityManager.ability_armed.disconnect(_on_ability_armed)


func kind() -> StringName:
	return &"throw_pick"


## The thing under the cursor this unit could be asked to throw, or null.
func pickable(cursor: Cursor) -> Node3D:
	if cursor == null or not is_instance_valid(thrower):
		return null
	var thing: Node3D = cursor.interactable as Node3D
	return thing if thing != null and load(THROW_PATH).is_available(thrower, thing) else null


## Always claims the click: a miss ends the picking rather than walking
## the unit somewhere.
func handle_left_click(_from_router, cursor: Cursor) -> bool:
	var thing: Node3D = pickable(cursor)
	end()
	if thing != null:
		load(THROW_PATH).execute(thrower, thing)
	return true


func handle_right_click(_from_router, _cursor: Cursor) -> bool:
	end()
	return true


func cursor_shape(_from_router, cursor: Cursor) -> int:
	return Input.CURSOR_POINTING_HAND if pickable(cursor) != null else Input.CURSOR_ARROW


func describe() -> String:
	return "picking what to throw"


func _on_ability_armed(armed: Ability) -> void:
	if armed != null:
		end()
