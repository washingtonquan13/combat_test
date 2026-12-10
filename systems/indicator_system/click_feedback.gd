class_name ClickFeedback
extends Node3D
## What the player sees and hears the moment a click is decided, and the
## OS cursor between clicks. Owned by ClickRouter (built in its _ready)
## and told by it, at its decision points, what happened - this node
## decides nothing. A click that was taken gets a soft tick, and a move
## order also a shrinking white ring at the destination. A click that was
## refused gets a lower tick, a red ring and, when the router gave one, a
## short reason floating over the spot. Before this, a refused click and
## a click that missed looked identical: nothing happened either way.
##
## One node rather than calls scattered through the intents, so the look
## and sound of "yes" and "no" live in one place and every decision point
## reaches them the same way.
##
## Markers are top_level Decals, the same arrangement as the unit rings
## (UnitSelection): a decal paints whatever ground is under it, slopes and
## steps included, where a flat ribbon would float or sink, and its
## cull_mask leaves out Unit.RENDER_LAYER so a ring never paints a boot.
##
## A decal only paints ground inside its box, so a click on a point in
## the AIR (a flier's move on the height plane) would show no ring at
## all. Given the floor under such a point, the ring pulses on that floor
## and a shrinking PathTube ring marks the midair point itself, joined
## to it by a drop line for the moment of the pulse.
##
## A crawler's order can end on a wall or a ceiling. There the decal is
## turned to lie on that surface (surface_normal), and the ring held at the
## end of its route sits on the surface too, not at the route's own point a
## body's height out from it.
##
## After the pulse, each unit the player ordered keeps a smaller ring at
## the end of its route, breathing, until it stops walking that route:
## arrived, stopped, or given another order (the CRPG convention - the
## spot you sent someone stays marked until they get there). Polled from
## the unit's own route each frame, so no "arrived" bookkeeping can go
## stale.

## Played on a click that was taken. Null means the code-built tick below,
## so the game needs no audio asset for this; drop a real stream in here
## to replace it.
@export var confirm_sound: AudioStream = null
## Played on a refused click. Null means the code-built low tick below.
@export var refuse_sound: AudioStream = null
## A UI sound, not a world one: non-positional, on Master (the project
## has only Master and Music).
@export var sound_bus: StringName = &"Master"
@export var confirm_volume_db: float = -14.0
@export var refuse_volume_db: float = -12.0

## Ring diameter at the start of the marker, in metres, and the fraction
## of it the ring shrinks to as it fades.
## BG3's red hand over something someone else owns (Owned.forbidden).
## Godot has no such shape, so it is drawn and put on an OS shape nothing
## else here uses.
const STEAL_CURSOR := Input.CURSOR_HELP
const STEAL_HAND := "res://ui/cursors/steal_hand.svg"
const STEAL_HOTSPOT := Vector2(11, 3)

const MARKER_SIZE: float = 0.9
const MARKER_END_SCALE: float = 0.35
const MARKER_SECONDS: float = 0.5
## Ring width as a fraction of its radius - a UnitSelection ring texture,
## shared with every unit ring of that width.
const MARKER_RING_WIDTH: float = 0.22
## Decal box height: the vertical slop the ring tolerates, as for the
## unit rings (UnitSelection.DECAL_HEIGHT).
const MARKER_HEIGHT: float = 0.8
## A refusal's reason is read, not glanced at, so it stays a little
## longer than the ring and drifts up while it fades.
const REASON_SECONDS: float = 1.1
const REASON_HEIGHT: float = 0.9
const REASON_RISE: float = 0.35
## Above this over its floor a clicked point is in the air.
const MIDAIR_HEIGHT: float = 0.25
const MIDAIR_RING_SEGMENTS: int = 28
## The ring held at a destination while the unit walks there: diameter,
## breathing period, and the alpha range it breathes through.
const HOLD_SIZE: float = 0.55
const HOLD_PERIOD: float = 1.1
const HOLD_ALPHA_MIN: float = 0.35
const HOLD_GROW: float = 0.12

