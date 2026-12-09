extends Node
## Standalone probe — NOT a test, NOT part of tests/run.sh.
## Boots the real game into the quarry and times frames for a few seconds
## per phase, switching suspects off one at a time so one run says which
## owns the cost:
##   baseline, foot locks off, movable props out, detection off, cones off,
##   everything off.
##
##   Godot --resolution 1600x900 res://tools/quarry_perf_probe.tscn

const MainRootScene: PackedScene = preload("res://MainRoot.tscn")
const PHASE_SECONDS := 5.0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	add_child(MainRootScene.instantiate())
	_run.call_deferred()


func _run() -> void:
	await _wait(1.0)
	get_tree().get_first_node_in_group("main_menu")._on_start_pressed()
	await _wait(1.0)
	var creation: Node = get_tree().get_first_node_in_group("character_creation")
	creation._on_auto_fill_pressed()
	await _wait(0.5)
	creation.start_area = &"goblin_quarry"
	creation._on_confirm_pressed()
	await WorldManager.world_focused
	await _wait(4.0)

	var area: Node = WorldManager.spawn_parent()
	var units: Array = UnitQuery.living_units(get_tree())
	var locks: Array[Node] = get_tree().root.find_children("*", "BodyFootLock", true, false)
	var props: Array[Node] = []
	for node in get_tree().root.find_children("*", "StaticBody3D", true, false):
		if node is MovableProp:
			props.append(node)
	var modifiers: int = get_tree().root.find_children("*", "SkeletonModifier3D", true, false).size()
	if "--play" in OS.get_cmdline_user_args():
		await _play(locks, props)
		return
	print("PROBE area %s, units %d, foot locks %d, movable props %d, skeleton modifiers %d" % [
		area.name if area else "?", units.size(), locks.size(), props.size(), modifiers])

	if "--quads" in OS.get_cmdline_user_args():
		var quads: Array = []
		for c in get_tree().root.find_children("*", "", true, false):
			if c is VisionCones:
				for eye in c._eyes:
					quads.append(eye.quad)
		print("PROBE eye quads %d" % quads.size())
		await _wait(3.0)
		for round in 4:
			for hidden in [false, true]:
				for q in quads:
					q.visible = not hidden
				await _measure("eye quads %s" % ("hidden" if hidden else "shown"))
		get_tree().quit()
		return
	await _measure("baseline")

	_set_locks(locks, false)
	await _measure("foot locks off")
	_set_locks(locks, true)

	var parents: Array = []
	for p in props:
		parents.append(p.get_parent())
		p.get_parent().remove_child(p)
	await _measure("movable props out")
	for i in props.size():
		parents[i].add_child(props[i])

	DetectionManager.process_mode = Node.PROCESS_MODE_DISABLED
	await _measure("detection off")
	DetectionManager.process_mode = Node.PROCESS_MODE_INHERIT

	var cones: Array[Node] = get_tree().root.find_children("*", "", true, false).filter(
			func(n: Node) -> bool: return n is VisionCones)
	for c in cones:
		c.process_mode = Node.PROCESS_MODE_DISABLED
	await _measure("cones off (%d)" % cones.size())

	_set_locks(locks, false)
	DetectionManager.process_mode = Node.PROCESS_MODE_DISABLED
	for p in props:
		p.get_parent().remove_child(p)
	await _measure("locks + props + detection + cones off")

	print("PROBE done")
	get_tree().quit()


## You play; one line a second. F5 foot locks, F6 movable props,
## F7 detection, F8 vision cones (each toggles).
var _keys := {}

