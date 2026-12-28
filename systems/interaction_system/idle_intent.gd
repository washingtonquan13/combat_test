class_name IdleIntent
extends PlayerIntent
## Nothing armed, nothing pushed, the world accepting orders: a click
## commands whoever is selected.
##
## Left-click priority, unchanged from what the two old owners between
## them did:
##   1. a unit under the cursor — talk to it if it is someone friendly
##      out of a fight (walking up first, see InteractionApproach), else
##      attack it if the acting unit has an ability that routes at it,
##      otherwise select it (additively with select_additive held). This half used to live on Unit itself, in
##      a physics-picked _on_input_event, which is why it needed its own
##      copy of the "is a conversation running" guard and its own copy of
##      the acting-unit rules;
##   2. any other interactable — the verb of its that is marked on_click
##      (InteractionOption.on_click_of; Pick up: walking over first).
##      Otherwise nothing, and the click is NOT consumed (right-click
##      opens its menu);
##   3. ground — a move order.
##
## Right-click: the context menu for whatever is under the cursor. Empty
## ground does nothing, deliberately (move lives on left-click).

func kind() -> StringName:
	return &"idle"


func handle_left_click(router, cursor: Cursor) -> bool:
	if cursor.unit:
		return router.click_unit(cursor.unit)
	if cursor.interactable:
		return click_interactable(cursor.interactable)
	if cursor.ground == null:
		return false
	return router.command_move(cursor.move_point())


## Left-click priority 2 for target: its on_click verb, run for the
## active unit (walking up first). Also what a click on its Alt label does
## (ClickRouter.click_label). An elevator has no one verb to run: it asks
## which floor.
func click_interactable(target: Node) -> bool:
	var actor: Unit = PlayerInteractionState.get_active_unit()
	var option: InteractionOption = InteractionOption.on_click_of(target, actor)
	if option == null:
		return ExitOpening.leads_away(target, actor) and open_menu(target)
	InteractionApproach.run(option, actor, target)
	return true


func handle_right_click(_router, cursor: Cursor) -> bool:
	if cursor.interactable == null:
		return false
	return open_menu(cursor.interactable)


## The context menu for target, for the active unit. True if it opened.
func open_menu(target: Node) -> bool:
	var actor: Unit = PlayerInteractionState.get_active_unit()
	if actor == null:
		return false
	InteractionMenu.open_for(target, actor)
	# Only a click that opened something is consumed; open_for no-ops on
	# a target with no available options and the click falls through.
	return InteractionMenu.is_open()


## Ctrl + wheel / a Ctrl hold set flight altitude while anyone it would
## apply to flies.
func drags_height(router) -> bool:
	return not flying_units_for_altitude(router.active_unit()).is_empty()


## The plane IS the flier's altitude: always on while it flies, so a move
## click lands where the mouse ray crosses that altitude (midair), not on
## the ground below. The active unit's own when it flies, else the first
## selected flier's (an out-of-combat mixed selection).
func standing_height(router) -> Variant:
	var fliers: Array[Unit] = flying_units_for_altitude(router.active_unit())
	if fliers.is_empty():
		return null
	return fliers[0].flight_target_altitude


func clamp_height(h: float) -> float:
	return UnitMovement.clamp_flight_altitude(h)


## When the player moved the plane this frame, every flier it applies to
## takes its height as its target altitude, which the move order and the
## path preview both read (Unit.flight_target_altitude). It stays there
## after Ctrl is let go - on the unit, which is the one place it lives.
func steer(router, cursor: Cursor) -> void:
	if not cursor.height_steered or cursor.plane_height == null:
		return
	for unit in flying_units_for_altitude(router.active_unit()):
		unit.set_flight_altitude(cursor.plane_height)


## Which units the altitude drag applies to. In combat only the acting
## unit can move at all, so it is just that one, if it flies. Out of
## combat a move order goes to the whole selection (see
## FormationPlanner), so the drag does too: every selected flier shares
## the one dragged altitude. Scoping it to the active unit alone was a
## bug once - a mixed selection whose first unit walked silently ignored
## the drag.
func flying_units_for_altitude(active_unit: Unit) -> Array[Unit]:
	var flying: Array[Unit] = []
	if not active_unit:
		return flying
	# The COMMANDED unit's own situation, not whether a fight exists
	# somewhere: a flier standing outside a battle should still be
	# adjustable along with the rest of the selection.
	if active_unit.in_combat():
		if active_unit.is_flying():
			flying.append(active_unit)
		return flying
	for unit in SelectionManager.selected_units:
		if is_instance_valid(unit) and unit.is_flying():
			flying.append(unit)
	return flying


## The path preview, and nothing else. Every aiming overlay stands down
## while nothing is armed — which is what movement_indicator.gd's own
## per-frame "is anything armed?" poll used to say from the other
## direction, once per indicator.
func indicator_ids() -> Array[StringName]:
	return [&"movement", &"hit_chance"]


func describe() -> String:
	return "idle"
