class_name SummonCircle
extends Node3D
## A summoning seal drawn on the ground: five layered rings from
## assets/vfx/summon_seals/ (border, band, star, sigils, centre), each its
## own flat quad. A pen draws it: the three circles one after another,
## the lettering burning in behind it, then the star as one unbroken line
## with each sigil lit as the pen passes, then the centre (the order is
## baked into <seal>_<layer>_time.png by tools/vfx/bake_seal_timemap.py).
## The pen burns: strokes ignite white-yellow at the tip and cool to a
## flickering ember red, the ground light (a flickering fire light) rides the
## tip, and embers rise from the lines. The seal is still while drawn; at the
## flare the outer ring and inner figure lurch opposite ways as two pieces.
## It flares, holds, the fire dies, a scorch lingers, then it frees itself. SummonCircleStep spawns it and waits for `flared`, which is
## when the summon appears.

signal flared

const LAYERS := ["border", "band", "star", "sigils", "centre"]
const SHADER := preload("res://systems/ability_system/summon_circle.gdshader")

## Seal file prefix in assets/vfx/summon_seals/ (mars_2, mars_7).
var seal: String = "mars_7"
var radius: float = 1.6
var tint: Color = Color(1.0, 0.45, 0.12)
## Seconds: rings inscribed by draw_time, flare at flare_time, gone at end_time.
var draw_time: float = 1.5
var flare_time: float = 1.75
var hold_time: float = 1.2
var fade_time: float = 0.6
## Seconds the burned mark stays after the fire dies.
var scorch_time: float = 2.5

# Per layer: (unused), spin rad/s at the flare, (unused).
# Two moving parts: the outer ring (circles + lettering) turns one way, the
# inner figure (star, sigils, centre) the other, each as one piece.
const OUTER_SPIN := 0.3
const INNER_SPIN := -0.25
const SPEC := {
	"border": [0.0, OUTER_SPIN, 0],
	"band": [0.15, OUTER_SPIN, 12],
	"star": [0.35, INNER_SPIN, 0],
	"sigils": [0.5, INNER_SPIN, 0],
	"centre": [0.65, INNER_SPIN, 0],
}

var _quads := {}
var _pen: Array = []  # [[t, group, u, v], ...] from <seal>_pen.json
var _t := 0.0
var _flared := false


func _ready() -> void:
	var i := 0
	for layer in LAYERS:
		var tex := load("res://assets/vfx/summon_seals/%s_%s.png" % [seal, layer]) as Texture2D
		if tex == null:
			continue
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(radius * 2.0, radius * 2.0)
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.render_priority = i
		mat.set_shader_parameter("seal", tex)
		mat.set_shader_parameter("timemap", load("res://assets/vfx/summon_seals/%s_%s_time.png" % [seal, layer]))
		mat.set_shader_parameter("clock", 0.0)
		var q := MeshInstance3D.new()
		q.mesh = mesh
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position.y = 0.03 + 0.002 * i
		add_child(q)
		_quads[layer] = q
		i += 1
	var f := FileAccess.open("res://assets/vfx/summon_seals/%s_pen.json" % seal, FileAccess.READ)
	if f:
		_pen = JSON.parse_string(f.get_as_text()).get("pen", [])
	var embers := GPUParticles3D.new()
	embers.name = "Embers"
	embers.amount = 48
	embers.lifetime = 1.4
	embers.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = radius * 0.9
	pm.emission_ring_inner_radius = radius * 0.3
	pm.emission_ring_height = 0.0
	pm.direction = Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = 0.3
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.4, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	var fadeout := Gradient.new()
	fadeout.set_color(0, Color(1.0, 0.8, 0.4, 1.0))
	fadeout.set_color(1, Color(0.8, 0.1, 0.0, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fadeout
	pm.color_ramp = ramp
	embers.process_material = pm
	var spark := QuadMesh.new()
	spark.size = Vector2(0.03, 0.03)
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	sm.albedo_color = Color(4, 2, 0.8)
	spark.material = sm
	embers.draw_pass_1 = spark
	embers.position.y = 0.05
	add_child(embers)
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = tint
	light.omni_range = radius * 3.0
	light.light_energy = 0.0
	light.position.y = 0.4
	add_child(light)


func _process(delta: float) -> void:
	_t += delta
	var fire_out := flare_time + hold_time + fade_time
	var end_time := fire_out + scorch_time
	# Flare: a short bright spike, then settle to a steady glow.
	var flare := 0.0
	if _t > flare_time:
		flare = exp(-(_t - flare_time) * 3.0)
	var fade := clampf((fire_out - _t) / fade_time, 0.0, 1.0)
	var scorch := clampf((end_time - _t) / scorch_time, 0.0, 1.0)
	var flicker := 0.8 + 0.2 * sin(_t * 23.0) * sin(_t * 9.7 + 1.3)
	($Embers as GPUParticles3D).emitting = _t > 0.1 and _t < fire_out - fade_time * 0.5
	for layer in _quads:
		var q: MeshInstance3D = _quads[layer]
		var mat: ShaderMaterial = q.material_override
		var spec: Array = SPEC[layer]
		mat.set_shader_parameter("clock", _t / draw_time)
		mat.set_shader_parameter("energy", 1.6 + 6.0 * flare)
		mat.set_shader_parameter("flare", flare)
		mat.set_shader_parameter("time", _t)
		mat.set_shader_parameter("fade", fade)
		mat.set_shader_parameter("scorch", scorch)
		# Still while drawn; the flare wrenches the two pieces round.
		q.rotation.y += spec[1] * delta * 4.0 * flare
	var glow := $Glow as OmniLight3D
	glow.light_energy = (0.8 + 10.0 * flare) * fade * minf(_t / draw_time, 1.0) * flicker
	var tip = _pen_at(_t / draw_time)
	if tip != null:
		glow.light_energy = 1.6 * flicker
		glow.position = Vector3(tip.x, 0.25, tip.z)
	else:
		glow.position = glow.position.lerp(Vector3(0, 0.4, 0), minf(delta * 6.0, 1.0))
	if not _flared and _t >= flare_time:
		_flared = true
		flared.emit()
	if _t >= end_time:
		queue_free()


## Where the pen tip is at draw progress `c`, in this node's space, turned
## with the ring it is drawing; null when no stroke is being drawn.
func _pen_at(c: float):
	for i in range(_pen.size() - 1):
		var a: Array = _pen[i]
		var b: Array = _pen[i + 1]
		if c < a[0] or c > b[0] or a[1] != b[1]:
			continue
		var w := (c - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
		var uv := Vector2(a[2], a[3]).lerp(Vector2(b[2], b[3]), w) - Vector2(0.5, 0.5)
		var local := Vector3(uv.x * radius * 2.0, 0.0, uv.y * radius * 2.0)
		var q: Node3D = _quads["border" if a[1] == "outer" else "star"]
		return local.rotated(Vector3.UP, q.rotation.y)
	return null
