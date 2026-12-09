extends "res://tools/quarry/grass_bench.gd"
## The quarry's blade grass, measured on its own field.
##
## Takes the grass bench's scene (terrain, environment, sun, stations). At
## each station it times the frame with the blades (the bake's Blades_*
## cells) and without them in alternating blocks, counts triangles, and saves
## a still. Close stations are stills only; the last shows trampling, with
## bodies given to the shader by hand. Run windowed on the Forward+ build:
##   godot --path <project> res://tools/quarry/blade_bench.tscn -- <out_dir>

## Stills only: distance, pitch, and a name.
const CLOSE := [["D", 3.0, 14.0], ["E", 1.6, 6.0], ["T", 4.0, 40.0]]

var blades: Array[Node3D] = []
var material: ShaderMaterial


func _find_blades() -> void:
	# The trample script would overwrite what the T still sets.
	grass.set_process(false)
	for c in grass.get_children():
		if String(c.name).begins_with("Blades_"):
			blades.append(c)
			if material == null and String(c.name).begins_with("Blades_L0_"):
				material = (c as MultiMeshInstance3D).multimesh.mesh.surface_get_material(0)


func _state(s: String) -> void:
	# "blades" or "none". The meadow plants show either way.
	for c in blades:
		c.visible = s == "blades"


func _trample(ground: float) -> void:
	# A body at the anchor and the trail of one that walked off to the side.
	var pts: Array[Vector4] = [Vector4(ANCHOR.x, ground, ANCHOR.y, 1.0)]
	for i in 9:
		pts.append(Vector4(ANCHOR.x + 0.9 + i * 0.3, ground, ANCHOR.y + 0.6, 1.0 - i / 9.0))
	var n := pts.size()
	pts.resize(16)
	material.set_shader_parameter("trample", pts)
	material.set_shader_parameter("trample_count", n)


func _still(name: String) -> void:
	_state("blades")
	await _frames(40)
	sv.get_texture().get_image().save_png(out_dir.path_join("%s_blades.png" % name))


func _run() -> void:
	_build()
	var ground := _ground_y(ANCHOR)
	_find_blades()
	print("blade bench: %d blade cells" % blades.size())
	_place(25.0, 65.0, ground)
	await _frames(300)
	var rows := []
	for st in (STATIONS if not OS.get_cmdline_user_args().has("stills") else []):
		_place(st[1], st[2], ground)
		var gpu := {"blades": PackedFloat32Array(), "none": PackedFloat32Array()}
		var prims := {}
		for b in BLOCKS:
			for s: String in gpu:
				_state(s)
				await _frames(WARMUP)
				var r: Array = await _sample(FRAMES)
				gpu[s].append_array(r[0])
				prims[s] = _render_info().prims
		await _still(st[0])
		rows.append([st, gpu, prims])
		print("blade bench: station %s done" % st[0])
	for st in CLOSE:
		_place(st[1], st[2], ground)
		if st[0] == "T":
			_trample(ground)
		await _still(st[0])

	print("")
	print("BLADE BENCH  %dx%d  TAA %s  %s" % [SIZE.x, SIZE.y, sv.use_taa, RenderingServer.get_video_adapter_name()])
	print("st | dist pitch | GPU ms: none  blades (+) | blade tris")
	for r in rows:
		var st: Array = r[0]
		var g: Dictionary = r[1]
		var p: Dictionary = r[2]
		var none := _mean(g.none)
		print("== %s | %.0f m %.1f | %.2f  %.2f (+%.2f) | %d" % [
			st[0], st[1], st[2], none, _mean(g.blades), _mean(g.blades) - none, p.blades - p.none])
	get_tree().quit()
