class_name ReadableStage
extends Node3D
## The 3D book or note a ReadableView shows: set `readable` before it
## enters the tree. Built from the page-curl proof of concept of
## 2026-12-09. It lives in the reader's own World3D (a SubViewport with
## own_world_3d), with its own camera, light and environment
## (readable_stage.tscn), so it never touches the game's world or camera.
##
## A book is the open_book.glb body (modelled by tools/book/make_book.py)
## dressed with the leather and page-edge shaders, with three curled
## pages on top: the left page, the right page, and the one being turned.
## Page text is laid out live in SubViewports (EB Garamond: justified,
## indented, drop caps, chapter heads, running heads, folios) and used as
## the pages' textures, so any book's text goes on the same mesh. A note
## is one sheet of paper on a desk, written in Caveat.
##
## turn(true) / turn(false) turn a book's page; the caller owns input.

const PAGE := Vector2(0.2, 0.28)
const TURN_TIME := 0.9
## How far a lying page floats off the page block under it.
const REST_LIFT := 0.0015
## The turning leaf rides this much above the static page it lies on at
## either end of a turn, so the two never fight for depth: a fraction of a
## pixel of parallax from the camera, and gone into the shadow bias.
const COVER_LIFT := 0.0003
## Extra clearance the turning leaf gets mid-turn; none at either end.
const TURN_LIFT := 0.0025
const NOTE_SIZE := Vector2(0.2, 0.26)

## What to show. Set before _ready.
@export var readable: ReadableDefinition

var _turner: MeshInstance3D
var _left: MeshInstance3D
var _right: MeshInstance3D
var _spread := 0
var _tween: Tween


func _ready() -> void:
	if readable == null:
		return
	if readable.format == "note":
		_build_note()
		return
	_build_book()
	_left = _page(-1)
	_right = _page(1)
	_turner = _page(1)
	_param(_turner, "rest_lift", REST_LIFT + COVER_LIFT)
	_param(_turner, "turn_lift", TURN_LIFT)
	_show_spread()


func is_book() -> bool:
	return readable != null and readable.format == "book"


## Whether a page can be turned that way from the spread now showing.
func can_turn(forward: bool) -> bool:
	if not is_book():
		return false
	return _spread * 2 + 1 < readable.pages.size() if forward else _spread > 0


## The book body modelled in Blender (tools/book/make_book.py), dressed
## with the leather and page-edge shaders.
const BLOCK_H := 0.012  # make_book.py GUTTER_H: a block at full thickness
var _blocks := {}

func _build_book() -> void:
	var book := preload("res://assets/props/book/open_book.glb").instantiate()
	add_child(book)
	var leather := ShaderMaterial.new()
	leather.shader = preload("res://ui/readable/book_leather.gdshader")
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
	edges.shader = preload("res://ui/readable/book_page_block.gdshader")
	for mi in book.find_children("*", "MeshInstance3D", true, false):
		if mi.name.begins_with("Cover"):
			mi.material_override = leather
		else:
			mi.material_override = edges
			_blocks[-1 if mi.name.begins_with("PagesLeft") else 1] = mi


## How thick each page block is: the left one holds the pages already read.
func _block_height(side: int, spread: int) -> float:
	var done := clampf(float(spread * 2) / maxf(readable.pages.size(), 1.0), 0.0, 1.0)
	var f := done if side < 0 else 1.0 - done
	return BLOCK_H * lerpf(0.25, 1.0, f)


func _fit_blocks() -> void:
	_set_heights(_block_height(-1, _spread), _block_height(1, _spread))


## Sets both page blocks, and the static pages lying on them, to these heights.
func _set_heights(left: float, right: float) -> void:
	for side in _blocks:
		_blocks[side].scale.y = (left if side < 0 else right) / BLOCK_H
	_gutter(_left, left, left)
	_gutter(_right, right, right)


func _gutter(mi: MeshInstance3D, start: float, end: float) -> void:
	_param(mi, "gutter_height", start)
	_param(mi, "gutter_height_end", end)


func _param(mi: MeshInstance3D, param: String, value: Variant) -> void:
	(mi.material_override as ShaderMaterial).set_shader_parameter(param, value)


func _page(side: int) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = PAGE
	mesh.subdivide_width = 96
	mesh.subdivide_depth = 32
	mesh.center_offset = Vector3(PAGE.x * 0.5, 0, 0)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://ui/readable/page_curl.gdshader")
	mat.set_shader_parameter("page_size", PAGE)
	mat.set_shader_parameter("rest_lift", REST_LIFT)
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
	l.justification_flags = TextServer.JUSTIFICATION_KASHIDA \
			| TextServer.JUSTIFICATION_WORD_BOUND | TextServer.JUSTIFICATION_SKIP_LAST_LINE
	return l


func _spaced(text: String) -> String:
	return " ".join(text.to_upper().split(""))


