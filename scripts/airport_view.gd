class_name AirportView
extends Control
## Vue de l'aéroport : simulation des passagers et dessin procédural (aucun asset).
## Parcours : navette → enregistrement → sûreté → (passeports) → (commerce)
## → salle d'embarquement → l'un des avions à quai.
## Chaque aéroport a son plan (miroir ou non), ses zones et ses couleurs, de 1 à 3 portes,
## et des événements à toucher apparaissent de temps en temps.

enum P { WALK_QUEUE, QUEUED, TO_DESK, SERVED, TO_SHOP, SHOPPING, TO_SEAT, SEATED, TO_PLANE, BOARDED,
	TO_EXIT, AT_CURB, TO_BUS }
enum BusState { LANE_IN, ARC_IN, PARK_IN, PARKED, PARK_OUT, ARC_OUT, LANE_OUT, GONE }
enum JetState { ARRIVING, DOCKED, DEPARTING, AWAY }

# Palette de l'aéroport (style propre au jeu).
const C_TARMAC := Color("4f5d70")
const C_TARMAC_LINE := Color("ffd27d")
const C_WALL := Color("2d3a4a")
const C_ZONE := Color("e9e1d2")
const C_TEAL := Color("1fb5a8")
const C_CORAL := Color("ff7a59")
const C_SAND := Color("ffd27d")
const C_ROAD := Color("36404d")
const C_GRASS := Color("8fcf9a")
const C_GEM := Color("b58cff")
const PAX_COLORS := [Color("ff7a59"), Color("1fb5a8"), Color("6c7ce0"), Color("f2b632"), Color("e05f9a"), Color("4caf6e")]
const GATE_NAMES := ["A", "B", "C", "D"]
const CORRIDOR_H := 30.0
const C_BUS_ARR := Color("ffd27d")
const C_BUS_DEP := Color("4f8fe0")
# Extérieur : trottoir, places de bus (garées nez vers le terminal), puis une voie de circulation.
const OUTSIDE_H := 140.0
const BUS_LEN := 76.0
const BUS_W := 32.0
const BUS_TURN_R := 40.0
const BUS_SPEED := 170.0
const BUS_GAP := 92.0
const BAY_OFFSETS := [0.0, 56.0, -56.0, 112.0]

class Pax:
	var pos: Vector2
	var path: Array = []
	var state: int = 0
	var timer: float = 0.0
	var color: Color
	var shop: String = ""
	var seat: int = -1
	var slot: int = -1
	var plane: int = -1
	var speed := 1.0           # chacun marche à son rythme
	var jit := Vector2.ZERO    # petit décalage pour ne pas suivre tous la même ligne
	var phase := 0.0           # balancement de la marche
	var desk_x := 0.0          # poste où le passager est servi
	var arriving := false      # descend d'un avion et quitte l'aéroport
	var bus: Bus = null        # bus de départ vers lequel il marche
	var obj = null             # plan libre : guichet ou salle visé


class Bus:
	var kind := "arr"          # "arr" amène des voyageurs, "dep" emmène ceux qui arrivent
	var state: int = BusState.LANE_IN
	var pos := Vector2()
	var ang := 0.0             # 0 = vers la droite
	var bay: Dictionary = {}
	var load := 0
	var reserved := 0          # voyageurs en route vers le bus
	var t := 0.0
	var timer := 0.0


class Jet:
	var state: int = JetState.ARRIVING
	var y := -300.0
	var timer := 0.0
	var onboard := 0
	var boarding := 0          # passagers en route vers l'avion
	var seats := 10
	var board_timer := 0.0
	var delayed := false       # bloqué par un événement "retard"
	var to_deplane := 0        # voyageurs encore à bord à l'arrivée


var pax: Array = []
var stations: Dictionary = {}    # "checkin" / "security" / "passport" -> station dict
var chain: Array = []            # ordre de passage aux postes
var zone_rects: Dictionary = {}  # zone -> Rect2
var zone_slots: Dictionary = {}  # zone -> Array[Pax or null]
var hall_rect := Rect2()
var hall_seats: Array = []       # positions
var hall_occupant: Array = []    # Pax or null
var gate_x: Array = []           # abscisse de chaque porte (passerelle)
var plane_x: Array = []          # abscisse de chaque avion
var planes: Array = []           # Jet, un par porte
var plane_scale := 0.7
var plane_dock_y := 0.0
var corridor_y := 0.0
var aisle_x := 0.0               # allée entre les commerces et le reste du terminal
var mirror := false
var entrance := Vector2()
var exit_door := Vector2()       # sortie des voyageurs à l'arrivée
var park_y := 0.0                # centre d'un bus garé
var lane_y := 0.0                # milieu de la voie de circulation
var bays := {"arr": [], "dep": []}  # places de bus : {x, bus, cd}
var buses: Array = []
var pending := []                # bus en attente d'entrer sur la voie (embouteillage)
var curb: Array = []             # voyageurs à l'arrivée qui attendent un bus
var buses_done := {"arr": 0, "dep": 0}  # bus repartis (pour les tests)
var terminal_rect := Rect2()
var apron_h := 0.0
var road_y := 0.0
var floor_color := Color("f6f1e7")
var accent := C_CORAL

var play_time := 0.0
var texts: Array = []            # {pos, text, t, color}
var events: Array = []           # {kind, pos, t, plane}
var event_timer := 0.0
var events_claimed := 0
var seats_flown := 0             # sièges des avions partis (pour mesurer le remplissage)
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
	events.clear()
	buses.clear()
	pending.clear()
	curb.clear()
	bays = {"arr": [], "dep": []}
	event_timer = GameData.EVENT_FIRST_DELAY
	stations.clear()
	zone_slots.clear()
	zone_rects.clear()
	hall_occupant = []
	planes.clear()
	_layout()
	play_time = 0.0


func _on_game_changed() -> void:
	_rebuild_desks()


# --- Mise en page ----------------------------------------------------------

func _layout() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0 or h < 10.0:
		return
	var d := Game.airport_def()
	floor_color = d["floor"]
	accent = d["accent"]
	plane_scale = float(d["plane_scale"])
	mirror = d["mirror"]
	apron_h = h * 0.22
	road_y = h - OUTSIDE_H
	park_y = road_y + 52.0
	lane_y = road_y + 114.0
	plane_dock_y = apron_h - 4.0 - 120.0 * plane_scale
	terminal_rect = Rect2(16, apron_h + 14, w - 32, road_y - apron_h - 26)
	corridor_y = terminal_rect.position.y + CORRIDOR_H * 0.5
	_layout_interior()
	queue_redraw()


