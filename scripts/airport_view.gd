class_name AirportView
extends Control
## Vue de l'aéroport : simulation des passagers et dessin procédural (aucun asset).
## Parcours : navette → enregistrement → sûreté → (commerce) → salle d'embarquement → avion.

enum P { WALK_QUEUE, QUEUED, TO_DESK, SERVED, TO_SHOP, SHOPPING, TO_SEAT, SEATED, TO_PLANE, BOARDED }
enum PlaneState { ARRIVING, DOCKED, DEPARTING, AWAY }

# Palette de l'aéroport (style propre au jeu).
const C_TARMAC := Color("4f5d70")
const C_TARMAC_LINE := Color("ffd27d")
const C_FLOOR := Color("f6f1e7")
const C_WALL := Color("2d3a4a")
const C_ZONE := Color("e9e1d2")
const C_TEAL := Color("1fb5a8")
const C_CORAL := Color("ff7a59")
const C_SAND := Color("ffd27d")
const C_ROAD := Color("36404d")
const C_GRASS := Color("8fcf9a")
const PAX_COLORS := [Color("ff7a59"), Color("1fb5a8"), Color("6c7ce0"), Color("f2b632"), Color("e05f9a"), Color("4caf6e")]


class Pax:
	var pos: Vector2
	var path: Array = []
	var state: int = 0
	var timer: float = 0.0
	var color: Color
	var shop: String = ""
	var seat: int = -1
	var slot: int = -1


var pax: Array = []
var stations: Dictionary = {}   # "checkin" / "security" -> station dict
var zone_rects: Dictionary = {}  # zone -> Rect2
var zone_slots: Dictionary = {}  # zone -> Array[Pax or null]
var hall_rect := Rect2()
var hall_seats: Array = []       # positions
var hall_occupant: Array = []    # Pax or null
var gate_pos := Vector2()
var entrance := Vector2()
var bus_stop := Vector2()
var terminal_rect := Rect2()
var apron_h := 0.0
var road_y := 0.0

var plane_state: int = PlaneState.ARRIVING
var plane_x := -400.0
var plane_dock_x := 0.0
var plane_y := 0.0
var plane_timer := 0.0
var plane_onboard := 0
var plane_boarding := 0          # passagers en route vers l'avion
var plane_seats := 10
var board_timer := 0.0

var spawn_timer := 0.0
var bus_anim := 0.0
var play_time := 0.0
var texts: Array = []            # {pos, text, t, color}
var _rng := RandomNumberGenerator.new()
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font
	_rng.randomize()
	resized.connect(_layout)
	Game.changed.connect(_on_game_changed)
	Game.airport_changed.connect(reset_sim)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_layout()
	reset_sim()


func reset_sim() -> void:
	pax.clear()
	texts.clear()
	for k in stations:
		stations[k]["queue"] = []
		stations[k]["busy"] = []
	for z in zone_slots:
		zone_slots[z] = [null, null, null, null]
	hall_occupant = []
	_layout()
	plane_state = PlaneState.ARRIVING
	plane_x = -420.0
	plane_onboard = 0
	plane_boarding = 0
	plane_seats = int(Game.val("seats"))
	play_time = 0.0


func _on_game_changed() -> void:
	_rebuild_desks()


# --- Mise en page ----------------------------------------------------------

