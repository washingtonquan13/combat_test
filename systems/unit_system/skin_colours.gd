class_name SkinColours
extends Resource
## What it takes to give a scanned skin another colour and leave it a skin (docs/systems/unit.md). The person's middle colour
## is swapped for the one wanted, so each pore, freckle and flush stays as far from the middle as it was; and what differs
## between light and dark skin in its own way, the lips and palms above all, goes that way (`face`, `arms`).
## Everything but the choices is written by tools/body_lab/skin/tone_map.py and bake_tone.gd.

## What is offered in character creation, light to dark.
@export var choices: Array[Color] = []
## Each person's own middle colour, by their folder in assets/characters/vitruvian.
@export var own: Dictionary[String, Color] = {}
## How much darker the dark skins measured were than the light ones, in -log colour.
@export var span: float = 1.0
## How each spot of the face and of the arms' sheet differs from light to dark, in -log colour: 0.5 is as the whole does.
@export var face: Texture2D
@export var arms: Texture2D
@export var arms_sheet: String = "bskin2.res"


## Gives `skin`, a material of skin.gdshader worn by `who`, the colour `wanted`.
func recolour(skin: ShaderMaterial, who: String, wanted: Color, is_face: bool) -> void:
	if not own.has(who):
		return
	var from: Vector3 = depth(own[who])
	var to: Vector3 = depth(wanted)
	skin.set_shader_parameter(&"tone_shift", to - from)
	skin.set_shader_parameter(&"tone_lean", clampf((to - from).dot(Vector3.ONE) / 3.0 / span, -1.0, 1.0))
	var sheet := skin.get_shader_parameter(&"texture_albedo") as Texture2D
	if is_face:
		skin.set_shader_parameter(&"texture_tone", face)
	elif sheet and sheet.resource_path.get_file() == arms_sheet:
		skin.set_shader_parameter(&"texture_tone", arms)


## How much of each colour the skin swallows.
static func depth(colour: Color) -> Vector3:
	var light: Color = colour.srgb_to_linear()
	return Vector3(-log(maxf(light.r, 0.003)), -log(maxf(light.g, 0.003)), -log(maxf(light.b, 0.003)))
