extends AiTestCase
## People with a near and a far hair show one of them wherever they first
## appear. The engine starts a part hidden and shows it only once it is its
## margin inside its range, so ranges that merely meet leave a gap of bare
## scalp round the change.


func run() -> void:
	_far_hair_is_the_same_hair()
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


## Seen from afar a hairstyle draws the first so many of its hairs. Baked wrongly these lists point nowhere, and hair flies
## across the screen (bake_hair.gd, _put_lists_right).
func _far_hair_is_the_same_hair() -> void:
	var folder := "res://assets/characters/hair/"
	var lists := 0
	var wrong: Array[String] = []
	for style in DirAccess.get_directories_at(folder):
		if not ResourceLoader.exists(folder + style + "/cut.res"):
			continue
		for surface: Dictionary in load(folder + style + "/cut.res").hairs.get("_surfaces"):
			var shorter: Array = surface.get("lods", [])
			for i in range(1, shorter.size(), 2):
				lists += 1
				if shorter[i] != surface.index_data.slice(0, shorter[i].size()):
					wrong.append(style)
	check("hair seen from afar is some of the same hair (%d lists)" % lists, wrong.is_empty(), str(wrong))