var _confirm_player: AudioStreamPlayer
var _refuse_player: AudioStreamPlayer
## Only one reason is ever up: a second refusal replaces the first rather
## than stacking text over the same few cells while the player retries.
var _reason_label: Label3D = null
## What this node last set the OS default cursor to. Tracked so the
## router can hand in its answer every frame and Input only hears about
## changes - every set_default_cursor_shape sends a fake mouse motion
## through the input pipeline.
var _cursor_shape: Input.CursorShape = Input.CURSOR_ARROW
## Unit -> {decal, end}: the destination ring held for a unit walking a
## route that ends at `end`.
var _held: Dictionary = {}
var _hold_clock: float = 0.0


func _ready() -> void:
	Input.set_custom_mouse_cursor(load(STEAL_HAND), STEAL_CURSOR, STEAL_HOTSPOT)
	_confirm_player = _make_player(confirm_sound if confirm_sound else _tick(1500.0, 1150.0, 0.04, 0.35, 120.0), confirm_volume_db)
	_refuse_player = _make_player(refuse_sound if refuse_sound else _tick(280.0, 190.0, 0.14, 0.4, 35.0), refuse_volume_db)


## The router carries this node between worlds (WorldManager reparents
## the attention nodes) and may be paused or disabled with a menu up; in
## every one of those it stops deciding the cursor, so the cursor must
## not stay saying "attack" over whatever is on screen next.
func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PAUSED or what == NOTIFICATION_DISABLED:
		show_cursor(Input.CURSOR_ARROW)


## A move order was given: ring at the destination, tick. floor_point is
## the floor under a midair destination (Cursor.floor_below), or null.
func confirm_move(point, floor_point = null, surface_normal: Vector3 = Vector3.ZERO) -> void:
	_confirm_player.play()
	if point is Vector3:
		_spawn_marker(point, floor_point, IndicatorPalette.OK, surface_normal)


## Holds a breathing ring at the end of unit's current route until it
## stops walking that route. floor_point: the floor under a midair end
## (a decal only paints ground), or null.
func hold_destination(unit: Unit, floor_point = null) -> void:
	_release(unit)
	var route: Dictionary = unit.current_route()
	if route.is_empty():
		return
	var path: PackedVector3Array = route.path
	var end: Vector3 = path[path.size() - 1]
	var decal: Decal = _ring_decal(IndicatorPalette.OK, HOLD_SIZE)
	decal.global_position = floor_point if floor_point is Vector3 else end
	var surface: Dictionary = CrawlPose.surface_at(unit, end)
	if not surface.is_empty() and (surface.normal as Vector3).y < UnitMovement.CLING_BELOW:
		decal.global_transform = Transform3D(CrawlPose.lying_on(surface.normal), surface.point)
	_held[unit] = {"decal": decal, "end": end}


func _process(delta: float) -> void:
	if _held.is_empty():
		return
	_hold_clock += delta
	var wave: float = 0.5 + 0.5 * sin(_hold_clock * TAU / HOLD_PERIOD)
	for unit in _held.keys():
		var decal: Decal = _held[unit].decal
		if not _still_heading(unit, _held[unit].end) or not is_instance_valid(decal):
			_release(unit)
			continue
		var alpha: float = IndicatorPalette.OK.a * lerpf(HOLD_ALPHA_MIN, 1.0, wave)
		decal.modulate = Color(IndicatorPalette.OK, alpha)
		decal.emission_energy = alpha
		var diameter: float = HOLD_SIZE * (1.0 + HOLD_GROW * wave)
		decal.size = Vector3(diameter, MARKER_HEIGHT, diameter)


static func _still_heading(unit, end: Vector3) -> bool:
	if not is_instance_valid(unit) or not unit.is_moving():
		return false
	var route: Dictionary = unit.current_route()
	if route.is_empty():
		return false
	var path: PackedVector3Array = route.path
	return path[path.size() - 1].is_equal_approx(end)


