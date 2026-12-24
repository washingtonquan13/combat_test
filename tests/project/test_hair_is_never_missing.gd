extends AiTestCase
## People with a near and a far hair show one of them wherever they first
## appear. The engine starts a part hidden and shows it only once it is its
## margin inside its range, so ranges that merely meet leave a gap of bare
## scalp round the change.


func run() -> void:
	for id: String in ["m1", "w4"]:
		var body: Node = (load("res://scenes/character_models/vitruvian_%s_model.tscn" % id) as PackedScene).instantiate()
		var pairs := 0
		for far: GeometryInstance3D in body.find_children("Far*", "GeometryInstance3D", true, false):
			var near := far.get_parent().get_node(String(far.name).trim_prefix("Far")) as GeometryInstance3D
			pairs += 1
			var near_shows: float = near.visibility_range_end - near.visibility_range_end_margin
			var far_shows: float = far.visibility_range_begin + far.visibility_range_begin_margin
			check("%s: no gap between near and far %s" % [id, near.name], near_shows >= far_shows,
					"near up to %.2f m, far from %.2f m" % [near_shows, far_shows])
		check("%s has a far hair" % id, pairs > 0)
		body.free()
