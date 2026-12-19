## One named painted sky ("uneasy"): the cloud map an area shows and how it is
## lit. Given to a SkyDriver (`painting`), which writes it to the sky material
## on each sky step. The map holds cloud thickness only, so any hour's sun and
## moon light it. Made by tools/sky/paint_sky.py. Owner doc:
## docs/systems/sky.md.
class_name SkyPainting
extends Resource

## The fields written to the sky material, by the same names
## (world/sky/sky_paint.gdshaderinc explains each).
const MATERIAL_FIELDS: Array[StringName] = [
	&"paint_amount", &"paint_map", &"paint_depth", &"paint_turn_deg_h",
	&"paint_sun", &"paint_ambient", &"paint_ambient_saturation",
	&"paint_shade", &"paint_haze_deg",
	&"paint_veil", &"paint_veil_deg", &"paint_veil_tint",
	&"paint_glow", &"paint_lining",
	&"sun_angular_diameter_deg", &"sun_edge_softness",
	&"sun_aureole_strength", &"sun_aureole_width_deg",
	&"sun_glare_strength", &"sun_glare_width_deg",
]

@export var paint_map: Texture2D
@export_range(0.0, 1.0, 0.01) var paint_amount := 1.0
## Optical depth where the map is white: high layer, low layer.
@export var paint_depth := Vector2(0.8, 4.0)
## Drift: degrees each layer turns per cloud-clock hour (high, low). The clock
## runs at SkyDriver.cloud_clock_rate.
@export var paint_turn_deg_h := Vector2(25.0, 70.0)
@export_range(0.0, 4.0, 0.01) var paint_sun := 1.0
@export_range(0.0, 4.0, 0.01) var paint_ambient := 1.0
@export_range(0.0, 1.0, 0.01) var paint_ambient_saturation := 0.5
@export_range(0.0, 2.0, 0.01) var paint_shade := 0.35
@export_range(0.1, 30.0, 0.1) var paint_haze_deg := 3.0
@export_range(0.0, 1.0, 0.01) var paint_veil := 0.0
@export_range(1.0, 90.0, 0.5) var paint_veil_deg := 20.0
@export var paint_veil_tint := Vector3.ONE
## The sun under this sky: its glow through cloud, the lit cloud edges round
## it, its size (degrees), and the glare round the disc.
@export_range(0.0, 10.0, 0.01) var paint_glow := 1.2
@export_range(0.0, 10.0, 0.01) var paint_lining := 2.2
@export_range(0.1, 5.0, 0.01) var sun_angular_diameter_deg := 3.0
@export_range(0.0, 1.0, 0.01) var sun_edge_softness := 0.5
@export_range(0.0, 50.0, 0.01) var sun_aureole_strength := 0.9
@export_range(0.1, 20.0, 0.05) var sun_aureole_width_deg := 2.2
@export_range(0.0, 10.0, 0.001) var sun_glare_strength := 0.12
@export_range(0.5, 60.0, 0.1) var sun_glare_width_deg := 10.0
## Cloud shadows on the ground: what the low layer lets through, seen from
## above (tools/sky/paint_sky.py --shadow), cast through the sun's or moon's
## own light. Null = none. Needs the patched engine (docs/systems/sky.md).
@export var shadow_map: Texture2D
## Height of the plane the shadows are cast from and half the map's width (m):
## must match the tool's. Lower = smaller, slower patches.
@export var shadow_height := 150.0
@export var shadow_half_size := 900.0
## Multiplies the mood's 3D cloud cover while this painting shows. 0 = no 3D
## clouds at all (and none of their cost).
@export_range(0.0, 2.0, 0.01) var volumetric_cover := 0.0
