extends "res://tools/body_lab/godot/bake_person.gd"
## Makes the padded medieval outfit of one or more finished people into game files: assets/wearables/padded/ID/, and what
## everyone shares (pictures, materials) under .../shared/. The person must have been baked first (bake_person.gd), because
## the skin and shirt that a piece leaves in sight are cut from the person's own.
##
## godot --headless --path . -s res://tools/body_lab/godot/bake_outfit.gd -- --id=w6,w4
##
## Reads reports/body_lab/clothes/ (gambeson_split, sleeve_full, gauntlet_c, boots_medieval) and reports/body_lab/cast/ID/.
## Writes PIECE.scn and PIECE_with_OTHER.scn, as VitruvianBody.dress() looks for them. Each holds the meshes to hang on the
## skeleton, tagged "item", and, as "instead_of", which of the body's own parts they stand in for.

const CLOTHES := "res://reports/body_lab/clothes/"
const GAMBESON := CLOTHES + "padded/gambeson_split/"
const SHEETS := CLOTHES + "padded/gambeson/mould/"
const SLEEVES := CLOTHES + "padded/sleeve_full/"
const GAUNTLETS := CLOTHES + "gauntlet_c/"
const BOOTS := CLOTHES + "boots_medieval/"
const PADDED := "res://assets/wearables/padded/"
## What the lab's hiding data calls the slots (reports/body_lab/clothes/seams.json, more_slots). Its two half sleeves are
## not used: one whole sleeve took their place.
const HALF_SLEEVES := 16 | 32
## So near the wrist (m) the person's own files lack skin, which bare hands beside the padded sleeve need again.
const WRIST := 0.075
## How far below the highest place of a vambrace's upper rim the shirt is cut off, how far above its wrist edge it comes back,
## and how far below the top of a gauntlet's cuff it is cut off (m). Deep, for the openings are wide and one sees into them.
const UNDER_RIM := 0.075
const UNDER_EDGE := 0.014
const UNDER_CUFF := 0.080 # the cuff ends in a point; the low side of its rim lies up to 6 cm below that
## A gauntlet or vambrace holds the shirt this far inside itself (m). Above the cuff the shirt widens again by so much for each metre up.
const PRESS_CLEAR := 0.004
const PRESS_EASE := 0.7
## It is measured in rings so high (m), each in so many directions.
const PRESS_RING := 0.006
const PRESS_WAYS := 24
## A belt over the loose shirt keeps this far off it (m), and is measured in so many directions.
const BELT_CLEAR := 0.002
const BELT_WAYS := 48
## Metal parts are too fine to see from farther than this, and leather straps than that (m).
const METAL_SEEN := 9.0
const STRAPS_SEEN := 18.0

## The settings the outfit was approved with (gambeson_look.gd, sleeve_look.gd, boots_look.gd).
const QUILT := {weave_depth = 0.9, thread_contrast = 1.0, grain_depth = 0.9, fuzz = 0.10, fuzz_spread = 0.5,
		fuzz_colour = Color(0.85, 0.84, 0.72), softness = 0.06, fold_depth = 0.35, polish = 0.5}
const STRAP := {weave_depth = 0.9, thread_contrast = 0.7, polish = 0.6, fold_depth = 0.0}
## Duller than the belt: a lamp overhead lays one highlight over the whole of a strap that lies flat on the chest.
const CHEST_STRAP := {weave_depth = 0.9, thread_contrast = 0.7, polish = 0.25, fold_depth = 0.0}
const GLOVE := {weave_depth = 0.6, thread_contrast = 0.6, polish = 0.45, fold_depth = 0.0}
const GAUNTLET := {weave_depth = 0.6, thread_contrast = 0.6, polish = 0.7, fold_depth = 0.0}
const BOOT := {weave_depth = 0.6, thread_contrast = 0.5, polish = 0.5, fold_depth = 0.0}

var _cast: String
var _body: Skeleton3D # the person as baked for the game
var _made := {} # material name -> the material, saved for everyone


func _start() -> void:
	_shared = PADDED + "shared/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_shared))
	for id: String in _opt["id"].split(","):
		_id = id
		if not _outfit():
			quit(1)
			return
	quit()


