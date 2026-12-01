class_name UseTerminalInteraction
extends InteractionOption
## Right-click "Use" on a screen (a Terminal, a PersonalComputer): the
## actor walks up to it (reach) and the view cuts to the glass. See
## ScreenProp.use.

func is_available(_actor: Unit, target) -> bool:
	return target is ScreenProp and (target as ScreenProp).can_use()


func execute(actor: Unit, target) -> void:
	(target as ScreenProp).use(actor)