func _layout() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0 or h < 10.0:
		return
	apron_h = h * 0.25
	road_y = h - h * 0.11
	plane_y = apron_h * 0.5
	plane_dock_x = w * 0.40
	terminal_rect = Rect2(16, apron_h + 14, w - 32, road_y - apron_h - 26)
	var t := terminal_rect
	var left_w := t.size.x * 0.32
	var rx := t.position.x + left_w + 14
	var rw := t.size.x - left_w - 24
	gate_pos = Vector2(plane_dock_x + 20, t.position.y + 2)
	hall_rect = Rect2(rx, t.position.y + 34, rw, t.size.y * 0.30)
	entrance = Vector2(rx + rw * 0.72, t.end.y - 2)
	bus_stop = Vector2(entrance.x, road_y + (h - road_y) * 0.5)
	# Zones commerciales : colonne de gauche.
	var zh := (t.size.y - 30) / 3.0
	for i in GameData.ZONE_ORDER.size():
		var z: String = GameData.ZONE_ORDER[i]
		zone_rects[z] = Rect2(t.position.x + 10, t.position.y + 10 + i * zh, left_w - 10, zh - 10)
		if not zone_slots.has(z):
			zone_slots[z] = [null, null, null, null]
	# Sièges de la salle d'embarquement (grille 8x3).
	var old_occ := hall_occupant
	hall_seats.clear()
	hall_occupant = []
	var cols := 8
	var rows := GameData.HALL_SEATS / cols
	for r in rows:
		for c in cols:
			var sx := hall_rect.position.x + 26 + c * (hall_rect.size.x - 52) / float(cols - 1)
			var sy := hall_rect.position.y + 44 + r * 28
			hall_seats.append(Vector2(sx, sy))
			hall_occupant.append(old_occ[hall_seats.size() - 1] if hall_seats.size() - 1 < old_occ.size() else null)
	# Postes : enregistrement (bas) et sûreté (milieu).
	var check_y := t.end.y - t.size.y * 0.22
	var sec_y := hall_rect.end.y + (check_y - hall_rect.end.y) * 0.5
	_make_station("checkin", Vector2(rx, check_y), rw, Vector2(rx + rw * 0.62, check_y + 46), 4)
	_make_station("security", Vector2(rx, sec_y), rw, Vector2(rx + rw * 0.4, sec_y + 46), 3)
	_rebuild_desks()
	queue_redraw()


func _make_station(key: String, origin: Vector2, width: float, queue_origin: Vector2, max_desks: int) -> void:
	var st: Dictionary = stations.get(key, {"queue": [], "busy": [], "desks": []})
	st["origin"] = origin
	st["width"] = width
	st["queue_origin"] = queue_origin
	st["max"] = max_desks
	stations[key] = st


func _rebuild_desks() -> void:
	if stations.is_empty():
		return
	var dl := Game.lv("desks")
	_set_desks("checkin", GameData.checkin_desks(dl))
	_set_desks("security", GameData.security_lanes(dl))
	plane_seats = int(Game.val("seats"))


func _set_desks(key: String, n: int) -> void:
	var st: Dictionary = stations[key]
	var maxd: int = st["max"]
	var desks: Array = []
	var origin: Vector2 = st["origin"]
	var width: float = st["width"]
	for i in n:
		desks.append(Vector2(_desk_x(st, i, n), origin.y))
	st["desks"] = desks
	var busy: Array = st["busy"]
	while busy.size() < n:
		busy.append(null)
	_refresh_queue(st)


## Les postes ouverts sont centrés au-dessus de la file d'attente.
func _desk_x(st: Dictionary, i: int, n: int) -> float:
	var maxd: int = st["max"]
	var spacing := minf(float(st["width"]) / maxd, 100.0)
	var qx: float = st["queue_origin"].x
	var x := qx + (i - (n - 1) * 0.5) * spacing
	var o: Vector2 = st["origin"]
	return clampf(x, o.x + 30.0, o.x + float(st["width"]) - 30.0)


func _queue_spot(st: Dictionary, i: int) -> Vector2:
	var o: Vector2 = st["queue_origin"]
	var per_row := 9
	var row := int(i / per_row)
	var col := i % per_row
	var dir := 1.0 if row % 2 == 0 else -1.0
	var x := o.x + (col * 14.0 - 56.0) * dir
	return Vector2(x, o.y + row * 14.0)


func _refresh_queue(st: Dictionary) -> void:
	var q: Array = st["queue"]
	for i in q.size():
		var p: Pax = q[i]
		_go(p, _queue_spot(st, i))


# --- Simulation ------------------------------------------------------------

## Déplacement en L (horizontal puis vertical) pour un rendu "couloir".
func _go(p: Pax, target: Vector2, vertical_first := false) -> void:
	p.path.clear()
	if absf(p.pos.x - target.x) > 1.0 and absf(p.pos.y - target.y) > 1.0:
		if vertical_first:
			p.path.append(Vector2(p.pos.x, target.y))
		else:
			p.path.append(Vector2(target.x, p.pos.y))
	p.path.append(target)


