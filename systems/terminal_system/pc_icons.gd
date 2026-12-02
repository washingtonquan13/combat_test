class_name PcIcons
extends RefCounted
## The 32 x 32 pictures DesktopOs draws for folders, files, the recycling
## and Mothlight, built pixel by pixel in the desktop's palette (nothing is
## loaded). Each is made once and shared: the desktop icons draw them and
## FolderWindow's list shows them.

enum Picture { FOLDER, FILE, RECYCLING, MOTHLIGHT }

const PAPER := Color(0.95, 0.94, 0.88)
const MANILA := Color(0.9, 0.74, 0.36)
const MANILA_DARK := Color(0.72, 0.55, 0.22)
const BIN := Color(0.42, 0.6, 0.5)
const BIN_DARK := Color(0.22, 0.38, 0.32)
const NIGHT := Color(0.08, 0.1, 0.16)

static var _made := {}


static func get_picture(picture: Picture) -> Texture2D:
	if not _made.has(picture):
		var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
		match picture:
			Picture.FOLDER:
				_folder(image)
			Picture.FILE:
				_file(image)
			Picture.RECYCLING:
				_recycling(image)
			Picture.MOTHLIGHT:
				_mothlight(image)
		_made[picture] = ImageTexture.create_from_image(image)
	return _made[picture]


## A box drawn with a one-pixel ink edge.
static func _box(image: Image, r: Rect2i, fill: Color) -> void:
	image.fill_rect(r, DesktopOs.INK)
	image.fill_rect(r.grow(-1), fill)


static func _folder(image: Image) -> void:
	# The tab, then the back, then the front flap a shade lighter.
	_box(image, Rect2i(2, 6, 12, 5), MANILA_DARK)
	_box(image, Rect2i(2, 9, 28, 19), MANILA_DARK)
	_box(image, Rect2i(2, 12, 28, 16), MANILA)
	image.fill_rect(Rect2i(3, 13, 26, 1), Color(0.98, 0.88, 0.58))


static func _file(image: Image) -> void:
	_box(image, Rect2i(6, 2, 20, 28), PAPER)
	# The turned-down corner.
	for i in 6:
		image.fill_rect(Rect2i(20 + i, 2, 1, 6 - i), Color(0, 0, 0, 0))
		image.set_pixel(20 + i, 7 - i, DesktopOs.INK)
	image.fill_rect(Rect2i(20, 7, 6, 1), DesktopOs.INK)
	image.fill_rect(Rect2i(20, 2, 1, 6), DesktopOs.INK)
	# Lines of text.
	for row in 6:
		var width := 14 if row % 3 != 2 else 9
		image.fill_rect(Rect2i(9, 11 + row * 3, width, 1), Color(0.45, 0.45, 0.43))


static func _recycling(image: Image) -> void:
	# A slatted bin with a lid, a crumpled sheet showing over the rim.
	_box(image, Rect2i(9, 2, 13, 9), PAPER)
	image.fill_rect(Rect2i(12, 4, 6, 1), Color(0.45, 0.45, 0.43))
	image.fill_rect(Rect2i(11, 7, 8, 1), Color(0.45, 0.45, 0.43))
	_box(image, Rect2i(5, 8, 22, 4), BIN_DARK)
	_box(image, Rect2i(7, 11, 18, 19), BIN)
	for slat in 4:
		image.fill_rect(Rect2i(10 + slat * 4, 13, 1, 15), BIN_DARK)
	# Two arrows chasing round the front, the sign for things kept to use again.
	var mark := Color(0.94, 0.94, 0.9)
	for p: Vector2i in [Vector2i(13, 17), Vector2i(14, 16), Vector2i(15, 16), Vector2i(16, 16),
			Vector2i(17, 17), Vector2i(18, 18), Vector2i(17, 18), Vector2i(19, 18),
			Vector2i(18, 22), Vector2i(17, 23), Vector2i(16, 23), Vector2i(15, 23),
			Vector2i(14, 22), Vector2i(13, 21), Vector2i(12, 21), Vector2i(14, 21)]:
		image.set_pixelv(p, mark)


static func _mothlight(image: Image) -> void:
	# A dark screen with a moth over a lantern's glow.
	_box(image, Rect2i(2, 3, 28, 26), NIGHT)
	for y in range(19, 28):
		for x in range(3, 29):
			var d := Vector2(x - 15.5, y - 27.0).length()
			if d < 9.0:
				image.set_pixel(x, y, NIGHT.lerp(DesktopOs.SUN, 0.55 * (1.0 - d / 9.0)))
	image.fill_rect(Rect2i(14, 22, 4, 5), DesktopOs.SUN)
	image.fill_rect(Rect2i(13, 21, 6, 1), DesktopOs.SUN_RAY)
	var moth := MothlightWindow.moth_rows(0, 0)
	for row in moth.size():
		for col in moth[row].length():
			if moth[row][col] != ".":
				image.set_pixel(8 + col, 7 + row, MothlightWindow.MOTH_COLOURS[0] if moth[row][col] == "#" else PAPER)