## Intérieur du terminal : plan fixe (salle, postes, commerces).
func _layout_interior() -> void:
	var d := Game.airport_def()
	var t := terminal_rect
	var top := t.position.y + CORRIDOR_H + 6
	var left_w := t.size.x * 0.32
	var rw := t.size.x - left_w - 24
	var rx := t.position.x + 10 if mirror else t.position.x + left_w + 14
	var zx := t.end.x - left_w if mirror else t.position.x + 10
	hall_rect = Rect2(rx, top, rw, (t.end.y - top) * 0.30)
	aisle_x = (zx - 7.0) if mirror else (rx - 7.0)
	exit_door = Vector2(aisle_x, t.end.y - 2)
	entrance = Vector2(rx + rw * (0.28 if mirror else 0.72), t.end.y - 2)
	# Zones commerciales : une colonne sur le côté.
	var zones := Game.zone_ids()
	var zh := (t.end.y - top - 4) / 3.0
	for i in zones.size():
		var z: String = zones[i]
		zone_rects[z] = Rect2(zx, top + i * zh, left_w - 10, zh - 10)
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
	# Postes : enregistrement (bas), sûreté et éventuellement passeports (milieu).
	var check_y := t.end.y - t.size.y * 0.22
	var sec_y := hall_rect.end.y + (check_y - hall_rect.end.y) * 0.5
	_make_station("checkin", Vector2(rx, check_y), rw, Vector2(rx + rw * (0.38 if mirror else 0.62), check_y + 46), 4)
	chain = ["checkin", "security"]
	if d["passport"]:
		var sec_left := rx + rw * 0.5 if mirror else rx
		var pass_left := rx if mirror else rx + rw * 0.5
		_make_station("security", Vector2(sec_left, sec_y), rw * 0.5, Vector2(sec_left + rw * 0.25, sec_y + 46), 3)
		_make_station("passport", Vector2(pass_left, sec_y), rw * 0.5, Vector2(pass_left + rw * 0.25, sec_y + 46), 3)
		chain.append("passport")
	else:
		stations.erase("passport")
		_make_station("security", Vector2(rx, sec_y), rw, Vector2(rx + rw * (0.6 if mirror else 0.4), sec_y + 46), 3)
	_rebuild_desks()


## La vue est-elle prête à simuler et dessiner ?
func _laid_out() -> bool:
	return not stations.is_empty()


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
	if stations.has("passport"):
		_set_desks("passport", GameData.security_lanes(dl))
	_layout_gates()
	_layout_bays()


## Places de bus : arrivées sous l'entrée, départs sous la sortie. Une place achetée
## ne déplace pas les autres (décalages fixes).
func _layout_bays() -> void:
	for kind in ["arr", "dep"]:
		var n := Game.bay_count(kind)
		var cx := entrance.x if kind == "arr" else exit_door.x
		var list: Array = bays[kind]
		while list.size() < n:
			list.append({"kind": kind, "bus": null, "cd": 0.5 * list.size()})
		for i in list.size():
			list[i]["x"] = clampf(cx + BAY_OFFSETS[i], BUS_TURN_R + 20.0, size.x - 24.0)


## Portes et avions : de 1 à 4, répartis sur le tarmac à gauche du panneau des revenus.
func _layout_gates() -> void:
	var n := Game.gate_count()
	var w := size.x
	var cx := w * 0.36
	var spacing := w * 0.21
	# Avec 4 portes, avions un peu plus petits et plus serrés pour tenir à gauche du panneau.
	plane_scale = float(Game.airport_def()["plane_scale"]) * (0.84 if n >= 4 else 1.0)
	plane_dock_y = apron_h - 4.0 - 120.0 * plane_scale
	if n >= 4:
		cx = w * 0.335
		spacing = w * 0.165
	gate_x.clear()
	plane_x.clear()
	for i in n:
		var px := cx + (i - (n - 1) * 0.5) * spacing
		plane_x.append(px)
		gate_x.append(px + 30.0 * plane_scale + 8.0)
	while planes.size() < n:
		var pl := Jet.new()
		pl.y = -300.0 - planes.size() * 160.0
		pl.seats = Game.plane_seats()
		planes.append(pl)
	for pl in planes:
		if pl.state != JetState.DOCKED:
			pl.seats = Game.plane_seats()


func _set_desks(key: String, n: int) -> void:
	var st: Dictionary = stations[key]
	var desks: Array = []
	var origin: Vector2 = st["origin"]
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
	var per_row := 9 if float(st["width"]) > 300.0 else 7
	var half := (per_row - 1) * 7.0
	var row := int(i / per_row)
	var col := i % per_row
	var dir := 1.0 if row % 2 == 0 else -1.0
	var x := o.x + (col * 14.0 - half) * dir
	return Vector2(x, o.y + row * 14.0)


## Une file tient sur deux rangées au plus, pour ne pas déborder sur le poste du dessous.
func _queue_cap(st: Dictionary) -> int:
	return (9 if float(st["width"]) > 300.0 else 7) * 2


func _refresh_queue(st: Dictionary) -> void:
	var q: Array = st["queue"]
	for i in q.size():
		var p: Pax = q[i]
		var spot := _queue_spot(st, i)
		if p.state == P.WALK_QUEUE and p.path.size() > 1:
			p.path[p.path.size() - 1] = spot  # encore en chemin : on ne change que la destination
		else:
			_go(p, spot)


# --- Simulation ------------------------------------------------------------

## Trajet en ligne droite (petits déplacements : file d'attente, guichet).
func _go(p: Pax, target: Vector2) -> void:
	p.path = [target]


## Trajet par une suite de points de passage, avec virages arrondis. Les points
## intermédiaires sont légèrement décalés par passager pour éviter la file indienne parfaite.
func _walk(p: Pax, pts: Array) -> void:
	var raw: Array = [p.pos]
	for i in pts.size():
		var q: Vector2 = pts[i]
		raw.append(q + p.jit if i < pts.size() - 1 else q)
	p.path = _round_corners(raw)