func _process(delta: float) -> void:
	step(delta)
	queue_redraw()


func step(delta: float) -> void:
	if size.x < 10.0 or stations.is_empty():
		return
	play_time += delta
	var speed := Game.val("walk")
	for p in pax:
		_move(p, speed * delta)
	pax = pax.filter(func(p): return p.state != P.BOARDED)
	_spawn(delta)
	_update_station("checkin", Game.val("desk_speed"), delta)
	_update_station("security", Game.val("desk_speed") * 0.9, delta)
	_update_shops(delta)
	_update_plane(delta)
	for t in texts:
		t["t"] += delta
		t["pos"] = t["pos"] + Vector2(0, -30.0 * delta)
	texts = texts.filter(func(t): return t["t"] < 1.4)
	bus_anim += delta
	Game.update_income_rate(play_time)


func _move(p: Pax, dist: float) -> void:
	while dist > 0.0 and not p.path.is_empty():
		var tgt: Vector2 = p.path[0]
		var d := p.pos.distance_to(tgt)
		if d <= dist:
			p.pos = tgt
			dist -= d
			p.path.pop_front()
		else:
			p.pos += (tgt - p.pos) / d * dist
			dist = 0.0
	if p.path.is_empty():
		_arrived(p)


func _arrived(p: Pax) -> void:
	match p.state:
		P.WALK_QUEUE:
			p.state = P.QUEUED
		P.TO_SHOP:
			p.state = P.SHOPPING
			p.timer = GameData.ZONES[p.shop]["time"]
		P.TO_SEAT:
			p.state = P.SEATED
		P.TO_PLANE:
			_board(p)


func _spawn(delta: float) -> void:
	spawn_timer -= delta
	if spawn_timer > 0.0:
		return
	spawn_timer = 0.8
	var q: Array = stations["checkin"]["queue"]
	if pax.size() >= GameData.MAX_PAX or q.size() >= 14:
		return
	var p := Pax.new()
	p.pos = bus_stop + Vector2(_rng.randf_range(-20, 20), -6)
	p.color = PAX_COLORS[_rng.randi() % PAX_COLORS.size()]
	pax.append(p)
	_enqueue(p, "checkin")


func _enqueue(p: Pax, key: String) -> void:
	var st: Dictionary = stations[key]
	var q: Array = st["queue"]
	q.append(p)
	p.state = P.WALK_QUEUE
	_go(p, _queue_spot(st, q.size() - 1), true)


func _update_station(key: String, service: float, delta: float) -> void:
	var st: Dictionary = stations[key]
	var q: Array = st["queue"]
	var busy: Array = st["busy"]
	var desks: Array = st["desks"]
	for i in desks.size():
		var p = busy[i]
		if p == null:
			if q.size() > 0 and (q[0] as Pax).state == P.QUEUED:
				var n: Pax = q.pop_front()
				busy[i] = n
				n.state = P.TO_DESK
				n.timer = service
				_go(n, desks[i] + Vector2(0, 16), true)
				_refresh_queue(st)
		else:
			var sp: Pax = p
			if sp.state == P.TO_DESK and sp.path.is_empty():
				sp.state = P.SERVED
			if sp.state == P.SERVED:
				sp.timer -= delta
				if sp.timer <= 0.0 and _leave_station(key, sp):
					busy[i] = null


## Envoie le passager à l'étape suivante. Renvoie false si l'étape suivante est pleine.
func _leave_station(key: String, p: Pax) -> bool:
	if key == "checkin":
		_enqueue(p, "security")
		return true
	# Après la sûreté : passage éventuel par un commerce, puis la salle d'embarquement.
	var zones := Game.open_zones()
	if zones.size() > 0 and _rng.randf() < Game.val("shop_chance"):
		var z: String = zones[_rng.randi() % zones.size()]
		var slots: Array = zone_slots[z]
		var free := slots.find(null)
		if free >= 0:
			slots[free] = p
			p.shop = z
			p.slot = free
			p.state = P.TO_SHOP
			var r: Rect2 = zone_rects[z]
			_go(p, r.position + Vector2(r.size.x * (0.25 + 0.5 * (free % 2)), r.size.y * (0.45 + 0.3 * int(free / 2))))
			return true
	return _to_seat(p)


