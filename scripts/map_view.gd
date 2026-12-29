class_name MapView
extends Control
## Carte des lignes : aéroports reliés en chaîne, sélection au toucher.

const CARTE: Texture2D = preload("res://assets/carte.png")

signal selected(id: String)

var selected_id := "lyon"
var _t := 0.0


func _ready() -> void:
	Game.changed.connect(queue_redraw)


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
	# Fond : mer et îles, une par aéroport (l'image suit les mêmes positions que _pos).
	draw_texture_rect(CARTE, Rect2(Vector2.ZERO, size), false)
	# Lignes
	for i in range(1, GameData.AIRPORTS.size()):
		var a: Vector2 = _pos(GameData.AIRPORTS[i - 1]["id"])
		var b: Vector2 = _pos(GameData.AIRPORTS[i]["id"])
		_route_line(a, b, Game.is_open(GameData.AIRPORTS[i]["id"]))
	# Aéroports
	for a in GameData.AIRPORTS:
		var id: String = a["id"]
		var p := _pos(id)
		var open := Game.is_open(id)
		var cur := id == Game.current_airport
		if id == selected_id:
			draw_circle(p, 38 + sin(_t * 4.0) * 3.0, Color(1, 0.48, 0.35, 0.4), true, -1.0, true)
		Art.sprite(self, "repere_ici" if cur else ("repere_ouvert" if open else "repere_ferme"), p, Color.WHITE, 1.08)
		_pill(p + Vector2(0, 50), a["name"], 21, Art.INK, Color.WHITE)
		if not open:
			_pill(p + Vector2(0, 78), GameData.fmt(a["open_cost"]), 17, Color.WHITE, Color("3a4a60"), "ic_piece")
		elif cur:
			_pill(p + Vector2(0, 78), "Vous êtes ici", 15, Color.WHITE, Color("ff7a59"))


func _pill(c: Vector2, s: String, fs: int, col: Color, bg: Color, icon := "") -> void:
	var tw := Art.text_w(s, fs)
	var iw := fs + 6.0 if icon != "" else 0.0
	var sz := Vector2(tw + iw + 20.0, fs + 9.0)
	var r := Rect2(c - sz * 0.5, sz)
	Art.box(self, Rect2(r.position + Vector2(0, 3), sz), Color(0.1, 0.25, 0.35, 0.28), sz.y * 0.5)
	Art.box(self, r, bg, sz.y * 0.5)
	if icon != "":
		Art.sprite(self, icon, Vector2(r.position.x + 10 + fs * 0.5, c.y), Color.WHITE, fs / 24.0)
	Art.text(self, Vector2(r.position.x + 10 + iw, c.y + fs * 0.35), s, fs, col)


func _route_line(a: Vector2, b: Vector2, open: bool) -> void:
	var mid := (a + b) * 0.5 + (b - a).orthogonal().normalized() * a.distance_to(b) * 0.18
	var pts := PackedVector2Array()
	for i in 41:
		var t := i / 40.0
		pts.append(a.lerp(mid, t).lerp(mid.lerp(b, t), t))
	for i in range(0, pts.size() - 1, 2):
		draw_line(pts[i] + Vector2(0, 3), pts[i + 1] + Vector2(0, 3), Color(0.1, 0.25, 0.35, 0.22), 5.0, true)
		draw_line(pts[i], pts[i + 1], Color.WHITE if open else Color(1, 1, 1, 0.65), 5.0, true)
	if open:
		# Un avion fait l'aller sur chaque ligne ouverte.
		var t := fmod(_t * 0.12, 1.0)
		var at := a.lerp(mid, t).lerp(mid.lerp(b, t), t)
		var dir := (mid - a).lerp(b - mid, t)
		draw_set_transform(at, dir.angle() + PI * 0.5)
		Art.sprite(self, "ic_aeroport", Vector2(2, 5), Color(0.1, 0.25, 0.35, 0.3), 1.2)
		Art.sprite(self, "ic_aeroport", Vector2.ZERO, Color("ff7a59"), 1.2)
		draw_set_transform(Vector2.ZERO)