func _round_corners(raw: Array) -> Array:
	var out: Array = []
	for i in range(1, raw.size()):
		var v: Vector2 = raw[i]
		if i == raw.size() - 1:
			out.append(v)
			break
		var a: Vector2 = raw[i - 1]
		var b: Vector2 = raw[i + 1]
		var ra := minf(12.0, v.distance_to(a) * 0.5)
		var rb := minf(12.0, v.distance_to(b) * 0.5)
		if ra < 1.0 or rb < 1.0:
			out.append(v)
			continue
		var p0 := v + (a - v).normalized() * ra
		var p2 := v + (b - v).normalized() * rb
		for k in 4:
			var t := k / 3.0
			out.append(p0.lerp(v, t).lerp(v.lerp(p2, t), t))
	return out


## Point de sortie après un poste : entre deux guichets (enregistrement, passeports)
## ou tout droit à travers le portique (sûreté), un peu au-dessus de la rangée.
func _exit_point(key: String, p: Pax) -> Vector2:
	var st: Dictionary = stations[key]
	var o: Vector2 = st["origin"]
	var x := p.desk_x
	if key != "security":
		var spacing := minf(float(st["width"]) / int(st["max"]), 100.0)
		x += spacing * 0.5
		x = minf(x, o.x + float(st["width"]) - 14.0)
	return Vector2(x, o.y - 26.0)


## Chemin vers un siège de la salle d'embarquement, par l'allée entre deux colonnes.
func _hall_route(seat: Vector2) -> Array:
	var gx := _seat_gap_x(seat)
	return [Vector2(gx, hall_rect.end.y + 8.0), Vector2(gx, seat.y + 14.0), Vector2(seat.x, seat.y + 14.0), seat]


func _seat_gap_x(seat: Vector2) -> float:
	var step := (hall_rect.size.x - 52.0) / 7.0
	return seat.x - step * 0.5 if seat.x + step > hall_rect.end.x - 20.0 else seat.x + step * 0.5


## Porte d'une zone commerciale, du côté de l'allée.
func _zone_door(z: String) -> Vector2:
	var r: Rect2 = zone_rects[z]
	return Vector2(r.position.x if mirror else r.end.x, r.get_center().y)


func _process(delta: float) -> void:
	step(delta)
	queue_redraw()


func step(delta: float) -> void:
	if size.x < 10.0 or not _laid_out():
		return
	play_time += delta
	var speed := Game.val("walk")
	for p in pax:
		_move(p, speed * p.speed * delta)
	pax = pax.filter(func(p): return p.state != P.BOARDED)
	_update_buses(delta)
	_update_terminal(delta)
	for i in planes.size():
		_update_plane(i, delta)
	_update_events(delta)
	for t in texts:
		t["t"] += delta
		t["pos"] = t["pos"] + Vector2(0, -30.0 * delta)
	texts = texts.filter(func(t): return t["t"] < 1.4)
	Game.update_income_rate(play_time)


## Postes de contrôle et commerces.
func _update_terminal(delta: float) -> void:
	var svc := Game.val("desk_speed")
	_update_station("checkin", svc, delta)
	_update_station("security", svc * 0.9, delta)
	if stations.has("passport"):
		_update_station("passport", svc * 0.9, delta)
	_update_shops(delta)


func _move(p: Pax, dist: float) -> void:
	while dist > 0.0 and not p.path.is_empty():
		var tgt: Vector2 = p.path[0]
		var d := p.pos.distance_to(tgt)
		if d <= dist:
			p.pos = tgt
			dist -= d
			p.phase += d * 0.18
			p.path.pop_front()
		else:
			p.pos += (tgt - p.pos) / d * dist
			p.phase += dist * 0.18
			dist = 0.0
	if p.path.is_empty():
		_arrived(p)


func _arrived(p: Pax) -> void:
	match p.state:
		P.WALK_QUEUE:
			p.state = P.QUEUED
		P.TO_SHOP:
			p.state = P.SHOPPING
			p.timer = Game.zone_time(p.shop)
		P.TO_SEAT:
			p.state = P.SEATED
		P.TO_PLANE:
			_board(p)
		P.TO_EXIT:
			p.state = P.AT_CURB
			curb.append(p)
		P.TO_BUS:
			p.state = P.BOARDED
			p.bus.reserved -= 1
			p.bus.load += 1


func _new_pax(pos: Vector2) -> Pax:
	var p := Pax.new()
	p.pos = pos
	p.color = PAX_COLORS[_rng.randi() % PAX_COLORS.size()]
	p.speed = _rng.randf_range(0.88, 1.12)
	p.jit = Vector2(_rng.randf_range(-5, 5), _rng.randf_range(-4, 4))
	p.phase = _rng.randf() * TAU
	pax.append(p)
	return p


## Un voyageur descend d'un bus d'arrivée, si le terminal a la place de l'accueillir.
func _can_take_departing() -> bool:
	var q: Array = stations["checkin"]["queue"]
	if q.size() >= GameData.CHECKIN_QUEUE_MAX:
		return false
	var n := 0
	for p in pax:
		if not p.arriving:
			n += 1
	return n < Game.max_pax_in_terminal()


# --- Bus et circulation ----------------------------------------------------

func _update_buses(delta: float) -> void:
	# Chaque place libre réclame un bus après un court délai.
	for kind in bays:
		for bay in bays[kind]:
			if bay["bus"] == null:
				bay["cd"] -= delta
				if bay["cd"] <= 0.0:
					var b := Bus.new()
					b.kind = kind
					b.bay = bay
					b.load = GameData.BUS_CAPACITY if kind == "arr" else 0
					bay["bus"] = b
					pending.append(b)
	# Entrée sur la voie quand le début de la voie est libre.
	if not pending.is_empty() and _lane_free(-BUS_LEN, BUS_GAP - BUS_LEN * 0.5):
		var b: Bus = pending.pop_front()
		b.pos = Vector2(-BUS_LEN * 0.5, lane_y)
		b.ang = 0.0
		b.state = BusState.LANE_IN
		buses.append(b)
	for b in buses:
		_update_bus(b, delta)
	buses = buses.filter(func(b): return b.state != BusState.GONE)


## Position sur la voie d'un bus qui l'occupe (en circulation ou en train de tourner),
## ou NAN s'il est garé.
func _lane_x(o: Bus) -> float:
	if o.state == BusState.LANE_IN or o.state == BusState.LANE_OUT:
		return o.pos.x
	if (o.state == BusState.ARC_IN or o.state == BusState.ARC_OUT) and o.t < 0.7:
		return float(o.bay["x"]) - BUS_TURN_R
	return NAN


