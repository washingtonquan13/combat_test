extends Node3D
## Page-curl proof of concept (2026-12-09). Open tools/book/book_demo.tscn
## and run it (F6). Space / click turns the page; R turns it back.
## Page text is laid out live in SubViewports and used as page textures,
## so any book's text can go on the same mesh.

const PAGE := Vector2(0.2, 0.28)
const TURN_TIME := 0.9

const BOOK_TITLE := "A Survey of the Lower Pits"
## One entry per printed page. "chapter" opens a chapter on that page;
## "head" is the running head for the chapter the page belongs to. Body
## paragraphs are split on blank lines; "cont" means the first paragraph
## continues from the page before (no indent).
const PAGES := [
	{"chapter": "I", "head": "On the Quarry Goblins", "body": "The clans of the lower pits keep no written law. What they keep instead is a tally of debts, scratched into the cut stone where the water runs, so that the walls of every working shaft are thick with small marks that no outsider has yet learned to read.\n\nA debt may be anything: a meal shared in a bad winter, a lamp lent and not returned, a son pulled out of a flooded gallery. Each is cut as a single notch, and each notch belongs to a family rather than to a goblin, so that a debt outlives the one who made it."},
	{"head": "On the Quarry Goblins", "cont": true, "body": "by a generation or more. Children are taught the family marks before they are taught to speak them aloud.\n\nEvery winter the tally is read. The eldest of each clan walks the shafts with a lamp and a chisel, crossing out what has been paid and cutting anew what has been incurred. The reading takes many days, and during it no goblin may work stone or strike a bargain.\n\nThose who owe too much are given to the deep shafts. Those owed too much are feared, which the clans hold to be the worse fate. [i]A wise goblin keeps level,[/i] runs the saying, and it is the nearest thing they have to a creed."},
	{"head": "On the Quarry Goblins", "cont": true, "body": "I was shown the tally only once, and then by accident. My guide, a stooped slate-cutter named Brask, led me down a gallery he believed abandoned, and we found ourselves in a chamber whose every face was notched from floor to roof.\n\nHe would not tell me whose marks they were. He said only that the family had died owing, and that no one now living could cross them out, and that the chamber would stay as it was until the quarry itself fell in.\n\nWe left it quickly. On the climb back he did not speak, and that evening he would not take the coin I owed him for the day."},
	{"head": "On the Quarry Goblins", "cont": false, "body": "It was some weeks before I understood why. To accept payment from me, a stranger with no family mark, would have been to strike a bargain that could never be cut into stone, and so could never be settled.\n\nThe clans are not unfriendly to travellers. They trade freely at the quarry rim, and a stranger may eat at any fire that is offered. But nothing given below the rim can be repaid, and a careful traveller learns to give nothing there, and to accept nothing either.\n\nOf their fires I shall have more to say."},
	{"chapter": "II", "head": "Of Fire", "body": "They do not fear fire as beasts do. They fear smoke, which they say carries the names of the dead up and out of the quarry, where no one will remember them.\n\nSo their fires burn low and hot, banked with slate, and fed only with dry heartwood that the cutters gather from the old pit-props. A goblin hearth gives off almost no smoke at all, and a well-kept one will burn through the night with no more than a shimmer above it."},
	{"head": "Of Fire", "cont": true, "body": "When a goblin dies, the clan builds a fire of green wood on the quarry floor and lays the body beside it, never upon it, so that the smoke may take the name and leave the bones.\n\nThis is the only time they willingly make smoke, and they do it at night, so that the column cannot be seen from the rim. A traveller who sees black smoke over the quarry by day should know that someone there is being forgotten on purpose.\n\nI saw such a smoke once, in my second autumn among them. I did not ask whose it was, and no one offered to tell me."},
]

var _turner: MeshInstance3D
var _left: MeshInstance3D
var _right: MeshInstance3D
var _spread := 0
var _tween: Tween


## Which readable to show: a bound "book", or a loose handwritten "note".
@export_enum("book", "note") var format := "book"

