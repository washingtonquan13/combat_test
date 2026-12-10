extends AiTestCase
## Everything hands can throw or drag flies by the same call (Liftable's
## contract: fly_to(point, basis, by, via), is_arcing(), signal landed),
## so no ability or drag has to ask what class it holds.

const ARGUMENTS: Array[String] = ["point", "basis", "by", "via"]


func run() -> void:
	var kinds: Dictionary = {"a ground item": GroundItem, "a body": Corpse, "a prop": MovableProp}
	for label in kinds:
		var script: Script = kinds[label]
		var names: Array[String] = []
		var arcing: bool = false
		for method in script.get_script_method_list():
			if method.name == "fly_to":
				for argument in method.args:
					names.append(String(argument.name).trim_prefix("_"))
			elif method.name == "is_arcing":
				arcing = true
		check("%s flies by fly_to(point, basis, by, via)" % label, names == ARGUMENTS, str(names))
		check("%s says when it is in that flight" % label, arcing)
		var lands: bool = false
		for found in script.get_script_signal_list():
			lands = lands or found.name == "landed"
		check("%s says when it has landed" % label, lands)