func _play(locks: Array[Node], props: Array[Node]) -> void:
	var vps: Array[Node] = get_tree().root.find_children("*", "SubViewport", true, false)
	for v in vps:
		RenderingServer.viewport_set_measure_render_time((v as SubViewport).get_viewport_rid(), true)
	var parents: Array = props.map(func(p: Node) -> Node: return p.get_parent())
	var state := {"locks": true, "props": true, "detection": true, "cones": true}
	print("PROBE play: F5 locks, F6 props, F7 detection, F8 cones; --cycle switches by itself")
	var cycle := "--cycle" in OS.get_cmdline_user_args()
	var steps := ["all on", "locks off", "props off", "detection off", "cones off", "all off"]
	var tick := 0
	while true:
		if cycle and tick % 5 == 0:
			var step: String = steps[(tick / 5) % steps.size()]
			var want := {"locks": step != "locks off" and step != "all off",
					"props": step != "props off" and step != "all off",
					"detection": step != "detection off" and step != "all off",
					"cones": step != "cones off" and step != "all off"}
			if want.locks != state.locks:
				_set_locks(locks, want.locks)
			if want.props != state.props:
				for i in props.size():
					if want.props: parents[i].add_child(props[i])
					else: parents[i].remove_child(props[i])
			DetectionManager.process_mode = Node.PROCESS_MODE_INHERIT if want.detection else Node.PROCESS_MODE_DISABLED
			for c in get_tree().root.find_children("*", "", true, false):
				if c is VisionCones:
					c.process_mode = Node.PROCESS_MODE_INHERIT if want.cones else Node.PROCESS_MODE_DISABLED
			state = want
			print("PROBE step -> %s" % step)
		tick += 1
		var frames := 0
		var process_sum := 0.0
		var gpu := 0.0
		var start := Time.get_ticks_usec()
		while Time.get_ticks_usec() - start < 1e6:
			await get_tree().process_frame
			frames += 1
			process_sum += Performance.get_monitor(Performance.TIME_PROCESS)
			for v in vps:
				if is_instance_valid(v):
					gpu += RenderingServer.viewport_get_measured_render_time_gpu((v as SubViewport).get_viewport_rid())
			for k in [KEY_F5, KEY_F6, KEY_F7, KEY_F8]:
				var down := Input.is_physical_key_pressed(k)
				if down and not _keys.get(k, false):
					match k:
						KEY_F5:
							state.locks = not state.locks
							_set_locks(locks, state.locks)
						KEY_F6:
							state.props = not state.props
							for i in props.size():
								if state.props: parents[i].add_child(props[i])
								else: parents[i].remove_child(props[i])
						KEY_F7:
							state.detection = not state.detection
							DetectionManager.process_mode = Node.PROCESS_MODE_INHERIT if state.detection else Node.PROCESS_MODE_DISABLED
						KEY_F8:
							state.cones = not state.cones
							for c in get_tree().root.find_children("*", "", true, false):
								if c is VisionCones:
									c.process_mode = Node.PROCESS_MODE_INHERIT if state.cones else Node.PROCESS_MODE_DISABLED
					print("PROBE toggled -> %s" % state)
				_keys[k] = down
		var sec := (Time.get_ticks_usec() - start) / 1e6
		print("PROBE fps %5.1f  process %6.2f ms  gpu %6.2f ms  draws %5d  objects %5d  %s" % [
			frames / sec, process_sum * 1000.0 / frames, gpu / frames,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), state])


func _set_locks(locks: Array[Node], on: bool) -> void:
	for node in locks:
		if is_instance_valid(node):
			(node as SkeletonModifier3D).active = on
			node.set_process(on)
			node.set_physics_process(on)


func _measure(label: String) -> void:
	await _wait(1.0)  # settle
	var frames := 0
	var process_sum := 0.0
	var physics_sum := 0.0
	var gpu_sum := 0.0
	var cpu_render_sum := 0.0
	var vp: RID = get_viewport().get_viewport_rid()
	var worst := 0.0
	var start := Time.get_ticks_usec()
	var last := start
	while (Time.get_ticks_usec() - start) < PHASE_SECONDS * 1e6:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		worst = maxf(worst, (now - last) / 1000.0)
		last = now
		frames += 1
		process_sum += Performance.get_monitor(Performance.TIME_PROCESS)
		physics_sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu_render_sum += RenderingServer.viewport_get_measured_render_time_cpu(vp)
	var seconds := (Time.get_ticks_usec() - start) / 1e6
	print("PROBE %-40s fps %6.1f  frame %6.2f ms  process %6.2f ms  physics %6.2f ms  gpu %6.2f ms  render cpu %6.2f ms  worst %6.1f ms" % [
		label, frames / seconds, seconds * 1000.0 / frames,
		process_sum * 1000.0 / frames, physics_sum * 1000.0 / frames,
		gpu_sum / frames, cpu_render_sum / frames, worst])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
