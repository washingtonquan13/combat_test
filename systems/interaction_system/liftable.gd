class_name Liftable
extends RefCounted
## What hands can do with a thing lying in the world: throw it, drag it
## over the ground, put it in the bag. The thing says so itself, by
## answering these, and nothing else lists classes:
##
##   can_be_thrown(by: Unit) -> bool   it can be thrown right now
##   can_be_dragged() -> bool          it can be dragged right now (PropDrag)
##   can_be_bagged() -> bool           Pick up puts it in the bag
##   as_carried() -> Carried           the bag takes it whole (a crate, a
##                                     body); without it, it is an item
##   weight() -> float                 lb: what lifting it takes
##   throw_label() -> String           its name in the log
##   throw_clearance() -> float        how far from a wall it has to land, m
##   throw_height() -> float           how tall it flies, m
##   fly_to(point, basis, by, via)     flies itself there (a throw, a drag):
##                                     turned to `basis` if given, `by` who
##                                     moved it, `via` a point to pass first
##   is_arcing() -> bool               in that flight now
##   signal landed                     it has come down
##
## A thing answers only what applies to it: a living unit can be thrown
## and nothing else. A new kind of thing joins by answering them; no verb,
## menu or ability has to learn its class.

## The verbs every thing that hands can move is offered, each of which
## asks the thing (InteractionOption.available leaves out the ones that
## don't apply). Loaded on use: the verbs name the things back.
const VERB_PATHS: Array[String] = [
	"res://data/interactions/read.tres",
	"res://data/interactions/throw.tres",
	"res://data/interactions/pick_up.tres",
]


static func verbs() -> Array[InteractionOption]:
	var list: Array[InteractionOption] = []
	for path in VERB_PATHS:
		list.append(load(path))
	return list


static func _answers(thing, method: StringName) -> bool:
	return thing is Object and is_instance_valid(thing) and not thing.is_queued_for_deletion() \
			and thing.has_method(method)


static func throwable(thing, by: Unit) -> bool:
	return _answers(thing, &"can_be_thrown") and thing.can_be_thrown(by)


static func draggable(thing) -> bool:
	return _answers(thing, &"can_be_dragged") and thing.can_be_dragged()


static func baggable(thing) -> bool:
	return _answers(thing, &"can_be_bagged") and thing.can_be_bagged()


## `thing` as something a bag carries whole, or null: it is an item, or
## it can't be carried.
static func carried(thing) -> Carried:
	return thing.as_carried() if _answers(thing, &"as_carried") else null


static func label(thing) -> String:
	return thing.throw_label() if _answers(thing, &"throw_label") else String(thing.name)


static func clearance(thing) -> float:
	return thing.throw_clearance() if _answers(thing, &"throw_clearance") else 0.0


static func height(thing) -> float:
	return thing.throw_height() if _answers(thing, &"throw_height") else 0.0
