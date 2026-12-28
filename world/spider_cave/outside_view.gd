extends MeshInstance3D
## The quarry as seen through the cave's way out, at the game's hour, and the
## daylight that comes in with it. The pictures and the sheet's shape are
## baked (tools/cave/outside_pictures.py, bake_spider_cave.gd).

## The way out this is behind: its outline takes the gap's shape.
@export var opening: ExitOpening
## Lamps standing in for the sky, scaled and tinted by the hour. Their own
## energy and colour are for noon.
@export var daylight: Array[Light3D] = []
## The hour each picture was taken at, in order, and the light in it: the
## picture's average.
@export var hours: PackedFloat32Array = []
@export var light: PackedColorArray = []
@export var noon: int = 4

var _full: Array[Color] = []
var _hour := NAN


func _ready() -> void:
	for lamp in daylight:
		_full.append(lamp.light_color * lamp.light_energy)
	if opening:
		var arrays: Array = mesh.surface_get_arrays(0)
		var to_opening: Transform3D = opening.global_transform.affine_inverse() * global_transform
		opening.take_shape(to_opening * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array), arrays[Mesh.ARRAY_INDEX])
	_show(GameClock.hour())


func _process(_delta: float) -> void:
	# A hundredth of an hour is 1.8 seconds of play.
	if absf(GameClock.hour() - _hour) > 0.01:
		_show(GameClock.hour())


func _show(hour: float) -> void:
	_hour = hour
	var second := hours.bsearch(hour, false) % hours.size()
	var first := posmod(second - 1, hours.size())
	var span := fposmod(hours[second] - hours[first], 24.0)
	var share := fposmod(hour - hours[first], 24.0) / span
	var sheet: ShaderMaterial = mesh.surface_get_material(0)
	sheet.set_shader_parameter(&"first", first)
	sheet.set_shader_parameter(&"second", second)
	sheet.set_shader_parameter(&"share", share)
	var now := light[first].lerp(light[second], share)
	for i in daylight.size():
		var lit := Color(_full[i].r * now.r / light[noon].r, _full[i].g * now.g / light[noon].g, _full[i].b * now.b / light[noon].b)
		var energy := maxf(lit.r, maxf(lit.g, lit.b))
		daylight[i].light_energy = energy
		daylight[i].light_color = Color(lit.r / energy, lit.g / energy, lit.b / energy)