## Aucun bus sur la voie entre x0 et x1 ?
func _lane_free(x0: float, x1: float) -> bool:
	for o in buses:
		var ox := _lane_x(o)
		if not is_nan(ox) and ox >= x0 and ox <= x1:
			return false
	return true


## Le bus peut-il avancer ? Seuls les bus strictement devant lui comptent, donc le
## premier de la file avance toujours : pas de blocage mutuel.
func _ahead_free(me: Bus) -> bool:
	var x := me.pos.x
	for o in buses:
		if o == me:
			continue
		var ox := _lane_x(o)
		if is_nan(ox):
			continue
		var ahead: bool = ox > x + 0.01 or (absf(ox - x) <= 0.01 and o.get_instance_id() > me.get_instance_id())
		if ahead and ox - x < BUS_GAP:
			return false
	return true


func _arc_pos(b: Bus, t: float) -> void:
	# t = 0 sur la voie (vers la droite), t = 1 face à la place (vers le haut).
	var th := PI * 0.5 * (1.0 - t)
	var c := Vector2(float(b.bay["x"]) - BUS_TURN_R, lane_y - BUS_TURN_R)
	b.pos = c + Vector2(cos(th), sin(th)) * BUS_TURN_R
	b.ang = atan2(-cos(th), sin(th))


func _update_bus(b: Bus, delta: float) -> void:
	var bx: float = b.bay["x"]
	var arc_len := PI * 0.5 * BUS_TURN_R
	match b.state:
		BusState.LANE_IN:
			var target := bx - BUS_TURN_R
			if _ahead_free(b):
				b.pos.x = move_toward(b.pos.x, target, BUS_SPEED * delta)
			if is_equal_approx(b.pos.x, target):
				b.state = BusState.ARC_IN
				b.t = 0.0
		BusState.ARC_IN:
			b.t = minf(1.0, b.t + BUS_SPEED * 0.6 * delta / arc_len)
			_arc_pos(b, b.t)
			if b.t >= 1.0:
				b.state = BusState.PARK_IN
		BusState.PARK_IN:
			b.pos.y = move_toward(b.pos.y, park_y, BUS_SPEED * 0.5 * delta)
			if is_equal_approx(b.pos.y, park_y):
				b.state = BusState.PARKED
				b.timer = 0.4
		BusState.PARKED:
			b.timer -= delta
			if b.kind == "arr":
				if b.load <= 0:
					if b.timer <= 0.0:
						b.state = BusState.PARK_OUT
				elif b.timer <= 0.0 and _can_take_departing():
					var p := _new_pax(Vector2(bx + _rng.randf_range(-6, 6), park_y - BUS_LEN * 0.5 + 4))
					_enter_departing(p)
					b.load -= 1
					b.timer = 60.0 / Game.val("shuttle") * _rng.randf_range(0.7, 1.3)
					if b.load <= 0:
						b.timer = 0.6
			else:
				if b.load >= GameData.BUS_CAPACITY:
					b.state = BusState.PARK_OUT
				elif b.timer <= 0.0 and not curb.is_empty() and b.load + b.reserved < GameData.BUS_CAPACITY:
					var p: Pax = curb.pop_front()
					p.state = P.TO_BUS
					p.bus = b
					b.reserved += 1
					_walk(p, [Vector2(bx + _rng.randf_range(-6, 6), park_y - BUS_LEN * 0.5 + 2)])
					b.timer = 0.12
		BusState.PARK_OUT:
			# Le bus de départ attend que tous ses voyageurs soient montés.
			if b.reserved > 0:
				return
			var arc_y := lane_y - BUS_TURN_R
			# Le bus ne commence à reculer que si la voie est dégagée derrière et devant lui.
			if b.pos.y < park_y + 0.5:
				var px := bx - BUS_TURN_R
				if not _lane_free(px - BUS_GAP * 1.5, px + BUS_GAP):
					return
			b.pos.y = move_toward(b.pos.y, arc_y, BUS_SPEED * 0.4 * delta)
			if is_equal_approx(b.pos.y, arc_y):
				b.state = BusState.ARC_OUT
				b.t = 1.0
		BusState.ARC_OUT:
			b.t = maxf(0.0, b.t - BUS_SPEED * 0.5 * delta / arc_len)
			_arc_pos(b, b.t)
			if b.t <= 0.0:
				b.state = BusState.LANE_OUT
				b.bay["bus"] = null
				b.bay["cd"] = GameData.BUS_DELAY
		BusState.LANE_OUT:
			if _ahead_free(b):
				b.pos.x += BUS_SPEED * delta
			if b.pos.x > size.x + BUS_LEN:
				b.state = BusState.GONE
				buses_done[b.kind] += 1


## Voyageur arrivé : file vers le trottoir, devant les places des bus de départ.
func _to_exit(p: Pax, before: Array) -> void:
	p.state = P.TO_EXIT
	var list: Array = bays["dep"]
	var x0: float = exit_door.x
	var x1: float = exit_door.x
	for bay in list:
		x0 = minf(x0, float(bay["x"]))
		x1 = maxf(x1, float(bay["x"]))
	var spot := Vector2(_rng.randf_range(x0 - 26.0, x1 + 26.0), _rng.randf_range(road_y - 2.0, road_y + 10.0))
	_walk(p, before + [Vector2(exit_door.x, exit_door.y - 8.0), Vector2(exit_door.x, road_y), spot])


## Un voyageur descend de l'avion i, passe éventuellement par un commerce, puis sort.
func _deplane(i: int) -> void:
	var door := _door(i)
	var p := _new_pax(Vector2(plane_x[i] + 8.0 * plane_scale, door.y))
	p.arriving = true
	var pts := [door, Vector2(gate_x[i], corridor_y), Vector2(aisle_x, corridor_y)]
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
			var zd := _zone_door(z)
			_walk(p, pts + [Vector2(aisle_x, zd.y), zd, _shop_spot(z, free)])
			return
	_to_exit(p, pts)


## Un voyageur qui descend du bus rejoint la file de l'enregistrement.
func _enter_departing(p: Pax) -> void:
	_enqueue(p, "checkin")


