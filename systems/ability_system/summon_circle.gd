class_name SummonCircle
extends Node3D
## A summoning seal drawn on the ground: five layered rings from
## assets/vfx/summon_seals/ (border, band, star, sigils, centre), each its
## own flat quad so it can spin on its own. The rings inscribe one after
## another, the outer ring and the inner figure turn opposite ways as two
## pieces while the lettering lights up in turn, the whole seal flares, holds, then fades and frees
## itself. SummonCircleStep spawns it and waits for `flared`, which is
## when the summon appears.

signal flared

const LAYERS := ["border", "band", "star", "sigils", "centre"]
const SHADER := preload("res://systems/ability_system/summon_circle.gdshader")

## Seal file prefix in assets/vfx/summon_seals/ (mars_2, mars_7).
var seal: String = "mars_7"
var radius: float = 1.6
var tint: Color = Color(0.75, 0.35, 1.0)
## Seconds: rings inscribed by draw_time, flare at flare_time, gone at end_time.
var draw_time: float = 1.0
var flare_time: float = 1.3
var hold_time: float = 1.2
var fade_time: float = 0.6

# Per layer: start of its inscribe (fraction of draw_time), spin rad/s, sectors lit in turn.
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
		mat.set_shader_parameter("tint", tint)
		mat.set_shader_parameter("reveal", 0.0)
		mat.set_shader_parameter("sectors", float(SPEC[layer][2]))
		var q := MeshInstance3D.new()
		q.mesh = mesh
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position.y = 0.03 + 0.002 * i
		add_child(q)
		_quads[layer] = q
		i += 1
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = tint
	light.omni_range = radius * 3.0
	light.light_energy = 0.0
	light.position.y = 0.4
	add_child(light)


func _process(delta: float) -> void:
	_t += delta
	var end_time := flare_time + hold_time + fade_time
	# Flare: a short bright spike, then settle to a steady glow.
	var flare := 0.0
	if _t > flare_time:
		flare = exp(-(_t - flare_time) * 3.0)
	var fade := clampf((end_time - _t) / fade_time, 0.0, 1.0)
	for layer in _quads:
		var q: MeshInstance3D = _quads[layer]
		var mat: ShaderMaterial = q.material_override
		var spec: Array = SPEC[layer]
		var fade_in := 1.0
		var start: float = spec[0] * draw_time
		var reveal := clampf((_t - start) / (draw_time * 0.6), 0.0, 1.0)
		# The star's strokes cross the whole seal, so a wipe leaves lone
		# segments; it brightens in place instead.
		if layer == "star":
			fade_in = reveal
		mat.set_shader_parameter("reveal", 1.0 if layer == "star" else ease(reveal, 0.6))
		mat.set_shader_parameter("energy", 1.8 + 9.0 * flare)
		mat.set_shader_parameter("sweep", _t * 0.6)
		mat.set_shader_parameter("fade", fade * fade_in)
		q.rotation.y += spec[1] * delta * (1.0 + 3.0 * flare)
	($Glow as OmniLight3D).light_energy = (0.8 + 10.0 * flare) * fade * minf(_t / draw_time, 1.0)
	if not _flared and _t >= flare_time:
		_flared = true
		flared.emit()
	if _t >= end_time:
		queue_free()