func _to_seat(p: Pax) -> bool:
	var s := hall_occupant.find(null)
	if s < 0:
		return false
	hall_occupant[s] = p
	p.seat = s
	p.state = P.TO_SEAT
	_go(p, hall_seats[s], true)
	return true


func _update_shops(delta: float) -> void:
	for z in zone_slots:
		var slots: Array = zone_slots[z]
		for i in slots.size():
			var p = slots[i]
			if p == null:
				continue
			var sp: Pax = p
			if sp.state != P.SHOPPING:
				continue
			sp.timer -= delta
			if sp.timer <= 0.0 and _to_seat(sp):
				slots[i] = null
				var gain := Game.shop_price(z)
				Game.earn(gain)
				_text(zone_rects[z].get_center() + Vector2(0, -10), "+" + GameData.fmt(gain), C_TEAL)


func _update_plane(delta: float) -> void:
	match plane_state:
		PlaneState.ARRIVING:
			plane_x = move_toward(plane_x, plane_dock_x, 380.0 * delta)
			if is_equal_approx(plane_x, plane_dock_x):
				plane_state = PlaneState.DOCKED
				plane_timer = 0.0
				plane_onboard = 0
				plane_boarding = 0
				plane_seats = int(Game.val("seats"))
		PlaneState.DOCKED:
			plane_timer += delta
			board_timer -= delta
			if board_timer <= 0.0 and plane_onboard + plane_boarding < plane_seats:
				var best := -1
				for i in hall_occupant.size():
					var o = hall_occupant[i]
					if o != null and (o as Pax).state == P.SEATED:
						best = i
						break
				if best >= 0:
					var p: Pax = hall_occupant[best]
					hall_occupant[best] = null
					p.state = P.TO_PLANE
					p.path = [Vector2(p.pos.x, hall_rect.position.y + 14), Vector2(gate_pos.x, hall_rect.position.y + 14), gate_pos, Vector2(gate_pos.x, plane_y + 18)]
					plane_boarding += 1
					board_timer = 0.18
			var full := plane_onboard >= plane_seats
			var waited := plane_timer > 25.0 and plane_onboard > 0 and plane_boarding == 0
			if full or waited:
				_depart()
		PlaneState.DEPARTING:
			plane_x += 600.0 * delta
			if plane_x > size.x + 450.0:
				plane_state = PlaneState.AWAY
				plane_timer = Game.turnaround_time()
		PlaneState.AWAY:
			plane_timer -= delta
			if plane_timer <= 0.0:
				plane_state = PlaneState.ARRIVING
				plane_x = -420.0


func _board(p: Pax) -> void:
	p.state = P.BOARDED
	plane_boarding -= 1
	plane_onboard += 1


func _depart() -> void:
	var gain := plane_onboard * Game.ticket_price()
	Game.earn(gain)
	Game.stats["pax"] = int(Game.stats["pax"]) + plane_onboard
	Game.stats["flights"] = int(Game.stats["flights"]) + 1
	_text(Vector2(plane_x, plane_y - 30), "+" + GameData.fmt(gain), C_SAND)
	if _rng.randf() < GameData.GEM_CHANCE_PER_FLIGHT:
		Game.add_gems(1)
		_text(Vector2(plane_x + 60, plane_y - 10), "+1 gemme", Color("b58cff"))
	plane_state = PlaneState.DEPARTING


func _text(pos: Vector2, s: String, c: Color) -> void:
	texts.append({"pos": pos, "text": s, "t": 0.0, "color": c})


# --- Dessin ----------------------------------------------------------------