func _outfit() -> bool:
	_read.clear()
	_out = PADDED + _id + "/"
	_cast = ProjectSettings.globalize_path(LAB + "cast/" + _id + "/")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	print("== ", _id)
	var coat := _pieces(GAMBESON + "worn/%s.glb" % _id)
	var arms := {}
	for which: String in ["", "_A", "_B"]:
		arms[which] = _pieces(SLEEVES + "worn/%s%s.glb" % [_id, which])
	var gloved := FileAccess.file_exists(GAUNTLETS + "mould/worn/%s.glb" % _id)
	var gloves := _pieces(GAUNTLETS + "mould/worn/%s.glb" % _id) if gloved else {}
	var boots := _pieces(BOOTS + "worn/%s.glb" % _id)
	var worn := _pieces(_cast + "worn.glb")
	var whole := _pieces(_cast + "build/model.glb") # all the skin there is
	var cast := _pieces(_cast + "model.glb") # less what the ordinary clothes hide
	for from: Dictionary in [coat, arms[""], arms["_A"], arms["_B"], boots, worn, whole, cast]:
		if from.is_empty():
			return false
	var hide := _npz(GAMBESON + "work/hide_%s.npz" % _id)
	var hide_arm := _npz(SLEEVES + "work/hide_%s.npz" % _id)
	var hide_hand := _npz(GAUNTLETS + "work/hide_%s.npz" % _id) if gloved else {}
	var numbers := {} # part -> the number each point of the file got from the importer
	for part: String in ["body_1", "body_2"]:
		numbers[part] = _numbers(_cast + "build/model.glb", part)
		for lists: Dictionary in [hide, hide_arm, hide_hand] if gloved else [hide, hide_arm]:
			var all: PackedInt64Array = lists[part]
			lists[part] = PackedInt64Array(numbers[part].keys().map(func(i: int) -> int: return all[i]))
	var inside := PackedInt32Array() # the neck inside the coat's collar, which the ordinary shirt hid
	for i in _npz(GAMBESON + "work/skin_back_%s.npz" % _id).body_1:
		inside.append(numbers.body_1[i])
	var plan := _json(ProjectSettings.globalize_path(GAMBESON + "work/skirt_%s.json" % _id))
	var body := (load(HOME + _id + "/body.scn") as PackedScene).instantiate()
	_body = body.get_node("GeneralSkeleton")

	# --- the coat
	_write("coat", ["Shirt", "Body1"], [
			_item(coat.padded_body, _quilt("coat", "", "linen", 1.3257, 0.024)),
			_item(coat.chest_straps, _leather("chest_strap", SHEETS + "strap_", 3.0, CHEST_STRAP), STRAPS_SEEN),
			_item(coat.chest_straps_1, _iron("strap_buckle"), METAL_SEEN),
			_skin_left("body_1", whole, cast, func(i: int) -> bool: return hide.body_1[i] & ~HALF_SLEEVES or hide_arm.body_1[i], Vector3.INF, inside)])
	var wrist := _wrist(plan)
	for beside: String in ["hands", "vambraces", "gauntlets"] if gloved else ["hands", "vambraces"]:
		var arm: Dictionary = arms[{hands = "", vambraces = "_A", gauntlets = "_B"}[beside]]
		var hands := beside != "gauntlets"
		_write("coat_with_" + beside, ["Body2"], [
				_item(arm.sleeve_full, _sleeve()),
				_skin_left("body_2", whole, cast, func(i: int) -> bool:
					return hide.body_2[i] & ~HALF_SLEEVES or hide_arm.body_2[i] or not hands and hide_hand.body_2[i], wrist)])
	_write("coat_with_wool", [], [_skirt(plan)])
	_write("coat_with_trousers", [], [_skirt(_thicker(plan, coat.leggings, worn.trousers))])

	# --- the belt, which has a place of its own over the coat, and a wider one over the loose shirt
	var belt := [_item(coat.belt_slim, _leather("belt", SHEETS + "belt_", 5.0, STRAP)), _item(coat.buckle, _iron("buckle"), METAL_SEEN)]
	_write("belt_with_coat", [], belt)
	_widen(coat, worn.shirt)
	belt = [_item(coat.belt_slim, _leather("belt", SHEETS + "belt_", 5.0, STRAP)), _item(coat.buckle, _iron("buckle"), METAL_SEEN)]
	_write("belt_with_shirt", [], belt)

	_write("wool", ["Trousers"], [_item(coat.leggings, _quilt("wool", "wool_", "wool", 1.3221, 0.036))])
	boots.boots.mesh.name = "leather_boots" # not the name of the ordinary ones
	_write("leather_boots", ["Boots"], [
			_item(boots.boots, _hide("boots", BOOTS + "mould/tone.png", BOOTS + "mould/normal.png", 24.0, BOOT, 0.55)),
			_item(boots.boot_straps, _leather("boot_strap", BOOTS + "mould/strap_", 3.7, BOOT), STRAPS_SEEN),
			_item(boots.boot_straps_1, _iron("strap_buckle"), METAL_SEEN)])

	# --- hands: vambraces or gauntlets, over the padded sleeve or over the shirt's
	_write("vambraces", [], [_item(arms["_A"].vambrace, _leather("vambrace", SLEEVES + "mould/vambrace_", 6.9, GLOVE))])
	var up := _up_the_arm(worn.shirt, plan)
	var reach := _span(_up_the_arm(arms["_A"].vambrace, plan))
	var loose: Array = worn.shirt.arrays
	var loose_shapes: ImporterMesh = _read[worn.shirt.mesh.mesh.resource_name]
	_press(worn.shirt, arms["_A"].vambrace, plan, reach.y - UNDER_RIM)
	_write("vambraces_with_shirt", ["Shirt"], [_item(worn.shirt, _own_material("Shirt"), 0.0, _keep(_index(worn.shirt),
			func(i: int) -> bool: return up[i] > reach.x + UNDER_EDGE and up[i] < reach.y - UNDER_RIM), "ShirtCut")])
	if gloved:
		_write("gauntlets", [], [
				_item(gloves.gauntlet, _leather("gauntlet", GAUNTLETS + "mould/", 8.6, GAUNTLET)),
				_item(gloves.wrist_strap, _leather("wrist_strap", GAUNTLETS + "mould/strap_", 5.6, GLOVE), STRAPS_SEEN),
				_item(gloves.wrist_strap_1, _iron("strap_buckle"), METAL_SEEN)])
		var cuff := _span(_up_the_arm(gloves.gauntlet, plan)).y - UNDER_CUFF
		print("  the shirt goes into the gauntlets %.0f mm above the wrist" % (cuff * 1000.0))
		worn.shirt.arrays = loose
		_read[worn.shirt.mesh.mesh.resource_name] = loose_shapes
		_press(worn.shirt, gloves.gauntlet, plan, cuff)
		_write("gauntlets_with_shirt", ["Shirt", "Body2"], [
				_item(worn.shirt, _own_material("Shirt"), 0.0, _keep(_index(worn.shirt), func(i: int) -> bool: return up[i] < cuff), "ShirtCut"),
				_skin_left("body_2", whole, cast, func(i: int) -> bool: return hide_hand.body_2[i])])

	body.free()
	var card := 0
	for path: String in _pictures:
		card += _pictures[path]
	var disk := 0
	for file in DirAccess.get_files_at(_out):
		disk += FileAccess.open(_out + file, FileAccess.READ).get_length()
	print("baked the outfit of %s: %.1f MB on disk; pictures on the graphics card %.1f MB, all of it shared" % [_id, disk / 1048576.0, card / 1048576.0])
	return true


