## The wind sky's cloud shadows on the ground: draws the clouds from above into
## a small picture (cloud_shadow.gdshader) and lays it over the sun's or moon's
## light, so shadows fall where the clouds stand between it and the ground.
## Child of a SkyDriver, which calls follow() each frame.
##
## The picture is redrawn twice a second, or when the light jumps (a time skip),
## and slides with the wind in between.
## The engine copies a light's picture only when the light is given it, so each
## new drawing is given anew once it is drawn (LEND_AFTER).
## Owner doc: docs/systems/sky.md.
extends SubViewport

const Painting := preload("res://world/sky/sky_painting.gd")
const SHADER := preload("res://world/sky/cloud_shadow.gdshader")
const PIXELS := 1024
## Cloud clock seconds between redraws (6 = one real second).
const REDRAW := 3.0
## Frames a drawing gets to finish before the light copies it. With 0 a drawing
## made just after another (a time skip) could be copied with the old content.
const LEND_AFTER := 1
## The patches fade to an even light as the light sinks through these
## elevations (deg): under them they would race and stretch.
const LOW_LIGHT := Vector2(4.0, 12.0)
## The low deck's height in km (WIND_KM in sky_wind.gdshaderinc).
const DECK_KM := 2.8

var _mat := ShaderMaterial.new()
var _painting: Painting
# Middle (m) and clock of the picture being drawn and of the one in use.
var _drawn_centre := Vector2.ZERO
var _drawn_clock := -INF
var _used_centre := Vector2.ZERO
var _used_clock := 0.0
var _drawn_on := -1  # process frame of a drawing not yet in use
var _lent_to := RID()  # the light holding the picture


func _init() -> void:
	size = Vector2i(PIXELS, PIXELS)
	disable_3d = true
	gui_disable_input = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	_mat.shader = SHADER
	var sheet := ColorRect.new()
	sheet.size = size
	sheet.material = _mat
	add_child(sheet)


func follow(light: DirectionalLight3D, painting: Painting, clock: float) -> void:
	if painting == null or not painting.casts_shadows or painting.wind_sheet == null \
			or not RenderingServer.has_method(&"light_directional_set_projector_transform"):
		_let_go()
		return
	# Metres the light is shifted over the ground on its way down from the plane.
	var to_light := light.global_basis.z
	var up := maxf(to_light.y, 0.07)
	var shift := Vector2(to_light.x, to_light.z) / up * painting.shadow_height
	var frame := Engine.get_process_frames()
	if _drawn_on >= 0:
		if frame > _drawn_on + LEND_AFTER:
			_drawn_on = -1
			_used_centre = _drawn_centre
			_used_clock = _drawn_clock
			_lend(light)
	elif painting != _painting or absf(clock - _drawn_clock) >= REDRAW \
			or shift.distance_to(_drawn_centre) > painting.shadow_half_size * 0.05:
		_draw(painting, shift, clock, rad_to_deg(asin(clampf(to_light.y, 0.0, 1.0))))
		_drawn_on = frame
	if not _lent_to.is_valid():
		return
	var wind := deg_to_rad(painting.wind_to_deg)
	var slid := Vector2(sin(wind), cos(wind)) * painting.wind_speed.y \
			* (painting.shadow_height / DECK_KM) * (clock - _used_clock) / 6.0
	# uv of a world point: up along the light to the plane, then back to where
	# its cloud stood when the picture was drawn.
	var s := 0.5 / painting.shadow_half_size
	var kx := to_light.x / up * s
	var kz := to_light.z / up * s
	var at := (shift - slid - _used_centre) * s
	RenderingServer.call(&"light_directional_set_projector_transform", light.get_base(),
			Transform3D(Basis(Vector3(s, 0, 0), Vector3(-kx, -kz, 0), Vector3(0, s, 0)),
			Vector3(at.x + 0.5, at.y + 0.5, 0.0)))


## Takes the picture from the light and gives it anew, which makes the engine
## copy it. Through the server: Light3D warns that a viewport's picture is only
## copied once, which is what this deals with.
func _lend(light: DirectionalLight3D) -> void:
	_lent_to = light.get_base()
	RenderingServer.light_set_projector(_lent_to, RID())
	RenderingServer.light_set_projector(_lent_to, get_texture().get_rid())


func _let_go() -> void:
	if _lent_to.is_valid():
		RenderingServer.light_set_projector(_lent_to, RID())
	_lent_to = RID()
	_drawn_clock = -INF
	_drawn_on = -1


# Before the light or the picture is freed.
func _exit_tree() -> void:
	_let_go()


func _draw(painting: Painting, shift: Vector2, clock: float, light_deg: float) -> void:
	_painting = painting
	_drawn_centre = shift
	_drawn_clock = clock
	for field: StringName in Painting.WIND_FIELDS:
		_mat.set_shader_parameter(field, painting.get(field))
	_mat.set_shader_parameter(&"centre", shift)
	_mat.set_shader_parameter(&"half_size", painting.shadow_half_size)
	_mat.set_shader_parameter(&"plane_height", painting.shadow_height)
	_mat.set_shader_parameter(&"clock", clock)
	_mat.set_shader_parameter(&"shape", smoothstep(LOW_LIGHT.x, LOW_LIGHT.y, light_deg))
	render_target_update_mode = SubViewport.UPDATE_ONCE
