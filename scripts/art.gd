class_name Art
extends RefCounted
## Style visuel du jeu (« Relief doux ») : images de l'atlas, sols en mosaïque, police,
## boîtes arrondies et couleurs de chaque aéroport. Les images viennent de tools/art/gen_art.js.

const ATLAS: Texture2D = preload("res://assets/atlas.png")
const FONT_BASE: FontFile = preload("res://assets/fonts/nunito-latin-700-normal.woff2")
const FONT_BOLD_BASE: FontFile = preload("res://assets/fonts/nunito-latin-800-normal.woff2")
const SOL_SCALE := 1.0 / 3.0  # les sols sont dessinés 3 fois plus grands que dans le jeu
const SOLS := {
	"lyon": preload("res://assets/sols/lyon.png"), "lisbonne": preload("res://assets/sols/lisbonne.png"),
	"marrakech": preload("res://assets/sols/marrakech.png"), "montreal": preload("res://assets/sols/montreal.png"),
	"seoul": preload("res://assets/sols/seoul.png"), "sydney": preload("res://assets/sols/sydney.png"),
	"bois": preload("res://assets/sols/bois.png"), "moquette": preload("res://assets/sols/moquette.png"),
	"sable": preload("res://assets/sols/sable.png"), "mousse": preload("res://assets/sols/mousse.png"),
	"dalle": preload("res://assets/sols/dalle.png"), "herbe": preload("res://assets/sols/herbe.png"),
	"trottoir": preload("res://assets/sols/trottoir.png"), "beton": preload("res://assets/sols/beton.png"),
}

## Ambiance de chaque aéroport : murs, moquette et sièges de la salle d'embarquement, arbres.
const THEMES := {
	"lyon": {"mur": Color("f0c6a4"), "moquette": Color("7fa88f"), "siege": Color("f59b52"), "arbre": "arbre"},
	"lisbonne": {"mur": Color("a9cbe6"), "moquette": Color("5f8fc4"), "siege": Color("ffd06b"), "arbre": "palmier"},
	"marrakech": {"mur": Color("e9b088"), "moquette": Color("5f8fa8"), "siege": Color("f2a950"), "arbre": "palmier"},
	"montreal": {"mur": Color("d99a8c"), "moquette": Color("7d90a8"), "siege": Color("e8705f"), "arbre": "sapin"},
	"seoul": {"mur": Color("c3b5ea"), "moquette": Color("8478c4"), "siege": Color("8fd8cf"), "arbre": "arbre"},
	"sydney": {"mur": Color("f2cd85"), "moquette": Color("4fa3b5"), "siege": Color("ffb45e"), "arbre": "palmier"},
}

const INK := Color("2d3a4a")
const LABEL_INK := Color("5b4636")
const SHADOW := Color(0.29, 0.2, 0.12, 0.2)

static var _boxes := {}
static var _icons := {}
static var _fonts := {}


static func theme_of(id: String) -> Dictionary:
	return THEMES.get(id, THEMES["lyon"])


## Police du jeu ; la police par défaut du moteur complète les signes absents (flèches…).
static func font(bold := true) -> Font:
	if not _fonts.has(bold):
		var f := FontVariation.new()
		f.base_font = FONT_BOLD_BASE if bold else FONT_BASE
		var fb := FontVariation.new()
		fb.base_font = ThemeDB.fallback_font
		fb.variation_embolden = 0.9
		f.fallbacks = [fb]
		_fonts[bold] = f
	return _fonts[bold]


## Dessine une image de l'atlas, son pivot posé en pos.
static func sprite(cv: CanvasItem, name: String, pos: Vector2, mod := Color.WHITE, scale := 1.0) -> void:
	var s: Array = ArtAtlas.SPRITES[name]
	var src: Rect2 = s[0]
	cv.draw_texture_rect_region(ATLAS, Rect2(pos - s[1] * scale, src.size / float(s[2]) * scale), src, mod)