## The meshes of a file by name, as {mesh, surface, arrays}; a second surface as NAME_1.
func _pieces(path: String) -> Dictionary:
	var others := _read
	_read = {}
	var from := _glb(path, 8 | 16) # with the bones bound by name, for a skeleton that gets more of them
	var out := {}
	if not from:
		return out
	var here := _read
	_read = others
	for mesh: MeshInstance3D in from.find_children("*", "MeshInstance3D", true, false):
		var read: ImporterMesh = here[mesh.mesh.resource_name]
		mesh.mesh.resource_name = path + mesh.mesh.resource_name # several files use the same names
		_read[mesh.mesh.resource_name] = read
		if "_under_" in mesh.name: # what a person's ordinary clothes hide
			continue
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i)
			var named := material.resource_name if material and material.resource_name else String(mesh.name) + ("_%d" % i if i else "")
			out[named] = {mesh = mesh, surface = i, arrays = mesh.mesh.surface_get_arrays(i)}
	return out


func _index(piece: Dictionary) -> PackedInt32Array:
	return piece.arrays[Mesh.ARRAY_INDEX]


## The triangles that have at least one point that is not hidden.
func _keep(index: PackedInt32Array, hidden: Callable) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(0, index.size(), 3):
		if not (hidden.call(index[i]) and hidden.call(index[i + 1]) and hidden.call(index[i + 2])):
			out.append_array(index.slice(i, i + 3))
	return out