const NOTE_SIZE := Vector2(0.2, 0.26)
const NOTE_TEXT := "[right]Third night of thaw[/right]

Mara,

Don't wait at the rim for me. The cutters have closed the east gallery and Brask says nobody climbs out that way till the tally's read. I've food enough, and lamp oil, and the goblins here are decent if you take nothing from them. Mind that. [i]Take nothing.[/i]

If I'm not back by the first market, sell the mule and go down to your sister's. Don't come looking. I mean it.

[right]Your loving brother,
Tam[/right]"


func _ready() -> void:
	if format == "note":
		_build_note()
		return
	_build_book()
	_left = _page(-1)
	_right = _page(1)
	_turner = _page(1)
	_show_spread()


## The book body modelled in Blender (tools/book/make_book.py), dressed
## with the leather and page-edge shaders.
const BLOCK_H := 0.012  # make_book.py GUTTER_H: a block at full thickness
var _blocks := {}

func _build_book() -> void:
	var book := preload("res://assets/props/book/open_book.glb").instantiate()
	add_child(book)
	var leather := ShaderMaterial.new()
	leather.shader = preload("res://tools/book/book_leather.gdshader")
	var grain := NoiseTexture2D.new()
	grain.noise = FastNoiseLite.new()
	grain.noise.frequency = 0.08
	grain.seamless = true
	grain.as_normal_map = true
	grain.bump_strength = 6.0
	leather.set_shader_parameter("grain", grain)
	var mottle := NoiseTexture2D.new()
	mottle.noise = FastNoiseLite.new()
	mottle.noise.frequency = 0.01
	mottle.seamless = true
	leather.set_shader_parameter("mottle", mottle)
	var edges := ShaderMaterial.new()
	edges.shader = preload("res://tools/book/book_page_block.gdshader")
	for mi in book.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("Cover"):
			mi.material_override = leather
		else:
			mi.material_override = edges
			_blocks[-1 if mi.name.begins_with("PagesLeft") else 1] = mi


## How thick each page block is: the left one holds the pages already read.
func _block_height(side: int, spread: int) -> float:
	var done := clampf(float(spread * 2) / maxf(PAGES.size(), 1.0), 0.0, 1.0)
	var f := done if side < 0 else 1.0 - done
	return BLOCK_H * lerpf(0.25, 1.0, f)


func _fit_blocks() -> void:
	for side in _blocks:
		var h := _block_height(side, _spread)
		_blocks[side].scale.y = h / BLOCK_H
	_gutter(_left, _block_height(-1, _spread), _block_height(-1, _spread))
	_gutter(_right, _block_height(1, _spread), _block_height(1, _spread))


func _gutter(mi: MeshInstance3D, start: float, end: float) -> void:
	var mat := mi.material_override as ShaderMaterial
	mat.set_shader_parameter("gutter_height", start)
	mat.set_shader_parameter("gutter_height_end", end)


func _page(side: int) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = PAGE
	mesh.subdivide_width = 48
	mesh.subdivide_depth = 8
	mesh.center_offset = Vector3(PAGE.x * 0.5, 0, 0)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://tools/book/page_curl.gdshader")
	mat.set_shader_parameter("page_size", PAGE)
	mat.set_shader_parameter("bend", 0.0 if side < 0 else 1.6)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	if side < 0:
		# Left page: a page already turned all the way, showing its back.
		mat.set_shader_parameter("progress", 1.0)
	add_child(mi)
	return mi


## Page layout, in layout pixels on a 512x716 page.
const LAYOUT := Vector2(512, 716)
const MARGIN_TOP := 58.0
const MARGIN_BOTTOM := 70.0
const MARGIN_OUTER := 52.0
const MARGIN_INNER := 66.0  # wider at the gutter, as books are bound
const INK := Color(0.13, 0.09, 0.06)
const BODY_SIZE := 19
var _fonts := {}


