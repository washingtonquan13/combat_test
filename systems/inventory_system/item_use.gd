class_name ItemUse
extends RefCounted
## Using an item on its own: its ItemDefinition.use cast by a unit, through
## the same Unit.use_ability every hotbar ability goes through, so turn
## order, the action economy and the combat log all apply unchanged. One
## copy is spent only when the cast actually starts; a refused use (out of
## turn, action already spent, busy) spends nothing.


## Whether user could try instance right now: it has a use and a body to
## cast it. The cast itself may still be refused (Unit.use_ability).
static func can_use(user: Unit, instance: ItemInstance) -> bool:
	return instance != null and instance.definition != null \
			and instance.definition.use != null and is_instance_valid(user)


## user uses one of instance, taken from container. True if it went off.
## Self-cast only for now: the ability targets its user.
static func use(user: Unit, instance: ItemInstance, container: ItemContainer) -> bool:
	if not can_use(user, instance):
		return false
	var ability: Ability = instance.definition.use
	var started := [false]
	var on_started := func(_attacker: Unit, _target, used: Ability) -> void:
		if used == ability:
			started[0] = true
	user.ability_use_started.connect(on_started)
	# Not awaited: use_ability decides and emits ability_use_started in
	# this frame, before its first await, so started is known on return.
	user.use_ability(ability, user)
	user.ability_use_started.disconnect(on_started)
	if not started[0]:
		return false
	if instance.count > 1:
		instance.count -= 1
	elif container:
		container.remove(instance)
	return true