func _enqueue(p: Pax, key: String) -> void:
	var st: Dictionary = stations[key]
	var q: Array = st["queue"]
	q.append(p)
	p.state = P.WALK_QUEUE
	_walk(p, [Vector2(entrance.x, road_y), Vector2(entrance.x, entrance.y - 10.0), _queue_spot(st, q.size() - 1)])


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
				n.desk_x = desks[i].x
				_go(n, desks[i] + Vector2(0, 16))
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
	var idx := chain.find(key)
	var out := _exit_point(key, p)
	if idx >= 0 and idx < chain.size() - 1:
		var nxt: String = chain[idx + 1]
		var st: Dictionary = stations[nxt]
		var q: Array = st["queue"]
		if q.size() >= _queue_cap(st):
			return false  # file suivante pleine : le passager attend au guichet
		q.append(p)
		p.state = P.WALK_QUEUE
		var spot := _queue_spot(st, q.size() - 1)
		var pts: Array = [out]
		if nxt == "passport":
			# Contourne la rangée par l'allée entre la sûreté et les passeports.
			var mid: float = st["origin"].x + (float(st["width"]) if mirror else 0.0)
			pts += [Vector2(mid, out.y), Vector2(mid, spot.y)]
		pts.append(spot)
		_walk(p, pts)
		return true
	# Après le dernier contrôle : passage éventuel par un commerce, puis la salle d'embarquement.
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
			var door := _zone_door(z)
			_walk(p, [out, Vector2(aisle_x, out.y), Vector2(aisle_x, door.y), door, _shop_spot(z, free)])
			return true
	return _to_seat(p, [out])


## Envoie le passager vers un siège libre (au hasard), en passant par before.
func _shop_spot(z: String, slot: int) -> Vector2:
	var r: Rect2 = zone_rects[z]
	return r.position + Vector2(r.size.x * (0.25 + 0.5 * (slot % 2)), r.size.y * (0.45 + 0.3 * int(slot / 2)))


func _to_seat(p: Pax, before: Array = []) -> bool:
	var free: Array = []
	for i in hall_occupant.size():
		if hall_occupant[i] == null:
			free.append(i)
	if free.is_empty():
		return false
	var s: int = free[_rng.randi() % free.size()]
	hall_occupant[s] = p
	p.seat = s
	p.state = P.TO_SEAT
	_walk(p, before + _hall_route(hall_seats[s]))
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
			if sp.timer > 0.0:
				continue
			var door := _zone_door(z)
			var done := false
			if sp.arriving:
				_to_exit(sp, [door, Vector2(aisle_x, door.y)])
				done = true
			else:
				done = _to_seat(sp, [door, Vector2(aisle_x, door.y), Vector2(aisle_x, hall_rect.end.y + 8.0)])
			if done:
				slots[i] = null
				var gain := Game.shop_price(z)
				Game.earn(gain, true, "commerces")
				_text(zone_rects[z].get_center() + Vector2(0, -10), "+" + GameData.fmt(gain), C_TEAL)


func _door(i: int) -> Vector2:
	return Vector2(gate_x[i], plane_dock_y + 70.0 * plane_scale)


func _update_plane(i: int, delta: float) -> void:
	if i >= plane_x.size():
		return
	var pl: Jet = planes[i]
	match pl.state:
		JetState.ARRIVING:
			pl.y = move_toward(pl.y, plane_dock_y, 300.0 * delta)
			if is_equal_approx(pl.y, plane_dock_y):
				pl.state = JetState.DOCKED
				pl.timer = 0.0
				pl.onboard = 0
				pl.boarding = 0
				pl.seats = Game.plane_seats()
				pl.to_deplane = pl.seats
		JetState.DOCKED:
			pl.board_timer -= delta
			if pl.to_deplane > 0:
				# Descente des voyageurs, ralentie si le trottoir est bondé (pas assez de bus).
				pl.timer = 0.0
				if pl.board_timer <= 0.0 and curb.size() < GameData.CURB_MAX:
					_deplane(i)
					pl.to_deplane -= 1
					pl.board_timer = 0.18
				return
			pl.timer += delta
			if pl.board_timer <= 0.0 and pl.onboard + pl.boarding < pl.seats:
				var best := -1
				for s in hall_occupant.size():
					var o = hall_occupant[s]
					if o != null and (o as Pax).state == P.SEATED:
						best = s
						break
				if best >= 0:
					var p: Pax = hall_occupant[best]
					hall_occupant[best] = null
					p.state = P.TO_PLANE
					p.plane = i
					_walk(p, _boarding_path(p, i))
					pl.boarding += 1
					pl.board_timer = 0.18
			var full := pl.onboard >= pl.seats
			var waited := pl.timer > 25.0 and pl.onboard > 0 and pl.boarding == 0
			if (full or waited) and not pl.delayed:
				_depart(i)
		JetState.DEPARTING:
			pl.y -= 420.0 * delta
			if pl.y < -320.0:
				pl.state = JetState.AWAY
				pl.timer = Game.turnaround_time()
		JetState.AWAY:
			pl.timer -= delta
			if pl.timer <= 0.0:
				pl.state = JetState.ARRIVING
				pl.y = -320.0


## Chemin d'un passager assis vers l'avion i.
func _boarding_path(p: Pax, i: int) -> Array:
	var door := _door(i)
	var gx := _seat_gap_x(p.pos)
	return [Vector2(p.pos.x, p.pos.y - 14.0), Vector2(gx, p.pos.y - 14.0), Vector2(gx, corridor_y),
		Vector2(gate_x[i], corridor_y), door, Vector2(plane_x[i] + 8.0 * plane_scale, door.y)]


func _board(p: Pax) -> void:
	p.state = P.BOARDED
	var pl: Jet = planes[p.plane]
	pl.boarding -= 1
	pl.onboard += 1


func _depart(i: int) -> void:
	var pl: Jet = planes[i]
	var gain := pl.onboard * Game.ticket_price()
	Game.earn(gain)
	Game.stats["pax"] = int(Game.stats["pax"]) + pl.onboard
	Game.stats["flights"] = int(Game.stats["flights"]) + 1
	seats_flown += pl.seats
	var at := Vector2(plane_x[i], plane_dock_y)
	_text(at, "+" + GameData.fmt(gain), C_SAND)
	if _rng.randf() < GameData.GEM_CHANCE_PER_FLIGHT:
		Game.add_gems(1)
		_text(at + Vector2(0, 30), "+1 gemme", C_GEM)
	pl.state = JetState.DEPARTING


