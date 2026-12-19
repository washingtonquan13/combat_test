extends Node
## LAB ONLY: the Water Blade's held model (scenes/vfx/water_blade/) in the
## placeholder body's main hand, driven straight without a Unit: summon,
## idle in the sword stance, a swing, then dismiss (leave_behind, as
## EndConjuredWeaponBehavior does). Stills from the game camera
## (<ms>_game.png) and a close camera (<ms>_close.png), phases.tsv for
## make_sheet.py. Use render.sh.

const Lab := preload("res://tools/water_lab/hydrosphere/construct/hydrosphere_lab.gd")
const BODY := preload("res://scenes/character_models/placeholder_model.tscn")
const BLADE := preload("res://scenes/vfx/water_blade/water_blade.tscn")
const FPS := 30
const G := Lab.G
const STANCE := &"Weapon/Stance_Sword"
const SWING := &"Weapon/Swing"
const PHASES := [
	["summon", [0.3, 0.4, 0.5, 0.6, 0.75, 0.95]],
	["idle", [1.5, 2.1, 2.7]],
	["swing", [3.1, 3.3, 3.45, 3.6, 3.8, 4.1]],
	["dismiss", [5.05, 5.15, 5.3, 5.45, 5.7, 6.1]],
]

var _stage: Node3D
var _body: Node3D
var _player: AnimationPlayer
var _held: Node3D
var _close: Camera3D


func _ready() -> void:
	var out := _out_dir()
	var views := await _setup()
	var vp: SubViewport = views[0]
	var vp2: SubViewport = views[1]
	var times: Array[float] = []
	var lines := PackedStringArray()
	for ph: Array in PHASES:
		for s: float in ph[1]:
			times.append(s)
			lines.append("%04d\t%s" % [int(round(s * 1000)), ph[0]])
	var f := FileAccess.open("%s/phases.tsv" % out, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	var events := [[0.25, _summon], [3.0, _swing], [4.5, _stance], [5.0, _dismiss]]
	var last: float = times.max()
	var n := int(ceil(last * FPS)) + 1
	for fr in n:
		var t := float(fr) / FPS
		while not events.is_empty() and t >= events[0][0] - 0.001:
			(events.pop_front()[1] as Callable).call()
		await RenderingServer.frame_post_draw
		for s: float in times:
			if int(round(s * FPS)) == fr:
				var tag := "%04d" % int(round(s * 1000))
				vp.get_texture().get_image().save_png("%s/%s_game.png" % [out, tag])
				vp2.get_texture().get_image().save_png("%s/%s_close.png" % [out, tag])
	print("BLADE STILLS: done")
	get_tree().quit()


func _out_dir() -> String:
	var args := Array(OS.get_cmdline_user_args()).filter(func(x: String) -> bool: return not x.begins_with("--"))
	var out: String = args[0] if args.size() > 0 else "user://blade_stills"
	DirAccess.make_dir_recursive_absolute(out)
	return out


func _setup() -> Array:
	seed(7)
	var vp := _viewport()
	vp.own_world_3d = true
	add_child(vp)
	preload("res://tools/render_preview.gd").attach(vp)
	_stage = Node3D.new()
	vp.add_child(_stage)
	Lab.build_world(_stage)
	_body = BODY.instantiate()
	_stage.add_child(_body)
	_body.position = G
	_body.rotation.y = deg_to_rad(-30.0)
	_player = _body.animation_player
	print("BLADE: stance %s, swing %s" % [_player.has_animation(STANCE), _player.has_animation(SWING)])
	_stance()
	var game := Lab.make_game_camera(_stage)
	game.current = true
	var vp2 := _viewport()
	add_child(vp2)
	vp2.world_3d = vp.find_world_3d()
	var close := Camera3D.new()
	close.fov = 50.0
	vp2.add_child(close)
	close.look_at_from_position(G + Vector3(-1.2, 1.7, 2.6), G + Vector3(0.15, 1.15, 0.0))
	close.current = true
	_close = close
	for i in 6:
		await get_tree().process_frame
	return [vp, vp2]


func _stance() -> void:
	if _player.has_animation(STANCE):
		_player.play(STANCE, 0.2)


func _summon() -> void:
	_held = BLADE.instantiate()
	(_body.main_hand_grip as Node3D).add_child(_held)


func _swing() -> void:
	if _player.has_animation(SWING):
		_player.play(SWING, 0.15)


func _dismiss() -> void:
	_held.leave_behind()
	_held.queue_free()


func _viewport() -> SubViewport:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_2X
	return vp
