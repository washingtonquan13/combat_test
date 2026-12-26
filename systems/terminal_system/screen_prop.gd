class_name ScreenProp
extends InteractableProp
## A prop with a live screen the player sits down at: a 2D page drawn into
## the ScreenViewport and put on the glass through crt_screen.gdshader.
## "Use" (UseTerminalInteraction) cuts the view to the glass; Escape, or a
## fight starting in this world, cuts back. What the page is and how it
## takes input belongs to the kind of screen: Terminal (the shelter's green
## text menus) and PersonalComputer (a colour desktop) extend this.
##
## While the player is at one, GameMode reports TERMINAL (it reads
## ScreenProp.active), which takes the tactical camera and world clicks away
## the same way a stash or a conversation does, and keeps other modal
## screens from opening (GameMode.input_is_taken).
##
## Scene setup (terminal.tscn, personal_computer.tscn): the ViewPoint marker
## is where the view ends up, looking down its -Z at the glass. Screen is a
## QuadMesh with the crt_screen material; Screen/ScreenLight is the spill
## the tube throws on the desk, the hero and the walls: a spot sat just
## behind the glass and facing out, so it lights the room in front but not
## the glass itself or the case around it. Shadows are off; the target PC
## is low-mid end. It rides on Screen, so moving Screen onto another monitor
## model takes the light along. The page is the ScreenViewport's child.
##
## A subclass fills in:
##   _setup_page()      once, in _ready, before the idle page is shown;
##   _show_idle()       the page with nobody at it (drawn once);
##   _show_content()    the page once the player has sat down;
##   _screen_input(e)   input while seated; true if it used the event;
##   _on_release()      forget the sitting;
##   _scroll_velocity() and _scroll_rect() for the glass's afterglow.

## The screen the player is at, or null. Static so GameMode can ask
## without an autoload; there is only ever one player at one screen.
static var active: ScreenProp = null

@export var view_fov: float = 40.0
## The ScreenLight's energy with the idle page up and with a page up.
@export var light_idle: float = 0.3
@export var light_in_use: float = 1.0
## The tube's look (null: the shader's own, the green text terminal).
@export var style: ScreenStyle = null

## How deep the tube's flicker dips (a fraction of full brightness).
const FLICKER := 0.03
## Flicker rate, in radians per second (about 7.5 Hz).
const FLICKER_RATE := 47.0
## The tube's disturbances. Timings and strengths follow Fallout 4's
## [Pipboy] INI defaults (flicker every 15-25 s for 0.1-0.6 s, burst 1.0 /
## 0.25, shudder 0.2, vertical hold 3 rolls at rate 8, a scan line every
## 3-10 s at half a screen a second); how each number maps onto this tube
## is a reading of their names, not a copy of the game's code.
## A flicker dip: how often, how long, how deep, and how fast it stutters.
const DIP_EVERY := Vector2(15.0, 25.0)
const DIP_LENGTH := Vector2(0.1, 0.6)
const DIP_DEPTH := 0.1
const DIP_RATE := 22.0 * TAU
## A burst flashes the picture when it changes: held a moment, then
## fading by this factor per second.
const BURST_LARGE := 1.0
const BURST_SMALL := 0.25
const BURST_HOLD := 0.06
const BURST_FADE := 6.0
const SHUDDER := 0.2
const SHUDDER_TIME := 0.25
## Vertical hold: the picture slips on log-in and slows into lock. Kept to
## one roll at a few a second: the game's 3 at rate 8 sweeps the blanking
## bar over the whole view about 8 times a second, a strobe.
const VHOLD_ROLLS := 1.0
const VHOLD_RATE := 2.5
const SCAN_EVERY := Vector2(3.0, 10.0)
const SCAN_SPEED := 0.5
## A slow breathing of the whole tube.
const PULSE := 0.04
const PULSE_RATE := 0.5 * TAU
## How fast the light ramps (linearly) between idle and in use (1/s).
const LIGHT_EASE := 4.0
const GLOW_SHADER := preload("res://systems/terminal_system/terminal_glow.gdshader")
## How near (m, across the floor) to the view's path a unit must stand to
## be hidden: the hero walks up to the screen and would fill the shot.
const HIDE_RADIUS := 0.9
## Rows of the page's design grid (its pixels down): the glass sets its
## scanlines from it. Both pages are 640 x 480 designs.
const DESIGN_HEIGHT := 480

@onready var _viewport: SubViewport = $ScreenViewport
@onready var _view_point: Marker3D = $ViewPoint
@onready var _glass: MeshInstance3D = $Screen
@onready var _light: Light3D = $Screen/ScreenLight

