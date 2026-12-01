class_name ScreenStyle
extends Resource
## How a ScreenProp's glass looks: the crt_screen.gdshader settings that
## tell one kind of tube from another, plus the colour of the light it
## throws into the room. The shader's own defaults are the shelter's green
## text terminal, so a prop with no style looks exactly like that one; a
## colour monitor (colour_monitor.tres) is a flatter, sharper, less
## smeared tube with a colour shadow mask and white light.
##
## Only the look lives here. The flicker, bursts and scan lines a prop
## animates stay on ScreenProp, and their strengths are scaled by these.

## How far the glass bulges (0 is flat).
@export_range(0.0, 0.3) var curvature: float = 0.12
@export_range(0.0, 0.5) var corner_radius: float = 0.16
@export_range(0.0, 1.0) var scanline_strength: float = 0.35
@export_range(0.0, 1.0) var vignette: float = 0.55
@export_range(0.5, 3.0) var brightness: float = 1.35
## The faint light the tube gives off with nothing drawn. Never fully
## black: the shader takes its direction for the rolling scan line.
@export_color_no_alpha var base_glow: Color = Color(0.012, 0.03, 0.016)
@export_range(0.0, 2.0) var halo_strength: float = 0.9
## Phosphor smear behind moving text.
@export_range(0.0, 0.2) var persistence: float = 0.025
## The dark band that rolls up the tube.
@export_range(0.0, 0.2) var roll_strength: float = 0.05
@export_range(0.0, 0.2) var noise_strength: float = 0.035
## The bright line that sweeps down now and then.
@export_range(0.0, 0.5) var scan_strength: float = 0.12
## The colour tube's RGB stripes (0 is none: a monochrome tube has none).
@export_range(0.0, 1.0) var mask_strength: float = 0.0
## How much of the glass quad the tube's face fills; the rest is bezel.
@export_range(0.5, 1.0) var face_size: float = 1.0
@export_color_no_alpha var bezel_color: Color = Color(0.012, 0.012, 0.012)
## The ScreenLight's colour.
@export_color_no_alpha var light_color: Color = Color(0.15, 1.0, 0.5)
## Whether sitting down slips the vertical hold (the green tube's log-in
## roll). A desktop that boots has its own boot screen instead.
@export var roll_on_use: bool = true

const PARAMS: Array[StringName] = [&"curvature", &"corner_radius", &"scanline_strength",
	&"vignette", &"brightness", &"base_glow", &"halo_strength", &"persistence",
	&"roll_strength", &"noise_strength", &"scan_strength", &"mask_strength",
	&"face_size", &"bezel_color"]


func apply(material: ShaderMaterial) -> void:
	for param in PARAMS:
		material.set_shader_parameter(param, get(param))