## EB Garamond (SIL OFL, licence beside the font). A variable font: the
## bold is the same file at a heavier weight.
func _font(style: String) -> Font:
	if not _fonts.has(style):
		var base: FontFile = load("res://assets/fonts/eb_garamond/EBGaramond-Italic.ttf"
			if style == "italic" else "res://assets/fonts/eb_garamond/EBGaramond.ttf")
		var f := FontVariation.new()
		f.base_font = base
		f.variation_opentype = {"wght": 600 if style == "bold" else 400}
		_fonts[style] = f
	return _fonts[style]


func _label(rect: Rect2, size: int) -> RichTextLabel:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.scroll_active = false
	l.position = rect.position
	l.size = rect.size
	l.add_theme_color_override("default_color", INK)
	l.add_theme_font_override("normal_font", _font("regular"))
	l.add_theme_font_override("italics_font", _font("italic"))
	l.add_theme_font_override("bold_font", _font("bold"))
	for k in ["normal_font_size", "italics_font_size", "bold_font_size"]:
		l.add_theme_font_size_override(k, size)
	l.add_theme_constant_override("line_separation", 3)
	# Justify every line but a paragraph's last, even one-line paragraphs.
	l.justification_flags = TextServer.JUSTIFICATION_KASHIDA 		| TextServer.JUSTIFICATION_WORD_BOUND | TextServer.JUSTIFICATION_SKIP_LAST_LINE
	return l


func _spaced(text: String) -> String:
	return " ".join(text.to_upper().split(""))


## Builds the BBCode for one page body: justified text, indented
## paragraphs, and a drop cap on a chapter's first paragraph.
func _body_bbcode(page: Dictionary) -> String:
	var paras: PackedStringArray = page.body.split("\n\n")
	var out := ""
	for i in paras.size():
		var t: String = paras[i]
		if i == 0 and page.has("chapter"):
			t = "[dropcap font_size=62 color=#3a1a0c margins=0,4,8,0]%s[/dropcap]%s" % [t[0], t.substr(1)]
		elif not (i == 0 and (page.get("cont", false) or page.has("chapter"))):
			t = "\u2003" + t
		out += "[p align=fill]%s[/p]" % t
	return out


## A loose sheet lying on the desk: one handwritten page, nothing to turn.
func _build_note() -> void:
	var mesh := PlaneMesh.new()
	mesh.size = NOTE_SIZE
	mesh.subdivide_width = 24
	mesh.subdivide_depth = 24
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _note_texture()
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.rotation.y = deg_to_rad(-2.0)  # set down by hand, not squared up
	add_child(mi)
	var desk := MeshInstance3D.new()
	var dm := PlaneMesh.new()
	dm.size = Vector2(1, 1)
	desk.mesh = dm
	desk.position.y = -0.001
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.2, 0.12, 0.07)
	wood.roughness = 0.7
	desk.material_override = wood
	add_child(desk)


func _note_texture() -> Texture2D:
	var size := Vector2(512, 666)
	var vp := SubViewport.new()
	vp.size = Vector2i(size * 2)
	vp.size_2d_override = Vector2i(size)
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var bg := ColorRect.new()
	bg.color = Color(0.9, 0.85, 0.73)
	bg.size = size
	vp.add_child(bg)
	var hand := FontVariation.new()
	hand.base_font = load("res://assets/fonts/caveat/Caveat.ttf")
	hand.variation_opentype = {"wght": 450}
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.scroll_active = false
	l.position = Vector2(44, 40)
	l.size = size - Vector2(88, 80)
	# Iron-gall ink: brown-black, not the printed page's ink.
	l.add_theme_color_override("default_color", Color(0.17, 0.12, 0.14))
	for k in ["normal_font", "italics_font", "bold_font"]:
		l.add_theme_font_override(k, hand)
	for k in ["normal_font_size", "italics_font_size", "bold_font_size"]:
		l.add_theme_font_size_override(k, 27)
	l.add_theme_constant_override("line_separation", -2)
	l.text = NOTE_TEXT
	vp.add_child(l)
	add_child(vp)
	return vp.get_texture()