var _glass_material: ShaderMaterial = null
## The page blurred at a quarter of its resolution: the glass's glow.
var _glow_viewport: SubViewport = null
var _light_level := 0.0
var _flicker_time := 0.0
var _pulse_time := 0.0
var _dip_in := 0.0
## The dip's own stutter phase, apart from the flicker's: their rates
## aren't whole multiples, so one phase can't drive both.
var _dip_time := 0.0
var _dip_left := 0.0
var _burst := 0.0
var _burst_hold := 0.0
var _shudder_left := 0.0
## Rolls of the vertical hold still to go (counts down to 0).
var _vhold_left := 0.0
var _scan_in := 0.0
var _scan_at := -1.0
var _camera: Camera3D = null
var _came_from: Camera3D = null
var _overlay: UIScreen = null
var _leaving := false
## Who sat down. The party leader when use() is given nobody.
var _user: Unit = null
var _on_combat := _on_combat_started
## Units hidden because they stand where the view comes in; shown again on
## release.
var _hidden: Array[Node3D] = []


func _ready() -> void:
	# Each screen draws its own page: the scene's material is shared by
	# every instance, so the glass gets a copy of it.
	_glass_material = (_glass.get_active_material(0) as ShaderMaterial).duplicate() as ShaderMaterial
	_glass_material.set_shader_parameter("screen_tex", _viewport.get_texture())
	_glass_material.set_shader_parameter("glow_tex", _make_glow())
	_glass_material.set_shader_parameter("design_lines", DESIGN_HEIGHT)
	if style:
		style.apply(_glass_material)
		_light.light_color = style.light_color
	_glass.material_override = _glass_material
	_setup_page()
	_light_level = light_idle
	# Instances start out of step, so a room of screens doesn't pulse as one.
	_flicker_time = randf() * TAU
	_pulse_time = randf() * TAU
	_dip_in = randf_range(DIP_EVERY.x, DIP_EVERY.y)
	_scan_in = randf_range(SCAN_EVERY.x, SCAN_EVERY.y)
	_go_idle()


## Builds the GlowViewport after ScreenViewport, so it blurs this frame's
## page rather than last frame's.
func _make_glow() -> Texture2D:
	_glow_viewport = SubViewport.new()
	_glow_viewport.name = "GlowViewport"
	_glow_viewport.disable_3d = true
	_glow_viewport.size = _viewport.size / 4
	var blur := ColorRect.new()
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = GLOW_SHADER
	material.set_shader_parameter("page_tex", _viewport.get_texture())
	blur.material = material
	_glow_viewport.add_child(blur)
	_viewport.add_sibling(_glow_viewport)
	return _glow_viewport.get_texture()


func _set_redraw(mode: SubViewport.UpdateMode) -> void:
	_viewport.render_target_update_mode = mode
	_glow_viewport.render_target_update_mode = mode


## The flicker is worked out here rather than in the shader so the same
## number dims the glass and the ScreenLight: the room's spill flickers
## exactly with the tube.
func _process(delta: float) -> void:
	_flicker_time = fmod(_flicker_time + delta * FLICKER_RATE, TAU)
	_pulse_time = fmod(_pulse_time + delta * PULSE_RATE, TAU)
	var gain := 1.0 - FLICKER * (0.5 + 0.5 * sin(_flicker_time)) \
			- PULSE * (0.5 + 0.5 * sin(_pulse_time))
	gain *= _dip(delta)
	if _burst_hold > 0.0:
		_burst_hold -= delta
	else:
		_burst *= exp(-BURST_FADE * delta)
		if _burst < 0.01:
			_burst = 0.0
	_shudder_left = maxf(_shudder_left - delta, 0.0)
	# Slows as it nears lock, so the picture settles rather than stops dead.
	_vhold_left = maxf(_vhold_left - VHOLD_RATE * delta * clampf(_vhold_left * 1.5, 0.15, 1.0), 0.0)
	_advance_scan(delta)
	# The burst is drawn by the shader (only there, so the glass isn't
	# flashed twice); the light gets its share of the flash here.
	_glass_material.set_shader_parameter("burst", _burst)
	_glass_material.set_shader_parameter("shudder", SHUDDER * minf(_shudder_left / SHUDDER_TIME, 1.0))
	_glass_material.set_shader_parameter("vhold", fposmod(_vhold_left, 1.0))
	_glass_material.set_shader_parameter("scan_at", _scan_at)
	# Noise in the shader is seeded from this, not TIME: TIME grows past
	# what its hash can resolve after a few minutes and the noise freezes.
	_glass_material.set_shader_parameter("noise_seed", fmod(Engine.get_process_frames() * 0.618034, 1.0))
	var target := light_in_use if active == self else light_idle
	_light_level = move_toward(_light_level, target, absf(light_in_use - light_idle) * LIGHT_EASE * delta)
	_light.light_energy = _light_level * gain * (1.0 + _burst * 0.6)
	_glass_material.set_shader_parameter("glow_gain", gain)
	_glass_material.set_shader_parameter("scroll_velocity", _scroll_velocity())
	_glass_material.set_shader_parameter("scroll_rect", _scroll_rect())