func _text(pos: Vector2, s: String, c: Color) -> void:
	texts.append({"pos": pos, "text": s, "t": 0.0, "color": c})


# --- Événements à toucher --------------------------------------------------

func _update_events(delta: float) -> void:
	for e in events:
		e["t"] += delta
	for e in events.filter(func(e): return e["t"] >= GameData.EVENT_TTL):
		_end_event(e)
	events = events.filter(func(e): return e["t"] < GameData.EVENT_TTL)
	event_timer -= delta
	if event_timer <= 0.0:
		event_timer = _rng.randf_range(GameData.EVENT_MIN_DELAY, GameData.EVENT_MAX_DELAY)
		if events.size() < 2:
			_spawn_event()


func _spawn_event() -> void:
	var kinds := ["vip", "bagage"]
	var docked := []
	for i in mini(planes.size(), plane_x.size()):
		var pl: Jet = planes[i]
		if pl.state == JetState.DOCKED and not pl.delayed:
			docked.append(i)
	if not docked.is_empty():
		kinds.append("retard")
	for e in events:
		kinds.erase(e["kind"])
	if kinds.is_empty():
		return
	var kind: String = kinds[_rng.randi() % kinds.size()]
	var e := {"kind": kind, "t": 0.0, "plane": -1}
	match kind:
		"vip", "bagage":
			e["pos"] = _event_pos(kind)
		"retard":
			var i: int = docked[_rng.randi() % docked.size()]
			(planes[i] as Jet).delayed = true
			e["plane"] = i
			e["pos"] = Vector2(plane_x[i], plane_dock_y + 10)
	events.append(e)


func _event_pos(kind: String) -> Vector2:
	if kind == "vip":
		return hall_rect.get_center() + Vector2(_rng.randf_range(-0.3, 0.3) * hall_rect.size.x, 10)
	var st: Dictionary = stations["checkin"]
	var o: Vector2 = st["origin"]
	# Sur le sol libre à côté de la file d'enregistrement.
	var side := 0.88 if Game.airport_def()["mirror"] else 0.12
	return Vector2(o.x + float(st["width"]) * side, o.y + 40)


func _end_event(e: Dictionary) -> void:
	var i: int = e["plane"]
	if i >= 0 and i < planes.size():
		(planes[i] as Jet).delayed = false


## Touche l'événement n° idx et donne la récompense. Renvoie true si c'est fait.
func claim_event(idx: int) -> bool:
	if idx < 0 or idx >= events.size():
		return false
	var e: Dictionary = events[idx]
	events.remove_at(idx)
	_end_event(e)
	var kind: String = e["kind"]
	var def: Dictionary = GameData.EVENTS[kind]
	if def.has("gem_chance") and _rng.randf() < float(def["gem_chance"]):
		Game.add_gems(int(def["gems"]))
		_text(e["pos"], "+%d gemmes" % int(def["gems"]), C_GEM)
	else:
		var gain := Game.event_coins(kind)
		Game.earn(gain, true, "evenements")
		_text(e["pos"], "+" + GameData.fmt(gain), C_SAND)
	events_claimed += 1
	return true


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_try_claim_at(event.position)


func _try_claim_at(pos: Vector2) -> bool:
	for i in events.size():
		if (events[i]["pos"] as Vector2).distance_to(pos) <= GameData.EVENT_RADIUS + 14.0:
			claim_event(i)
			accept_event()
			return true
	return false


# --- Dessin ----------------------------------------------------------------

func _draw() -> void:
	if size.x < 10.0 or not _laid_out():
		return
	var w := size.x
	var h := size.y
	# Pelouse + tarmac
	draw_rect(Rect2(0, 0, w, h), C_GRASS)
	draw_rect(Rect2(0, 0, w, apron_h + 8), C_TARMAC)
	for i in plane_x.size():
		_dashed_line(Vector2(plane_x[i], 0), Vector2(plane_x[i], apron_h), C_TARMAC_LINE, 3.0, 14.0)
	_draw_outside()
	# Terminal
	_rounded(terminal_rect.grow(6), C_WALL, 18)
	_rounded(terminal_rect, floor_color, 14)
	draw_rect(Rect2(entrance.x - 26, terminal_rect.end.y - 4, 52, 12), floor_color)
	draw_rect(Rect2(exit_door.x - 20, terminal_rect.end.y - 4, 40, 12), floor_color)
	_draw_corridor()
	_draw_interior()
	# Avions + passerelles
	for i in mini(planes.size(), plane_x.size()):
		_draw_plane(i)
	for b in buses:
		_draw_bus(b)
	for p in pax:
		_draw_pax(p)
	_draw_bus_labels()
	_draw_overlay()
	for e in events:
		_draw_event(e)
	for t in texts:
		var a := 1.0 - clampf((t["t"] - 0.8) / 0.6, 0.0, 1.0)
		var c: Color = t["color"]
		_label(t["pos"] + Vector2(1, 1), t["text"], 26, Color(0, 0, 0, 0.35 * a), true)
		_label(t["pos"], t["text"], 26, Color(c, a), true)


func _draw_interior() -> void:
	_draw_hall()
	_draw_station("checkin", "Enregistrement", C_TEAL)
	_draw_station("security", "Sûreté", Color("6c7ce0"))
	if stations.has("passport"):
		_draw_station("passport", "Passeports", accent)
	_draw_zones()


## Appelé après le dessin des passagers (surimpressions du mode plan).
func _draw_overlay() -> void:
	pass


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


## Trottoir, places de bus marquées au sol et voie de circulation.
func _draw_outside() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, road_y - 8, w, h - road_y + 8), C_ROAD)
	draw_rect(Rect2(0, road_y - 8, w, 22), Color("c9ced6"))
	_dashed_line(Vector2(0, lane_y + 22), Vector2(w, lane_y + 22), Color(1, 1, 1, 0.25), 2.0, 22.0)
	for kind in bays:
		var col := C_BUS_ARR if kind == "arr" else C_BUS_DEP
		for bay in bays[kind]:
			var x: float = bay["x"]
			var top := road_y + 14.0
			draw_line(Vector2(x - 25, top), Vector2(x - 25, top + 80), Color(1, 1, 1, 0.55), 2.0)
			draw_line(Vector2(x + 25, top), Vector2(x + 25, top + 80), Color(1, 1, 1, 0.55), 2.0)
			draw_rect(Rect2(x - 25, top, 50, 4), col)
	# Panneaux au-dessus des portes du terminal.
	_pill(Vector2(entrance.x, road_y + 4), "Départs", C_BUS_ARR.darkened(0.35))
	_pill(Vector2(exit_door.x, road_y + 4), "Arrivées", C_BUS_DEP.darkened(0.2))
	# Bus qui attendent d'entrer : embouteillage hors de l'écran.
	if pending.size() > 0:
		_pill(Vector2(34, lane_y - 30), "+%d bus" % pending.size(), C_CORAL)