## Image en trois calques : ombre ou base (_o), partie teintée (_t), détails (_d).
static func tinted(cv: CanvasItem, name: String, pos: Vector2, col: Color, scale := 1.0, alpha := 1.0) -> void:
	for layer in ["_o", "_t", "_d"]:
		if ArtAtlas.SPRITES.has(name + layer):
			sprite(cv, name + layer, pos, Color(col, alpha) if layer == "_t" else Color(1, 1, 1, alpha), scale)


## Icône utilisable dans l'interface (boutons, TextureRect).
static func icon(name: String) -> AtlasTexture:
	if not _icons.has(name):
		var t := AtlasTexture.new()
		t.atlas = ATLAS
		t.region = ArtAtlas.SPRITES[name][0]
		_icons[name] = t
	return _icons[name]


static func box(cv: CanvasItem, r: Rect2, c: Color, radius := 0.0) -> void:
	var key := [c, int(radius)]
	if not _boxes.has(key):
		# Les couleurs animées (transparence) ne doivent pas remplir la mémoire.
		if _boxes.size() > 400:
			_boxes.clear()
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(int(radius))
		_boxes[key] = sb
	cv.draw_style_box(_boxes[key], r)


## Sol en mosaïque (le CanvasItem doit avoir texture_repeat activé).
static func sol(cv: CanvasItem, name: String, r: Rect2, mod := Color.WHITE) -> void:
	cv.draw_set_transform(r.position, 0.0, Vector2(SOL_SCALE, SOL_SCALE))
	cv.draw_texture_rect(SOLS[name], Rect2(Vector2.ZERO, r.size / SOL_SCALE), true, mod)
	cv.draw_set_transform(Vector2.ZERO)


static func text(cv: CanvasItem, pos: Vector2, s: String, fs: int, c: Color, centered := false, outline := Color.TRANSPARENT) -> void:
	var f := font()
	var p := pos
	if centered:
		p -= Vector2(f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, -fs * 0.35)
	if outline.a > 0.0:
		cv.draw_string_outline(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, outline)
	cv.draw_string(f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


static func text_w(s: String, fs: int) -> float:
	return font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x


## Étiquette claire (nom d'une salle ou d'un poste), coin haut-gauche en pos.
static func tag(cv: CanvasItem, pos: Vector2, s: String, fs := 14, alpha := 1.0) -> void:
	var h := fs + 7.0
	box(cv, Rect2(pos, Vector2(text_w(s, fs) + 16.0, h)), Color(1.0, 0.98, 0.95, 0.94 * alpha), h * 0.5)
	text(cv, pos + Vector2(8, h * 0.5 + fs * 0.35), s, fs, Color(LABEL_INK, alpha))


## Panneau coloré en relief, centré en c (portes, arrivées, départs).
static func plate(cv: CanvasItem, c: Vector2, s: String, col: Color, fs := 14) -> void:
	var sz := Vector2(text_w(s, fs) + 18.0, fs + 8.0)
	var r := Rect2(c - sz * 0.5, sz)
	box(cv, Rect2(r.position + Vector2(0, 3), sz), col.darkened(0.3), 7)
	box(cv, r, col, 7)
	text(cv, c, s, fs, Color.WHITE, true)


## Salle avec murs en relief et sol ; door = position de l'ouverture, bas ou côté.
static func room(cv: CanvasItem, r: Rect2, mur: Color, floor_name: String, floor_mod: Color, alpha := 1.0) -> void:
	if alpha >= 1.0:
		box(cv, Rect2(r.position + Vector2(1, 5), r.size + Vector2(5, 4)), SHADOW, 10)
	box(cv, Rect2(r.position, r.size + Vector2(0, 2)), Color(mur.darkened(0.2), alpha), 8)
	box(cv, r, Color(mur, alpha), 8)
	var i := r.grow(-4)
	sol(cv, floor_name, i, Color(floor_mod, alpha))
	cv.draw_rect(Rect2(i.position, Vector2(i.size.x, 6)), Color(0.3, 0.18, 0.09, 0.17 * alpha))
	cv.draw_rect(Rect2(i.position, Vector2(4, i.size.y)), Color(0.3, 0.18, 0.09, 0.10 * alpha))