## The brightness factor of a flicker dip: 1 between dips; during one, a
## fast stutter down to 1 - DIP_DEPTH.
func _dip(delta: float) -> float:
	if _dip_left > 0.0:
		_dip_left -= delta
		if _dip_left <= 0.0:
			_dip_in = randf_range(DIP_EVERY.x, DIP_EVERY.y)
		_dip_time = fmod(_dip_time + DIP_RATE * delta, TAU)
		return 1.0 - DIP_DEPTH * (0.5 + 0.5 * sin(_dip_time))
	_dip_in -= delta
	if _dip_in <= 0.0:
		_dip_left = randf_range(DIP_LENGTH.x, DIP_LENGTH.y)
	return 1.0


func _advance_scan(delta: float) -> void:
	if _scan_at >= 0.0:
		_scan_at += SCAN_SPEED * delta
		if _scan_at > 1.05:
			_scan_at = -1.0
			_scan_in = randf_range(SCAN_EVERY.x, SCAN_EVERY.y)
		return
	_scan_in -= delta
	if _scan_in <= 0.0:
		_scan_at = 0.0


## Kicks the tube: a flash and a shake as the picture changes. rolls > 0
## also slips the vertical hold that many frames.
func disturb(strength: float, rolls: float = 0.0) -> void:
	if strength >= _burst:
		_burst = strength
		_burst_hold = BURST_HOLD
	_shudder_left = SHUDDER_TIME
	_vhold_left = maxf(_vhold_left, rolls)


## Whether the player can sit down at this screen right now. UIStack is
## asked too: a menu opened while the hero was still walking up wins.
func can_use() -> bool:
	return active == null and GameMode.current_mode() == GameMode.Mode.EXPLORATION \
			and UIStack.can_open()


func use(user: Unit = null) -> void:
	if not can_use():
		return
	active = self
	_user = user if user else PartyManager.leader
	_came_from = get_viewport().get_camera_3d()
	_camera = Camera3D.new()
	_camera.name = "TerminalView"
	_camera.near = 0.03
	add_child(_camera)
	_camera.global_transform = _view_point.global_transform
	_camera.fov = view_fov
	CameraDirector.activate_cinematic_camera(_camera)
	# A fight that starts while the player is reading pulls them out.
	if not CombatManager.combat_started.is_connected(_on_combat):
		CombatManager.combat_started.connect(_on_combat)
	_open_overlay()
	_set_redraw(SubViewport.UPDATE_ALWAYS)
	_hide_blockers()
	_show_content()


## Hides the units standing between the glass and where the view comes in
## (the hero, who walked up to use it, and anyone at their shoulder).
func _hide_blockers() -> void:
	var from := _came_from.global_position if _came_from else _view_point.global_position
	var to := _view_point.global_position
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Node3D
		if unit == null or not unit.visible or unit.get_world_3d() != get_world_3d() or Space.of(unit) != Space.of(self):
			continue
		var at := unit.global_position
		# Nearest point on the floor-plane segment from the glass out to
		# a little behind the view point, toward where the view starts.
		var a := Vector2(_glass.global_position.x, _glass.global_position.z)
		var out := Vector2(to.x, to.z) + (Vector2(from.x, from.z) - Vector2(to.x, to.z)).limit_length(1.0)
		var p := Vector2(at.x, at.z)
		var t := clampf((p - a).dot(out - a) / maxf((out - a).length_squared(), 0.0001), 0.0, 1.0)
		if p.distance_to(a.lerp(out, t)) < HIDE_RADIUS:
			unit.visible = false
			_hidden.append(unit)


func _show_hidden() -> void:
	for unit in _hidden:
		if is_instance_valid(unit):
			unit.visible = true
	_hidden.clear()


## combat_started is relayed for every encounter, watched or not; only a
## fight in this screen's own world pulls the player away.
func _on_combat_started(turn_order: Array[Unit]) -> void:
	if not turn_order.is_empty() and turn_order[0].get_world_3d() == get_world_3d():
		step_away()


## Cuts back to the camera the player came from.
func step_away() -> void:
	if active != self or _leaving:
		return
	_leaving = true
	if _overlay and UIStack.is_open(_overlay):
		UIStack.pop(_overlay)
	_release()