func _draw() -> void:
	if size.x < 10.0 or stations.is_empty():
		return
	var w := size.x
	var h := size.y
	# Pelouse + tarmac
	draw_rect(Rect2(0, 0, w, h), C_GRASS)
	draw_rect(Rect2(0, 0, w, apron_h + 8), C_TARMAC)
	_dashed_line(Vector2(0, plane_y + 46), Vector2(w, plane_y + 46), C_TARMAC_LINE, 3.0, 18.0)
	# Route + navette
	draw_rect(Rect2(0, road_y, w, h - road_y), C_ROAD)
	_dashed_line(Vector2(0, road_y + (h - road_y) * 0.5), Vector2(w, road_y + (h - road_y) * 0.5), Color(1, 1, 1, 0.5), 2.0, 22.0)
	_draw_shuttle(bus_stop + Vector2(-70, 0))
	# Terminal
	_rounded(terminal_rect.grow(6), C_WALL, 18)
	_rounded(terminal_rect, C_FLOOR, 14)
	draw_rect(Rect2(entrance.x - 26, terminal_rect.end.y - 4, 52, 12), C_FLOOR)
	_draw_hall()
	_draw_station("checkin", "Enregistrement", C_TEAL)
	_draw_station("security", "Sûreté", Color("6c7ce0"))
	_draw_zones()
	# Passerelle + avion
	_draw_plane()
	for p in pax:
		_draw_pax(p)
	for t in texts:
		var a := 1.0 - clampf((t["t"] - 0.8) / 0.6, 0.0, 1.0)
		var c: Color = t["color"]
		_label(t["pos"] + Vector2(1, 1), t["text"], 26, Color(0, 0, 0, 0.35 * a), true)
		_label(t["pos"], t["text"], 26, Color(c, a), true)


func _rounded(r: Rect2, c: Color, radius: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(radius))
	sb.anti_aliasing = true
	draw_style_box(sb, r)


func _label(pos: Vector2, s: String, fs: int, c: Color, centered := false) -> void:
	var p := pos
	if centered:
		var sz := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		p -= Vector2(sz.x * 0.5, -fs * 0.35)
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _dashed_line(a: Vector2, b: Vector2, c: Color, width: float, dash: float) -> void:
	var d := a.distance_to(b)
	var dir := (b - a) / d
	var t := 0.0
	while t < d:
		draw_line(a + dir * t, a + dir * minf(t + dash, d), c, width)
		t += dash * 2.0


func _draw_shuttle(pos: Vector2) -> void:
	var bob := sin(bus_anim * 3.0) * 1.0
	_rounded(Rect2(pos.x - 60, pos.y - 18 + bob, 140, 36), C_SAND, 10)
	for i in 6:
		draw_rect(Rect2(pos.x - 50 + i * 20, pos.y - 10 + bob, 14, 10), Color("3a4a5e"))
	draw_rect(Rect2(pos.x + 62, pos.y - 14 + bob, 10, 28), Color("3a4a5e"))


func _draw_hall() -> void:
	var r := hall_rect
	_rounded(r, C_ZONE, 10)
	_label(r.position + Vector2(10, 22), "Salle d'embarquement", 18, Color("7a6f60"))
	# Porte d'embarquement
	_rounded(Rect2(gate_pos.x - 30, r.position.y - 30, 60, 24), C_CORAL, 6)
	_label(Vector2(gate_pos.x, r.position.y - 18), "Porte 1", 16, Color.WHITE, true)
	for i in hall_seats.size():
		var s: Vector2 = hall_seats[i]
		_rounded(Rect2(s.x - 9, s.y - 8, 18, 16), Color("c9bfae"), 4)


func _draw_station(key: String, title: String, col: Color) -> void:
	var st: Dictionary = stations[key]
	var o: Vector2 = st["origin"]
	var width: float = st["width"]
	_label(Vector2(o.x + 4, o.y - 30), title, 18, Color("7a6f60"))
	var maxd: int = st["max"]
	var desks: Array = st["desks"]
	for i in maxd:
		var x := _desk_x(st, i, maxd)
		if i < desks.size():
			x = desks[i].x
			if key == "security":
				draw_rect(Rect2(x - 26, o.y - 10, 10, 34), Color("9aa6b8"))
				draw_rect(Rect2(x + 16, o.y - 10, 10, 34), Color("9aa6b8"))
				draw_rect(Rect2(x - 26, o.y - 14, 52, 6), col)
			else:
				_rounded(Rect2(x - 24, o.y - 8, 48, 16), col, 5)
			draw_circle(Vector2(x, o.y - 16), 7, Color("2d3a4a"))
		else:
			_rounded(Rect2(x - 24, o.y - 8, 48, 16), Color(0, 0, 0, 0.07), 5)


