class_name Character
extends Node
## The rules side of a unit: who someone is on paper, apart from the body
## that stands in a world. A container of the same components a Unit
## always had (UnitStats first; the others move here one at a time) and
## the wiring between them, nothing else: no rules live in this file.
##
## A Unit owns one, as a child named "Character", and forwards its own
## public methods here, so nothing outside Unit changes. The point of the
## split is that a Character also exists WITHOUT a body: a party member
## travelling the overworld, whose group spawns no Units (see
## WorldManager.spawns_party()), is still a whole character the sheet can
## read and edit.
##
## Must work outside the scene tree: Unit's definition setter writes stats
## while the scene is still instantiating, before any child of it is
## ready. So no @onready and no get_tree() here, and every component is
## built on first use.
##
## Signals carry no body. Unit relays each one with itself prepended (see
## Unit._bind_character), so listeners of the Unit signals are unchanged.

signal stat_changed(id: StringName)
signal pool_changed(id: StringName, current: int, maximum: int)

var _stats: UnitStats


func stats() -> UnitStats:
	if _stats == null:
		_stats = UnitStats.new(self)
		_stats.stat_changed.connect(stat_changed.emit)
		_stats.pool_changed.connect(pool_changed.emit)
	return _stats
