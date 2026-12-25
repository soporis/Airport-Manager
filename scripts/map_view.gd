class_name MapView
extends Control
## Carte des lignes : aéroports reliés en chaîne, sélection au toucher.

signal selected(id: String)

var selected_id := "lyon"
var _t := 0.0
var _font: Font
var _islands: Array = []


func _ready() -> void:
	_font = ThemeDB.fallback_font
	Game.changed.connect(queue_redraw)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in 26:
		_islands.append([Vector2(rng.randf(), rng.randf()), rng.randf_range(0.04, 0.11)])


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_t += delta
		queue_redraw()


func _pos(id: String) -> Vector2:
	var m: Vector2 = GameData.airport_def(id)["map"]
	return Vector2(24 + m.x * (size.x - 48), 24 + m.y * (size.y - 48))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var best := ""
		var best_d := 60.0
		for a in GameData.AIRPORTS:
			var d := _pos(a["id"]).distance_to(event.position)
			if d < best_d:
				best_d = d
				best = a["id"]
		if best != "":
			selected_id = best
			selected.emit(best)
			queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("bfe6ef"))
	# Îlots décoratifs
	for isl in _islands:
		var c := Vector2(isl[0].x * size.x, isl[0].y * size.y)
		var r: float = isl[1] * size.x
		draw_circle(c, r, Color("d9efd2"))
		draw_circle(c + Vector2(r * 0.4, r * 0.2), r * 0.7, Color("cbe8c3"))
	# Lignes
	for i in range(1, GameData.AIRPORTS.size()):
		var a: Vector2 = _pos(GameData.AIRPORTS[i - 1]["id"])
		var b: Vector2 = _pos(GameData.AIRPORTS[i]["id"])
		var open := Game.is_open(GameData.AIRPORTS[i]["id"])
		_arc(a, b, Color("1fb5a8") if open else Color(0.2, 0.3, 0.4, 0.45), open)
	# Aéroports
	for a in GameData.AIRPORTS:
		var id: String = a["id"]
		var p := _pos(id)
		var open := Game.is_open(id)
		var cur := id == Game.current_airport
		if id == selected_id:
			draw_circle(p, 34 + sin(_t * 4.0) * 3.0, Color(1, 0.48, 0.35, 0.35))
		draw_circle(p, 26, Color.WHITE)
		draw_circle(p, 21, Color("1fb5a8") if open else Color("9aa6b8"))
		if cur:
			draw_circle(p, 9, Color("ffd27d"))
		elif not open:
			draw_arc(p + Vector2(0, -4), 6, PI, TAU, 12, Color.WHITE, 3)
			draw_rect(Rect2(p.x - 8, p.y - 3, 16, 12), Color.WHITE)
		_text(p + Vector2(0, 48), a["name"], 22, Color("2d3a4a"))
		if not open:
			_text(p + Vector2(0, 72), GameData.fmt(a["open_cost"]), 18, Color("b4691f"))
		elif cur:
			_text(p + Vector2(0, 72), "ICI", 18, Color("1fb5a8"))


func _text(p: Vector2, s: String, fs: int, c: Color) -> void:
	var sz := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var r := Rect2(p.x - sz.x * 0.5 - 8, p.y - fs, sz.x + 16, fs + 8)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.85)
	sb.set_corner_radius_all(8)
	draw_style_box(sb, r)
	draw_string(_font, Vector2(p.x - sz.x * 0.5, p.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _arc(a: Vector2, b: Vector2, c: Color, animate: bool) -> void:
	var mid := (a + b) * 0.5 + (b - a).orthogonal().normalized() * a.distance_to(b) * 0.18
	var pts := PackedVector2Array()
	for i in 41:
		var t := i / 40.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	var offset := int(_t * 8.0) % 2 if animate else 0
	for i in range(offset, pts.size() - 1, 2):
		draw_line(pts[i], pts[i + 1], c, 4.0, true)