func _draw_zones() -> void:
	for z in GameData.ZONE_ORDER:
		var r: Rect2 = zone_rects[z]
		var open := Game.zone_open(z)
		_rounded(r, C_ZONE if open else Color("ddd6ca"), 10)
		_label(r.position + Vector2(10, 22), GameData.ZONES[z]["name"], 18, Color("7a6f60"))
		if open:
			var c := r.get_center() + Vector2(0, 8)
			match z:
				"cafe":
					for i in 2:
						draw_circle(c + Vector2(-30 + i * 60, 0), 14, Color("b07a4f"))
					_rounded(Rect2(r.position.x + 10, r.end.y - 22, r.size.x - 20, 12), Color("8a5a3a"), 4)
				"boutique":
					for i in 3:
						_rounded(Rect2(r.position.x + 14 + i * (r.size.x - 28) / 3.0, r.position.y + 34, (r.size.x - 28) / 3.0 - 8, 10), C_CORAL, 3)
					_rounded(Rect2(c.x - 22, r.end.y - 26, 44, 14), C_TEAL, 4)
				"salon":
					for i in 2:
						_rounded(Rect2(c.x - 50 + i * 60, c.y - 12, 40, 26), Color("6c7ce0"), 8)
		else:
			var c := r.get_center() + Vector2(0, -6)
			# Cadenas
			draw_arc(c + Vector2(0, -6), 9, PI, TAU, 16, Color("9a9184"), 4)
			_rounded(Rect2(c.x - 13, c.y - 6, 26, 20), Color("9a9184"), 4)


func _draw_plane() -> void:
	var c := Vector2(plane_x, plane_y)
	# Passerelle télescopique quand l'avion est à quai
	if plane_state == PlaneState.DOCKED:
		draw_rect(Rect2(gate_pos.x - 10, plane_y + 14, 20, gate_pos.y - plane_y - 14), Color("c9ced6"))
	if plane_state == PlaneState.AWAY:
		return
	var body := Color("fbfbfd")
	var shade := Color("d9dee6")
	# Ailes
	draw_colored_polygon(PackedVector2Array([c + Vector2(10, -6), c + Vector2(-40, -92), c + Vector2(-62, -92), c + Vector2(-30, -6)]), shade)
	draw_colored_polygon(PackedVector2Array([c + Vector2(10, 6), c + Vector2(-40, 92), c + Vector2(-62, 92), c + Vector2(-30, 6)]), shade)
	# Moteurs
	_rounded(Rect2(c.x - 34, c.y - 58, 28, 12), Color("aab3c0"), 5)
	_rounded(Rect2(c.x - 34, c.y + 46, 28, 12), Color("aab3c0"), 5)
	# Empennage
	draw_colored_polygon(PackedVector2Array([c + Vector2(-118, -4), c + Vector2(-140, -34), c + Vector2(-150, -34), c + Vector2(-140, -4)]), C_CORAL)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-118, 4), c + Vector2(-140, 34), c + Vector2(-150, 34), c + Vector2(-140, 4)]), C_CORAL)
	# Fuselage
	_rounded(Rect2(c.x - 150, c.y - 16, 270, 32), body, 16)
	draw_rect(Rect2(c.x - 140, c.y - 3, 240, 6), C_TEAL)
	draw_circle(c + Vector2(108, 0), 7, Color("3a4a5e"))
	# Sièges occupés (vue "radar" de la cabine)
	var n := plane_seats
	var filled := plane_onboard
	var per_row := int(ceil(n / 2.0))
	for i in n:
		var col := i % per_row
		var row := int(i / per_row)
		var sx := c.x - 120 + col * (200.0 / maxf(per_row, 1))
		var sy := c.y - 10 + row * 14
		draw_rect(Rect2(sx, sy, 7, 6), C_TEAL if i < filled else Color("e3e7ee"))


func _draw_pax(p: Pax) -> void:
	draw_circle(p.pos + Vector2(0, 2), 7, Color(0, 0, 0, 0.18))
	draw_circle(p.pos, 7, p.color)
	draw_circle(p.pos + Vector2(0, -2), 3, Color(1, 1, 1, 0.75))