## Builds the BBCode for one page body: justified text, indented
## paragraphs, and a drop cap on a chapter's first paragraph.
func _body_bbcode(page: ReadablePage) -> String:
	var paras: PackedStringArray = page.body.split("\n\n")
	var opens_chapter := not page.chapter.is_empty()
	var out := ""
	for i in paras.size():
		var t: String = paras[i]
		if i == 0 and opens_chapter and not t.is_empty():
			t = "[dropcap font_size=62 color=#3a1a0c margins=0,4,8,0]%s[/dropcap]%s" % [t[0], t.substr(1)]
		elif not (i == 0 and (page.cont or opens_chapter)):
			t = " " + t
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
	l.text = readable.text
	vp.add_child(l)
	add_child(vp)
	return vp.get_texture()


## Page textures already laid out, by page index. A page is laid out once
## and its SubViewport kept, so turning back and forth makes nothing new.
var _textures := {}

func _text_texture(index: int) -> Texture2D:
	if _textures.has(index):
		return _textures[index]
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
	if index >= 0 and index < readable.pages.size():
		var page: ReadablePage = readable.pages[index]
		var verso := index % 2 == 1  # left-hand page: the gutter is on its right
		var left := MARGIN_INNER if not verso else MARGIN_OUTER
		var w := LAYOUT.x - MARGIN_INNER - MARGIN_OUTER
		var top := MARGIN_TOP
		if not page.chapter.is_empty():
			# Chapter openings sink a third down the page and drop the head.
			var head := _label(Rect2(left, 120, w, 90), 14)
			head.text = "[center]%s[/center]\n[center][font_size=24][i]%s[/i][/font_size][/center]\n[center][font_size=12]— ✦ —[/font_size][/center]" % [_spaced("Chapter " + page.chapter), page.head]
			vp.add_child(head)
			top = 228.0
		else:
			var running := _label(Rect2(left, 30, w, 20), 11)
			running.text = "[center]%s[/center]" % _spaced(readable.title if verso else page.head)
			vp.add_child(running)
		var body := _label(Rect2(left, top, w, LAYOUT.y - top - MARGIN_BOTTOM), BODY_SIZE)
		body.text = _body_bbcode(page)
		vp.add_child(body)
		var folio := _label(Rect2(left, LAYOUT.y - 48, w, 20), 13)
		folio.text = "[center]%d[/center]" % (index + 1)
		vp.add_child(folio)
	add_child(vp)
	_textures[index] = vp.get_texture()
	return _textures[index]


func _set_tex(mi: MeshInstance3D, param: String, index: int) -> void:
	(mi.material_override as ShaderMaterial).set_shader_parameter(param, _text_texture(index))


## Spread n shows page 2n on the left and 2n+1 on the right. Leaf n
## carries pages 2n and 2n+1; a page's wrinkle seed is its leaf's index.
func _show_spread() -> void:
	_set_tex(_left, "back_tex", _spread * 2 - 1)
	_set_tex(_right, "front_tex", _spread * 2)
	_param(_left, "seed", float(_spread - 1))
	_param(_right, "seed", float(_spread))
	_param(_left, "turning", false)
	_param(_right, "turning", false)
	_turner.visible = false
	_fit_blocks()
	_warm_textures()


## Lays out every page a turn from this spread can show, so each has been
## rendered before the turn puts it on screen.
func _warm_textures() -> void:
	var first := _spread * 2 - (3 if can_turn(false) else 1)
	var last := _spread * 2 + (2 if can_turn(true) else 0)
	for i in range(first, last + 1):
		_text_texture(i)


## Turns leaf a over: progress 0 lies on the right (spread a), 1 on the
## left (spread a + 1). Going back runs the same turn from 1 to 0. At
## either end every page and block is exactly as the spread there shows it.
func turn(forward: bool) -> void:
	if not can_turn(forward) or (_tween and _tween.is_running()):
		return
	if not forward:
		_spread -= 1
	var a := _spread
	_set_tex(_turner, "front_tex", a * 2)
	_set_tex(_turner, "back_tex", a * 2 + 1)
	_param(_turner, "seed", float(a))
	_param(_turner, "backward", not forward)
	_gutter(_turner, _block_height(1, a), _block_height(-1, a + 1))
	# The page under the leaf, uncovered as it rises.
	if forward:
		_set_tex(_right, "front_tex", a * 2 + 2)
		_param(_right, "seed", float(a + 1))
	else:
		_set_tex(_left, "back_tex", a * 2 - 1)
		_param(_left, "seed", float(a - 1))
	for mi: MeshInstance3D in [_left, _right]:
		_param(mi, "turning", true)
		_param(mi, "leaf_seed", float(a))
	var from := 0.0 if forward else 1.0
	_turn_frame(a, from)
	_turner.visible = true
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_method(func(v: float) -> void: _turn_frame(a, v), from, 1.0 - from, TURN_TIME)
	_tween.tween_callback(func() -> void:
		if forward: _spread += 1
		_show_spread())


## Leaf a at turn progress p, and the blocks it moves between: each block
## thins or thickens with the turn, so it already has the next spread's
## height when the leaf lands.
func _turn_frame(a: int, p: float) -> void:
	_param(_turner, "progress", p)
	_param(_left, "turn_progress", p)
	_param(_right, "turn_progress", p)
	_set_heights(lerpf(_block_height(-1, a), _block_height(-1, a + 1), p),
		lerpf(_block_height(1, a), _block_height(1, a + 1), p))