## One mesh of the outfit. `index` leaves out the rest of the piece. Null when nothing is left of it: the engine refuses empty meshes.
func _item(piece: Dictionary, material: Material, seen := 0.0, index := PackedInt32Array(), named := "") -> MeshInstance3D:
	var arrays: Array = piece.arrays.duplicate()
	arrays[Mesh.ARRAY_INDEX] = index if named else _index(piece).duplicate()
	if (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 < REMNANT:
		return null
	var own := material.resource_name # _part names it after the piece, which a shared one is not
	var cloth := material is ShaderMaterial and (material as ShaderMaterial).shader.resource_path.get_file() not in ["skin.gdshader", "skin_shader.gdshader"]
	var made := _part(piece.mesh, piece.surface, arrays, named if named else String(piece.mesh.name) + ("Metal" if piece.surface else ""), material, true, cloth)
	if own:
		material.resource_name = own
	made.set_meta(&"item", true)
	made.visibility_range_end = seen
	made.visibility_range_end_margin = HAIR_FAR_MARGIN if seen else 0.0
	return made


## The person's own skin that a piece leaves in sight: what the ordinary clothes leave, near the wrists
## all there is, and the triangles `back`.
func _skin_left(part: String, whole: Dictionary, cast: Dictionary, hidden: Callable, wrist := Vector3.INF, back := PackedInt32Array()) -> MeshInstance3D:
	var arrays: Array = whole[part].arrays
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# The importer leaves out points that no triangle uses, so the two number them differently.
	var number := {}
	for i in points.size():
		number[[points[i], arrays[Mesh.ARRAY_TEX_UV][i]]] = i
	var index := PackedInt32Array()
	for i in _index(cast[part]):
		index.append(number[[cast[part].arrays[Mesh.ARRAY_VERTEX][i], cast[part].arrays[Mesh.ARRAY_TEX_UV][i]]])
	if wrist != Vector3.INF:
		var have := {}
		for i in range(0, index.size(), 3):
			have[_sorted(index, i)] = true
		var all := _index(whole[part])
		for i in range(0, all.size(), 3):
			var middle := (points[all[i]] + points[all[i + 1]] + points[all[i + 2]]) / 3.0
			if Vector3(absf(middle.x), middle.y, middle.z).distance_to(wrist) < WRIST and not have.has(_sorted(all, i)):
				index.append_array(all.slice(i, i + 3))
	for i in range(0, back.size(), 3): # the importer turns triangles round
		index.append_array([back[i], back[i + 2], back[i + 1]])
	var named := part.to_pascal_case() # as in body.scn
	var own: MeshInstance3D = _body.get_node(named) if _body.has_node(named) else _body.find_child(named + "Under*", false, false)
	_as_cropped(arrays, own)
	return _item(whole[part], own.mesh.surface_get_material(0), 0.0, _keep(index, hidden), named + "Left")


func _sorted(index: PackedInt32Array, at: int) -> PackedInt32Array:
	var three := index.slice(at, at + 3)
	three.sort()
	return three


## bake_person.gd cut the person's skin pictures to what shows, and moved the places on them to match. Moves these the same way,
## one scale and one shift that fit all the points both have
## once: on a seam of the picture one place has two points, and the dressed body may have kept only one of them.
func _as_cropped(arrays: Array, own: MeshInstance3D) -> void:
	var there := {}
	var baked := own.mesh.surface_get_arrays(0)
	for i in (baked[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		there.get_or_add(baked[Mesh.ARRAY_VERTEX][i], []).append(baked[Mesh.ARRAY_TEX_UV][i])
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var copies := {}
	for v in arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		copies[v] = copies.get(v, 0) + 1
	var from := PackedVector2Array()
	var to := PackedVector2Array()
	for i in uvs.size():
		var same: Array = there.get(arrays[Mesh.ARRAY_VERTEX][i], [])
		if same.size() == 1 and copies[arrays[Mesh.ARRAY_VERTEX][i]] == 1:
			from.append(uvs[i])
			to.append(same[0])
	var middle := Vector2.ZERO
	var middle_to := Vector2.ZERO
	for i in from.size():
		middle += from[i] / from.size()
		middle_to += to[i] / from.size()
	var along := 0.0
	var spread := 0.0
	for i in from.size():
		along += (from[i] - middle).dot(to[i] - middle_to)
		spread += (from[i] - middle).length_squared()
	var times := along / spread
	var off := 0.0
	for i in from.size():
		off = maxf(off, (middle_to + (from[i] - middle) * times).distance_to(to[i]))
	print("  %s: skin picture %.4f times, %d points, at most %.5f off" % [own.name, times, from.size(), off])
	assert(off < 0.001) # two points of a 2048 picture
	for i in uvs.size():
		uvs[i] = middle_to + (uvs[i] - middle) * times
	arrays[Mesh.ARRAY_TEX_UV] = uvs


func _own_material(part: String) -> Material:
	return (_body.get_node(part) as MeshInstance3D).mesh.surface_get_material(0)


func _write(named: String, instead_of: Array, parts: Array) -> void:
	var root := Node3D.new()
	root.name = named.to_pascal_case()
	root.set_meta(&"instead_of", PackedStringArray(instead_of))
	for part: Node in parts:
		if part:
			root.add_child(part, true)
			part.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	_save(scene, _out + named + ".scn")
	root.free()


# --- the arms and the waist


## Where the left hand's joint was when the clothes were made.
func _wrist(plan: Dictionary) -> Vector3:
	return SkirtSwing._transform(plan.bind.LeftHand).origin


## How far up the forearm from the wrist each point lies (m); the other arm counts as this one. Far off for what is no arm.
func _up_the_arm(piece: Dictionary, plan: Dictionary) -> PackedFloat64Array:
	var wrist := _wrist(plan)
	var way := (SkirtSwing._transform(plan.bind.LeftLowerArm).origin - wrist).normalized()
	var out := PackedFloat64Array()
	for p in piece.arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		out.append((Vector3(absf(p.x), p.y, p.z) - wrist).dot(way) if absf(p.x) > 0.25 else 9.0)
	return out


## Presses the shirt's sleeves in under gauntlets or vambraces: a thick sleeve comes through them otherwise.
## Only from a little below `from` up the arm, where the shirt is cut off: its own cuff at the wrist stays as it is.
func _press(shirt: Dictionary, glove: Dictionary, plan: Dictionary, from: float) -> void:
	var wrist := _wrist(plan)
	var way := (SkirtSwing._transform(plan.bind.LeftLowerArm).origin - wrist).normalized()
	var front := (Vector3.BACK - way * way.z).normalized()
	var side := way.cross(front)
	var place := func(p: Vector3) -> Vector3: # up the arm, the direction round it, and how far from its middle
		var at := Vector3(absf(p.x), p.y, p.z) - wrist
		var out := Vector2(at.dot(front), at.dot(side))
		return Vector3(at.dot(way), fposmod(out.angle() / TAU, 1.0) * PRESS_WAYS, out.length())
	var room := {} # ring and direction -> how much room there is
	var top := PackedInt32Array()
	top.resize(PRESS_WAYS)
	for p: Vector3 in glove.arrays[Mesh.ARRAY_VERTEX]:
		var at: Vector3 = place.call(p)
		if at.x < 0.0:
			continue
		var cell := Vector2i(int(at.x / PRESS_RING), roundi(at.y) % PRESS_WAYS)
		room[cell] = minf(room.get(cell, INF), at.z)
		top[cell.y] = maxi(top[cell.y], cell.x)
	var limit := func(up: float, w: int) -> float:
		var ring := mini(int(up / PRESS_RING), top[w])
		var least := INF
		for near_ring in range(-2, 2):
			for near_way in range(-1, 2):
				least = minf(least, room.get(Vector2i(ring + near_ring, posmod(w + near_way, PRESS_WAYS)), INF))
		return least - PRESS_CLEAR + maxf(up - top[w] * PRESS_RING, 0.0) * PRESS_EASE
	var points: PackedVector3Array = shirt.arrays[Mesh.ARRAY_VERTEX]
	var moves := PackedVector3Array()
	moves.resize(points.size())
	var most := 0.0
	for i in points.size():
		var at: Vector3 = place.call(points[i])
		if absf(points[i].x) < 0.25 or at.x < from - 0.02:
			continue
		var w := int(at.y) % PRESS_WAYS
		var over: float = at.z - lerpf(limit.call(at.x, w), limit.call(at.x, (w + 1) % PRESS_WAYS), fmod(at.y, 1.0))
		if over <= 0.0:
			continue
		var out := Vector3(absf(points[i].x), points[i].y, points[i].z) - wrist
		out = (out - way * at.x).normalized() * -over
		moves[i] = Vector3(out.x * signf(points[i].x), out.y, out.z)
		most = maxf(most, over)
	print("  the shirt is pressed in under them by up to %.1f mm" % (most * 1000.0))
	# The correction shapes are whole copies of the points, and have to go along.
	var read: ImporterMesh = _read[shirt.mesh.mesh.resource_name]
	var shapes: Array[Array] = []
	var made := ImporterMesh.new()
	made.set_blend_shape_mode(read.get_blend_shape_mode())
	for s in read.get_blend_shape_count():
		made.add_blend_shape(read.get_blend_shape_name(s))
		shapes.append(_shifted(read.get_surface_blend_shape_arrays(shirt.surface, s), moves))
	assert(shirt.surface == 0)
	shirt.arrays = _shifted(shirt.arrays, moves)
	made.add_surface(Mesh.PRIMITIVE_TRIANGLES, shirt.arrays, shapes, {}, null, "", shirt.mesh.mesh.surface_get_format(0) & CUSTOMS)
	_read[shirt.mesh.mesh.resource_name] = made


func _shifted(arrays: Array, moves: PackedVector3Array) -> Array:
	var out := arrays.duplicate()
	var points: PackedVector3Array = out[Mesh.ARRAY_VERTEX]
	for i in points.size():
		points[i] += moves[i]
	out[Mesh.ARRAY_VERTEX] = points
	return out


func _span(all: PackedFloat64Array) -> Vector2:
	var sorted := all.duplicate()
	sorted.sort()
	return Vector2(sorted[0], sorted[-1])


## The belt pushed out until it lies over the loose shirt, all round and with its buckle.
func _widen(coat: Dictionary, shirt: Dictionary) -> void:
	var belt: PackedVector3Array = coat.belt_slim.arrays[Mesh.ARRAY_VERTEX]
	var box := AABB(belt[0], Vector3.ZERO)
	for p in belt:
		box = box.expand(p)
	var middle := box.get_center()
	var cloth := _farthest(shirt.arrays[Mesh.ARRAY_VERTEX], middle, box.position.y - 0.01, box.end.y + 0.01, 1.0)
	var inside := _farthest(belt, middle, box.position.y, box.end.y, -1.0)
	var push := PackedFloat64Array()
	for w in BELT_WAYS:
		var most := 0.0
		for near in range(-1, 2): # leather does not follow every fold
			var k := posmod(w + near, BELT_WAYS)
			most = maxf(most, cloth[k] + BELT_CLEAR - inside[k])
		push.append(most)
	for pass_ in 2:
		var was := push.duplicate()
		for w in BELT_WAYS:
			push[w] = maxf(was[w], (was[w - 1] + was[(w + 1) % BELT_WAYS]) / 2.0)
	print("  belt pushed out over the shirt by %.1f to %.1f mm" % [_span(push).x * 1000.0, _span(push).y * 1000.0])
	for piece: Dictionary in [coat.belt_slim, coat.buckle]:
		var points: PackedVector3Array = piece.arrays[Mesh.ARRAY_VERTEX]
		for i in points.size():
			var out := points[i] - middle
			var w := fposmod(atan2(out.x, out.z) / TAU, 1.0) * BELT_WAYS
			out.y = 0.0
			points[i] += out.normalized() * lerpf(push[int(w) % BELT_WAYS], push[(int(w) + 1) % BELT_WAYS], fmod(w, 1.0))
		piece.arrays[Mesh.ARRAY_VERTEX] = points


## How far from the middle a ring of points is, in every direction: the farthest, or with `sign` -1 the nearest.
func _farthest(points: PackedVector3Array, middle: Vector3, low: float, high: float, sign_: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(BELT_WAYS)
	out.fill(-INF)
	for p in points:
		if p.y < low or p.y > high or absf(p.x) > 0.25:
			continue
		var at := p - middle
		var w := roundi(fposmod(atan2(at.x, at.z) / TAU, 1.0) * BELT_WAYS) % BELT_WAYS
		out[w] = maxf(out[w], Vector2(at.x, at.z).length() * sign_)
	for w in BELT_WAYS:
		assert(out[w] > -INF)
		out[w] *= sign_
	return out


# --- the skirt


func _skirt(plan: Dictionary) -> Node:
	var made := SkirtSwing.new()
	made.name = "SkirtSwing"
	made.plan = plan
	return made


## The plan for thicker trousers than the wool ones it was made for: every ball of the legs grows by as much as these stand
## out farther than those, in each of its sixteen directions.
func _thicker(plan: Dictionary, thin: Dictionary, thick: Dictionary) -> Dictionary:
	var out := plan.duplicate(true)
	var most := 0.0
	for leg: String in plan.legs:
		var balls: Array = plan.legs[leg].map(SkirtSwing._v)
		var along: Vector3 = (balls[-1] - balls[0]).normalized()
		for b in balls.size():
			var inner := _radii(thin.arrays[Mesh.ARRAY_VERTEX], balls[b], along)
			var outer := _radii(thick.arrays[Mesh.ARRAY_VERTEX], balls[b], along)
			for w in 16:
				var more := maxf(outer[w] - inner[w], 0.0)
				most = maxf(most, more)
				out.round[leg][b][w] += more
	print("  the ordinary trousers are up to %.1f mm thicker" % (most * 1000.0))
	return out


func _radii(points: PackedVector3Array, ball: Vector3, along: Vector3) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(16)
	for p in points:
		if p.x * ball.x < 0.0 or absf((p - ball).dot(along)) > 0.015:
			continue
		for w in 16:
			out[w] = maxf(out[w], (p - ball).dot(Vector3(sin(w * PI / 8.0), 0.0, cos(w * PI / 8.0))))
	return out


# --- materials, one file each for everyone


func _kept(named: String, make: Callable) -> Material:
	if not _made.has(named):
		var m: Material = make.call()
		m.resource_name = named
		_made[named] = _save(m, _shared + named + ".res")
	return _made[named]


func _sheet(path: String, colour: bool, most := 8192) -> Texture2D:
	var whose := path.trim_prefix(CLOTHES).get_base_dir().get_base_dir().get_file()
	return _picture(ProjectSettings.globalize_path(path), _shared, colour, Rect2i(), false, whose, most)


func _dark() -> Texture2D:
	var image := Image.create(4, 4, false, Image.FORMAT_RGB8)
	return ImageTexture.create_from_image(image)


func _quilt(named: String, sheet: String, weave: String, side: float, tile: float) -> Material:
	return _kept(named, func() -> Material:
		var m := _material(TOOLS + "gambeson.gdshader", QUILT)
		m.set_shader_parameter("colour", _sheet(SHEETS + sheet + "colour.png", true))
		m.set_shader_parameter("folds", _sheet(SHEETS + sheet + "normal.png", false))
		m.set_shader_parameter("leather", _dark() if sheet else _sheet(SHEETS + "leather.png", false))
		m.set_shader_parameter("weave", _sheet(SHEETS + weave + ".png", false))
		m.set_shader_parameter("grain", _sheet(SHEETS + "hide_grain.png", false))
		m.set_shader_parameter("weave_repeats", roundf(side / tile))
		m.set_shader_parameter("grain_repeats", roundf(side / 0.0512))
		m.set_shader_parameter("hide_tint", Vector3(0.60, 0.485, 0.43))
		return m)


func _sleeve() -> Material:
	return _kept("sleeve", func() -> Material:
		var m := _material(TOOLS + "gambeson.gdshader", QUILT)
		m.set_shader_parameter("colour", _sheet(SLEEVES + "mould/sleeve_full_colour.png", true))
		m.set_shader_parameter("folds", _sheet(SLEEVES + "mould/sleeve_full_normal.png", false))
		m.set_shader_parameter("leather", _dark())
		m.set_shader_parameter("weave", _sheet(SHEETS + "linen.png", false))
		m.set_shader_parameter("grain", _sheet(SHEETS + "hide_grain.png", false))
		m.set_shader_parameter("weave_repeats", roundf(0.584 / 0.024))
		m.set_shader_parameter("grain_repeats", roundf(0.584 / 0.0512))
		return m)


func _leather(named: String, sheet: String, grain: float, look: Dictionary) -> Material:
	return _hide(named, sheet + "colour.png", sheet + "normal.png", grain, look)


func _hide(named: String, colour: String, folds: String, grain: float, look: Dictionary, fold_depth := 0.0) -> Material:
	return _kept(named, func() -> Material:
		var m := _material(TOOLS + "leather.gdshader", look)
		m.set_shader_parameter("colour", _sheet(colour, true))
		m.set_shader_parameter("folds", _sheet(folds, false))
		m.set_shader_parameter("weave", _sheet(SHEETS + "hide_grain.png", false))
		m.set_shader_parameter("weave_repeats", grain)
		m.set_shader_parameter("fold_depth", fold_depth)
		return m)


func _iron(sheet: String) -> Material:
	return _kept(sheet, func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_texture = _sheet(SHEETS + sheet + "_colour.png", true)
		m.albedo_color = Color(1.5, 1.5, 1.5)
		m.normal_enabled = true
		m.normal_texture = _sheet(SHEETS + sheet + "_normal.png", false)
		m.metallic = 0.75
		m.roughness_texture = _sheet(SHEETS + sheet + "_rough.png", false)
		m.roughness = 0.9
		return m)


# --- lists the lab wrote


## For the points of a file's part that some triangle uses, in order: the number the importer gives each. It leaves out the rest.
func _numbers(path: String, part: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	file.seek(12)
	var length := file.get_32()
	file.seek(20)
	var glb: Dictionary = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	var out := {}
	for primitive: Dictionary in glb.meshes[0].primitives:
		if glb.materials[primitive.material].name != part:
			continue
		var accessor: Dictionary = glb.accessors[primitive.indices]
		assert(accessor.componentType == 5125) # 32 bits each
		file.seek(28 + length + int(glb.bufferViews[accessor.bufferView].get("byteOffset", 0)) + int(accessor.get("byteOffset", 0)))
		var used := {}
		for i in file.get_buffer(int(accessor.count) * 4).to_int32_array():
			used[i] = true
		var sorted := used.keys()
		sorted.sort()
		for i: int in sorted:
			out[i] = out.size()
	return out


## The whole-number lists of a numpy .npz: a zip of .npy, each a short text header and the bare numbers.
func _npz(path: String) -> Dictionary:
	var zip := ZIPReader.new()
	zip.open(ProjectSettings.globalize_path(path))
	var out := {}
	for file in zip.get_files():
		var bytes := zip.read_file(file)
		var starts := 10 + bytes.decode_u16(8)
		var says := bytes.slice(10, starts).get_string_from_ascii()
		assert("'<i8'" in says or "'<i4'" in says, "%s in %s holds no whole numbers" % [file, path])
		out[file.get_basename()] = bytes.slice(starts).to_int64_array() if "'<i8'" in says else PackedInt64Array(Array(bytes.slice(starts).to_int32_array()))
	return out