func _text_texture(index: int) -> Texture2D:
	var vp := SubViewport.new()
	# Laid out at 512x716, rendered at 2x so the text stays sharp full-screen.
	vp.size = Vector2i(LAYOUT * 2)
	vp.size_2d_override = Vector2i(LAYOUT)
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var bg := ColorRect.new()
	bg.color = Color(0.93, 0.88, 0.76)
	bg.size = LAYOUT
	vp.add_child(bg)
	if index >= 0 and index < PAGES.size():
		var page: Dictionary = PAGES[index]
		var verso := index % 2 == 1  # left-hand page: the gutter is on its right
		var left := MARGIN_INNER if not verso else MARGIN_OUTER
		var w := LAYOUT.x - MARGIN_INNER - MARGIN_OUTER
		var top := MARGIN_TOP
		if page.has("chapter"):
			# Chapter openings sink a third down the page and drop the head.
			var head := _label(Rect2(left, 120, w, 90), 14)
			head.text = "[center]%s[/center]\n[center][font_size=24][i]%s[/i][/font_size][/center]\n[center][font_size=12]— ✦ —[/font_size][/center]" % [_spaced("Chapter " + page.chapter), page.head]
			vp.add_child(head)
			top = 228.0
		else:
			var running := _label(Rect2(left, 30, w, 20), 11)
			running.text = "[center]%s[/center]" % _spaced(BOOK_TITLE if verso else page.head)
			vp.add_child(running)
		var body := _label(Rect2(left, top, w, LAYOUT.y - top - MARGIN_BOTTOM), BODY_SIZE)
		body.text = _body_bbcode(page)
		vp.add_child(body)
		var folio := _label(Rect2(left, LAYOUT.y - 48, w, 20), 13)
		folio.text = "[center]%d[/center]" % (index + 1)
		vp.add_child(folio)
	add_child(vp)
	return vp.get_texture()


func _set_tex(mi: MeshInstance3D, param: String, index: int) -> void:
	(mi.material_override as ShaderMaterial).set_shader_parameter(param, _text_texture(index))


## Spread n shows page 2n on the left and 2n+1 on the right.
func _show_spread() -> void:
	_set_tex(_left, "back_tex", _spread * 2 - 1)
	_set_tex(_right, "front_tex", _spread * 2)
	_turner.visible = false
	_fit_blocks()


func turn(forward: bool) -> void:
	if format == "note": return
	if _tween and _tween.is_running():
		return
	var mat := _turner.material_override as ShaderMaterial
	if forward:
		if _spread * 2 + 1 >= PAGES.size(): return
		_set_tex(_turner, "front_tex", _spread * 2)
		_set_tex(_turner, "back_tex", _spread * 2 + 1)
		_set_tex(_right, "front_tex", _spread * 2 + 2)
		mat.set_shader_parameter("progress", 0.0)
	else:
		if _spread == 0: return
		_spread -= 1
		_set_tex(_turner, "front_tex", _spread * 2)
		_set_tex(_turner, "back_tex", _spread * 2 + 1)
		_set_tex(_left, "back_tex", _spread * 2 - 1)
		mat.set_shader_parameter("progress", 1.0)
	_turner.visible = true
	var from := _spread if forward else _spread + 1
	_gutter(_turner, _block_height(1, from), _block_height(-1, from + (1 if forward else 0)))
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(func(v: float) -> void: mat.set_shader_parameter("progress", v),
		0.0 if forward else 1.0, 1.0 if forward else 0.0, TURN_TIME)
	_tween.tween_callback(func() -> void:
		if forward: _spread += 1
		_show_spread())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE: turn(true)
		elif event.keycode == KEY_R: turn(false)
	elif event is InputEventMouseButton and event.pressed:
		turn(event.button_index == MOUSE_BUTTON_LEFT)