func _release() -> void:
	if CombatManager.combat_started.is_connected(_on_combat):
		CombatManager.combat_started.disconnect(_on_combat)
	if is_instance_valid(_camera):
		if _camera.current:
			CameraDirector.deactivate_cinematic_camera()
		_camera.queue_free()
	_camera = null
	_came_from = null
	_user = null
	_on_release()
	_show_hidden()
	_leaving = false
	if active == self:
		active = null
	_go_idle()


## The idle page is drawn once and then left alone; the viewport only
## redraws every frame while someone is at the screen.
func _go_idle() -> void:
	_show_idle()
	_set_redraw(SubViewport.UPDATE_ONCE)


# A screen on UIStack while the player is seated: it takes the HUD down,
# and Escape popping it (UIStack's own cancel handling) walks away.
func _open_overlay() -> void:
	if _overlay == null:
		var layer := CanvasLayer.new()
		add_child(layer)
		_overlay = UIScreen.new()
		_overlay.name = "TerminalOverlay"
		_overlay.hides_hud = true
		_overlay.blocks_input_below = true
		_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_overlay.visible = false
		layer.add_child(_overlay)
		# Full screen, so what a screen puts on it can anchor to the edges.
		_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_overlay.visibility_changed.connect(func():
			if not _overlay.visible:
				step_away())
	UIStack.push(_overlay)


func _unhandled_input(event: InputEvent) -> void:
	if active != self:
		return
	if _leaving:
		# Still gliding out: Escape belongs to the screen until it is done,
		# not to whatever menu would open under it.
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
		return
	# Handled inside the world's SubViewport is handled at the root too
	# (the container passes the flag up), so UIStack never also opens the
	# esc menu on the Escape that just stepped away; terminal_demo checks it.
	if _screen_input(event):
		get_viewport().set_input_as_handled()


static func _is_key(event: InputEvent, keys: Array) -> bool:
	var key := event as InputEventKey
	return key != null and key.pressed and not key.echo and key.keycode in keys


## Where the mouse is on the page (the screen viewport's pixels), or null:
## the mouse ray meets the glass, and the point is bent the way
## crt_screen.gdshader bends the picture. Pass a mouse event's own
## position when there is one: the viewport's remembered mouse position
## only follows the real mouse, not events pushed into it.
func _mouse_on_page(at: Variant = null) -> Variant:
	if not is_instance_valid(_camera):
		return null
	var mouse: Vector2 = at if at != null else get_viewport().get_mouse_position()
	var plane := Plane(_glass.global_basis.z.normalized(), _glass.global_position)
	var hit: Variant = plane.intersects_ray(_camera.project_ray_origin(mouse), _camera.project_ray_normal(mouse))
	if hit == null:
		return null
	var local: Vector3 = _glass.global_transform.affine_inverse() * (hit as Vector3)
	var quad := (_glass.mesh as QuadMesh).size
	var uv := Vector2(local.x / quad.x + 0.5, 0.5 - local.y / quad.y)
	var curvature: float = _glass_material.get_shader_parameter("curvature")
	var face: Variant = _glass_material.get_shader_parameter("face_size")
	var c: Vector2 = (uv * 2.0 - Vector2.ONE) / (float(face) if face != null else 1.0)
	c *= 1.0 + curvature * c.dot(c) * 0.5
	return (c * 0.5 + Vector2(0.5, 0.5)) * Vector2(_viewport.size)


func _exit_tree() -> void:
	if CombatManager.combat_started.is_connected(_on_combat):
		CombatManager.combat_started.disconnect(_on_combat)
	if active == self:
		active = null
		if _overlay and UIStack.is_open(_overlay):
			UIStack.pop(_overlay)
		if is_instance_valid(_camera) and _camera.current:
			CameraDirector.deactivate_cinematic_camera()
	_on_exit()


# --- What a kind of screen fills in -------------------------------------

func _setup_page() -> void:
	pass


func _show_idle() -> void:
	pass


func _show_content() -> void:
	pass


func _screen_input(_event: InputEvent) -> bool:
	return false


func _on_release() -> void:
	pass


## How far sitting down slips the vertical hold: the green tube's log-in
## roll, or none for a style without one (a desktop has its boot screen).
func _log_in_rolls() -> float:
	return VHOLD_ROLLS if style == null or style.roll_on_use else 0.0


## Leaving the tree, after the shared clean-up.
func _on_exit() -> void:
	pass


func _scroll_velocity() -> float:
	return 0.0


func _scroll_rect() -> Vector4:
	return Vector4.ZERO