func _release(unit) -> void:
	if not _held.has(unit):
		return
	var decal = _held[unit].decal
	if is_instance_valid(decal):
		decal.queue_free()
	_held.erase(unit)


## A click was taken but needs no marker of its own (an ability cast -
## the cast itself is the answer on screen).
func confirm() -> void:
	_confirm_player.play()


## A click was refused. point may be null (the ray missed): then there is
## only the sound, since there is nowhere to put the ring or the reason.
## floor_point as for confirm_move.
func refuse(point, reason: String, floor_point = null, surface_normal: Vector3 = Vector3.ZERO) -> void:
	_refuse_player.play()
	if not (point is Vector3):
		return
	_spawn_marker(point, floor_point, IndicatorPalette.BLOCKED, surface_normal)
	if reason != "":
		_show_reason(point, reason)


## Sets the OS cursor. The router decides the shape; this only applies it
## when it changed. The default shape is what every Control left at
## CURSOR_ARROW shows too, so the router hands in the arrow whenever the
## mouse is over UI.
func show_cursor(shape: Input.CursorShape) -> void:
	if shape == _cursor_shape:
		return
	_cursor_shape = shape
	Input.set_default_cursor_shape(shape)


## The ring for a click at point: on the ground there, or, for a point
## in the air over floor_point, on that floor and in the air both.
func _spawn_marker(point: Vector3, floor_point, color: Color, surface_normal: Vector3 = Vector3.ZERO) -> void:
	if floor_point is Vector3 and point.y - (floor_point as Vector3).y >= MIDAIR_HEIGHT:
		var below := Vector3(point.x, (floor_point as Vector3).y, point.z)
		_spawn_ring(below, color)
		_spawn_air_ring(point, below, color)
		return
	_spawn_ring(point, color, surface_normal)


## A ring at a midair point and a drop line to the floor, shrinking and
## fading with the floor ring. PathTubes are built in world space, so the
## shrink rebuilds the ring each step rather than scaling a node.
func _spawn_air_ring(point: Vector3, below: Vector3, color: Color) -> void:
	var unit_layer: int = 1 << (Unit.RENDER_LAYER - 1)
	var ring := PathTube.new()
	ring.fade_start = 0.0
	ring.fade_end = 0.0
	ring.layers = unit_layer
	add_child(ring)
	var drop := PathTube.new()
	drop.width = 0.02
	drop.fade_start = 0.2
	drop.fade_end = 0.2
	drop.layers = unit_layer
	add_child(drop)
	drop.show_line(PackedVector3Array([point, below]), Color(color, color.a * 0.7))

	var radius: float = MARKER_SIZE * 0.5
	var step := func(t: float) -> void:
		var r: float = radius * lerpf(1.0, MARKER_END_SCALE, 1.0 - pow(1.0 - t, 3.0))
		var faded := Color(color, color.a * (1.0 - t * t))
		var points := PackedVector3Array()
		for i in range(MIDAIR_RING_SEGMENTS + 1):
			var angle: float = (float(i) / MIDAIR_RING_SEGMENTS) * TAU
			points.append(point + Vector3(cos(angle), 0.0, sin(angle)) * r)
		ring.show_line(points, faded)
		drop.visible = t < 0.999
	step.call(0.0)

	# Bound to the ring, so a world freed mid-fade takes the tween with it.
	var tween: Tween = ring.create_tween()
	tween.tween_method(step, 0.0, 1.0, MARKER_SECONDS)
	tween.tween_callback(ring.queue_free)
	tween.tween_callback(drop.queue_free)