func _pill(c: Vector2, text: String, col: Color) -> void:
	var fs := 13
	var sz := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	_rounded(Rect2(c.x - sz.x * 0.5 - 7, c.y - 9, sz.x + 14, 18), col, 9)
	_label(c, text, fs, Color.WHITE, true)


func _draw_bus(b: Bus) -> void:
	var col := C_BUS_ARR if b.kind == "arr" else C_BUS_DEP
	draw_set_transform(b.pos, b.ang)
	var L := BUS_LEN
	var W := BUS_W
	_rounded(Rect2(-L * 0.5 + 2, -W * 0.5 + 3, L, W), Color(0, 0, 0, 0.2), 8)
	_rounded(Rect2(-L * 0.5, -W * 0.5, L, W), col, 8)
	_rounded(Rect2(-L * 0.5 + 8, -W * 0.5 + 5, L - 24, W - 10), col.lightened(0.25), 4)
	for k in 5:
		draw_rect(Rect2(-L * 0.5 + 12 + k * 11, -W * 0.5 + 1, 7, 3), Color("3a4a5e"))
		draw_rect(Rect2(-L * 0.5 + 12 + k * 11, W * 0.5 - 4, 7, 3), Color("3a4a5e"))
	draw_rect(Rect2(L * 0.5 - 10, -W * 0.5 + 4, 6, W - 8), Color("3a4a5e"))
	draw_set_transform(Vector2.ZERO)


## Nombre de voyageurs à bord des bus garés.
func _draw_bus_labels() -> void:
	for b in buses:
		if b.state != BusState.PARKED:
			continue
		var c: Vector2 = b.pos + Vector2(0, 10)
		var txt := str(b.load)
		_rounded(Rect2(c.x - 16, c.y - 9, 32, 18), Color(0, 0, 0, 0.55), 9)
		_label(c, txt, 13, Color.WHITE, true)


## Couloir le long des portes, en haut du terminal.
func _draw_corridor() -> void:
	var t := terminal_rect
	_rounded(Rect2(t.position.x + 6, t.position.y + 4, t.size.x - 12, CORRIDOR_H - 6), floor_color.darkened(0.06), 8)
	for i in gate_x.size():
		var gx: float = gate_x[i]
		_rounded(Rect2(gx - 34, t.position.y + 4, 68, CORRIDOR_H - 6), accent, 6)
		_label(Vector2(gx, t.position.y + 4 + (CORRIDOR_H - 6) * 0.5), "Porte " + GATE_NAMES[i], 15, Color.WHITE, true)


func _draw_hall() -> void:
	var r := hall_rect
	_rounded(r, C_ZONE, 10)
	_label(r.position + Vector2(10, 22), "Salle d'embarquement", 18, Color("7a6f60"))
	for i in hall_seats.size():
		var s: Vector2 = hall_seats[i]
		_rounded(Rect2(s.x - 9, s.y - 8, 18, 16), Color("c9bfae"), 4)


func _draw_station(key: String, title: String, col: Color) -> void:
	var st: Dictionary = stations[key]
	var o: Vector2 = st["origin"]
	_label(Vector2(o.x + 4, o.y - 30), title, 18, Color("7a6f60"))
	var maxd: int = st["max"]
	var desks: Array = st["desks"]
	for i in maxd:
		var x := _desk_x(st, i, maxd)
		if i < desks.size():
			x = desks[i].x
			match key:
				"security":
					draw_rect(Rect2(x - 26, o.y - 10, 10, 34), Color("9aa6b8"))
					draw_rect(Rect2(x + 16, o.y - 10, 10, 34), Color("9aa6b8"))
					draw_rect(Rect2(x - 26, o.y - 14, 52, 6), col)
				"passport":
					_rounded(Rect2(x - 20, o.y - 12, 40, 22), col, 5)
					draw_rect(Rect2(x - 20, o.y + 10, 4, 14), Color("9aa6b8"))
					draw_rect(Rect2(x + 16, o.y + 10, 4, 14), Color("9aa6b8"))
				_:
					_rounded(Rect2(x - 24, o.y - 8, 48, 16), col, 5)
			draw_circle(Vector2(x, o.y - 16), 7, Color("2d3a4a"))
		else:
			_rounded(Rect2(x - 24, o.y - 8, 48, 16), Color(0, 0, 0, 0.07), 5)


func _draw_zones() -> void:
	for z in Game.zone_ids():
		if not zone_rects.has(z):
			continue
		var r: Rect2 = zone_rects[z]
		var open := Game.zone_open(z)
		var def: Dictionary = GameData.ZONES[z]
		_rounded(r, C_ZONE if open else Color("ddd6ca"), 10)
		_label(r.position + Vector2(10, 22), def["name"], 18, Color("7a6f60"))
		if open:
			_draw_zone_art(r, def["style"], def["color"])
		else:
			var c := r.get_center() + Vector2(0, -6)
			# Cadenas
			draw_arc(c + Vector2(0, -6), 9, PI, TAU, 16, Color("9a9184"), 4)
			_rounded(Rect2(c.x - 13, c.y - 6, 26, 20), Color("9a9184"), 4)


func _draw_zone_art(r: Rect2, style: String, col: Color) -> void:
	var c := r.get_center() + Vector2(0, 8)
	match style:
		"tables":
			for i in 2:
				draw_circle(c + Vector2(-30 + i * 60, 0), 14, col)
			_rounded(Rect2(r.position.x + 10, r.end.y - 22, r.size.x - 20, 12), col.darkened(0.3), 4)
		"rayons":
			for i in 3:
				_rounded(Rect2(r.position.x + 14 + i * (r.size.x - 28) / 3.0, r.position.y + 34, (r.size.x - 28) / 3.0 - 8, 10), col, 3)
			_rounded(Rect2(c.x - 22, r.end.y - 26, 44, 14), col.darkened(0.25), 4)
		"fauteuils":
			for i in 2:
				_rounded(Rect2(c.x - 50 + i * 60, c.y - 12, 40, 26), col, 8)
		"etals":
			var sw := (r.size.x - 28) / 3.0
			for i in 3:
				var x := r.position.x + 14 + i * sw
				for k in 4:
					draw_rect(Rect2(x + k * (sw - 8) / 4.0, r.position.y + 32, (sw - 8) / 4.0, 8),
						col if k % 2 == 0 else Color.WHITE)
				_rounded(Rect2(x, r.position.y + 42, sw - 8, 12), col.darkened(0.3), 3)
		"jeux":
			draw_circle(c + Vector2(-34, -4), 12, col)
			draw_circle(c + Vector2(0, 6), 9, col.lightened(0.3))
			draw_circle(c + Vector2(30, -6), 14, col.darkened(0.2))
			_rounded(Rect2(r.position.x + 10, r.end.y - 18, r.size.x - 20, 8), col.darkened(0.3), 4)


## Avion vu de dessus, nez vers le terminal. Dessiné dans un repère tourné
## (nez sur +x) puis mis à l'échelle de l'aéroport.
func _draw_plane(i: int) -> void:
	var pl: Jet = planes[i]
	var px: float = plane_x[i]
	var s := plane_scale
	if pl.state == JetState.AWAY:
		return
	draw_set_transform(Vector2(px, pl.y), PI * 0.5, Vector2(s, s))
	var body := Color("fbfbfd")
	var shade := Color("d9dee6")
	# Ailes
	draw_colored_polygon(PackedVector2Array([Vector2(10, -6), Vector2(-40, -92), Vector2(-62, -92), Vector2(-30, -6)]), shade)
	draw_colored_polygon(PackedVector2Array([Vector2(10, 6), Vector2(-40, 92), Vector2(-62, 92), Vector2(-30, 6)]), shade)
	# Moteurs
	_rounded(Rect2(-34, -58, 28, 12), Color("aab3c0"), 5)
	_rounded(Rect2(-34, 46, 28, 12), Color("aab3c0"), 5)
	# Empennage
	draw_colored_polygon(PackedVector2Array([Vector2(-118, -4), Vector2(-140, -34), Vector2(-150, -34), Vector2(-140, -4)]), accent)
	draw_colored_polygon(PackedVector2Array([Vector2(-118, 4), Vector2(-140, 34), Vector2(-150, 34), Vector2(-140, 4)]), accent)
	# Fuselage
	_rounded(Rect2(-150, -16, 270, 32), body, 16)
	draw_circle(Vector2(108, 0), 7, Color("3a4a5e"))
	# Sièges occupés (vue "radar" de la cabine)
	var n := pl.seats
	var per_row := int(ceil(n / 2.0))
	for k in n:
		var col := k % per_row
		var row := int(k / per_row)
		var sx := -120 + col * (200.0 / maxf(per_row, 1))
		var sy := -10 + row * 14
		draw_rect(Rect2(sx, sy, 6, 6), C_TEAL if k < pl.onboard else Color("e3e7ee"))
	draw_set_transform(Vector2.ZERO)
	# Passerelle télescopique quand l'avion est à quai
	if pl.state == JetState.DOCKED:
		var door := _door(i)
		var gx: float = gate_x[i]
		var jw := Color("c9ced6")
		draw_rect(Rect2(gx - 9, door.y - 9, 18, terminal_rect.position.y - door.y + 9), jw)
		draw_rect(Rect2(px + 12.0 * s, door.y - 9, gx - px - 12.0 * s, 18), jw)
		if pl.delayed:
			draw_rect(Rect2(gx - 9, door.y - 9, 18, 18), C_CORAL)


func _draw_pax(p: Pax) -> void:
	# Petit rebond quand le passager marche.
	var bob := Vector2(0, -absf(sin(p.phase)) * 2.0) if not p.path.is_empty() else Vector2.ZERO
	draw_circle(p.pos + Vector2(0, 2), 7, Color(0, 0, 0, 0.18))
	draw_circle(p.pos + bob, 7, p.color)
	draw_circle(p.pos + bob + Vector2(0, -2), 3, Color(1, 1, 1, 0.75))
	if p.arriving:
		draw_rect(Rect2(p.pos.x + 5, p.pos.y + bob.y - 1, 6, 7), Color("6b4a32"))


## Bulle à toucher : anneau qui pulse, cercle du temps restant et légende.
func _draw_event(e: Dictionary) -> void:
	var pos: Vector2 = e["pos"]
	var t: float = e["t"]
	var kind: String = e["kind"]
	var r := GameData.EVENT_RADIUS
	var col: Color = {"vip": Color("f2b632"), "retard": C_CORAL, "bagage": Color("8a5a3a")}[kind]
	var pulse := 1.0 + 0.08 * sin(t * 7.0)
	draw_circle(pos + Vector2(0, 3), r * pulse, Color(0, 0, 0, 0.2))
	draw_circle(pos, r * pulse, Color.WHITE)
	var left := 1.0 - t / GameData.EVENT_TTL
	draw_arc(pos, r * pulse - 3, -PI * 0.5, -PI * 0.5 + TAU * left, 32, col, 5, true)
	match kind:
		"vip":
			draw_circle(pos, r * 0.62, col)
			_label(pos, "VIP", 17, Color.WHITE, true)
		"retard":
			draw_circle(pos, r * 0.62, col)
			_label(pos, "!", 26, Color.WHITE, true)
		"bagage":
			draw_arc(pos + Vector2(0, -9), 6, PI, TAU, 12, col, 3)
			_rounded(Rect2(pos.x - 13, pos.y - 8, 26, 20), col, 4)
			draw_rect(Rect2(pos.x - 13, pos.y + 1, 26, 3), col.lightened(0.4))
	var caption: String = GameData.EVENTS[kind]["name"]
	var fs := 15
	var sz := _font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var cp := pos + Vector2(0, r + 14)
	_rounded(Rect2(cp.x - sz.x * 0.5 - 8, cp.y - 11, sz.x + 16, 22), Color(col, 0.95), 11)
	_label(cp, caption, fs, Color.WHITE, true)