func _spawn_ring(point: Vector3, color: Color, surface_normal: Vector3 = Vector3.ZERO) -> void:
	var decal: Decal = _ring_decal(color, MARKER_SIZE)
	decal.global_position = point
	if surface_normal != Vector3.ZERO:
		decal.global_basis = CrawlPose.lying_on(surface_normal)

	# Bound to the decal, so a world freed mid-fade takes the tween with it.
	var end_size := Vector3(MARKER_SIZE * MARKER_END_SCALE, MARKER_HEIGHT, MARKER_SIZE * MARKER_END_SCALE)
	var faded := Color(color, 0.0)
	var tween: Tween = decal.create_tween().set_parallel(true)
	tween.tween_property(decal, "size", end_size, MARKER_SECONDS).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(decal, "modulate", faded, MARKER_SECONDS).set_ease(Tween.EASE_IN)
	tween.tween_property(decal, "emission_energy", 0.0, MARKER_SECONDS)
	tween.chain().tween_callback(decal.queue_free)


## A ring decal of the given diameter, added under this node.
func _ring_decal(color: Color, diameter: float) -> Decal:
	var decal := Decal.new()
	decal.top_level = true
	decal.size = Vector3(diameter, MARKER_HEIGHT, diameter)
	decal.normal_fade = 0.6
	decal.upper_fade = 0.1
	decal.lower_fade = 0.1
	decal.albedo_mix = 1.0
	decal.cull_mask = 0xFFFFF & ~(1 << (Unit.RENDER_LAYER - 1))
	# Over the unit rings and ground surfaces, which sit at 1.0.
	decal.sorting_offset = 2.0
	var textures: Array = UnitSelection._ring_textures_for(MARKER_RING_WIDTH)
	decal.texture_albedo = textures[0]
	decal.texture_emission = textures[1]
	decal.modulate = color
	decal.emission_energy = color.a
	add_child(decal)
	return decal


## Styled like the movement preview's cost readout: billboarded, screen-
## constant, no depth test - so a wall in front of the spot cannot hide
## why the click there was refused.
func _show_reason(point: Vector3, reason: String) -> void:
	if is_instance_valid(_reason_label):
		_reason_label.queue_free()
	var label := Label3D.new()
	label.top_level = true
	label.text = reason
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.fixed_size = true
	label.pixel_size = 0.0012
	label.font_size = 26
	label.outline_size = 8
	label.outline_modulate = IndicatorPalette.EDGE
	label.modulate = IndicatorPalette.BLOCKED
	label.no_depth_test = true
	# On the units' layer, so no ground decal (these rings included)
	# paints over the text.
	label.layers = 1 << (Unit.RENDER_LAYER - 1)
	add_child(label)
	var start: Vector3 = point + Vector3(0.0, REASON_HEIGHT, 0.0)
	label.global_position = start
	_reason_label = label

	var tween: Tween = label.create_tween().set_parallel(true)
	tween.tween_property(label, "global_position", start + Vector3(0.0, REASON_RISE, 0.0), REASON_SECONDS).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, REASON_SECONDS * 0.5).set_delay(REASON_SECONDS * 0.5)
	tween.tween_property(label, "outline_modulate:a", 0.0, REASON_SECONDS * 0.5).set_delay(REASON_SECONDS * 0.5)
	tween.chain().tween_callback(label.queue_free)


func _make_player(stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = sound_bus
	player.volume_db = volume_db
	add_child(player)
	return player


## A short decaying sine sweep, as 16-bit mono PCM - the default UI tick,
## so the feedback works without shipping an asset. The sub-millisecond
## attack keeps the first sample from popping; the decay is steep enough
## that the last sample is near silence, so the end does not pop either.
static func _tick(freq_from: float, freq_to: float, seconds: float, amplitude: float, decay: float) -> AudioStreamWAV:
	var rate: int = 22050
	var count: int = int(rate * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase: float = 0.0
	for i in count:
		var t: float = float(i) / rate
		phase += TAU * lerpf(freq_from, freq_to, t / seconds) / rate
		var envelope: float = exp(-t * decay) * minf(1.0, t * 2000.0)
		data.encode_s16(i * 2, int(sin(phase) * envelope * amplitude * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
