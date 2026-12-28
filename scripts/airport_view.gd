class_name AirportView
extends Control
## Vue de l'aéroport : simulation des passagers et dessin (images de l'atlas, voir art.gd).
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
const C_ROAD := Color("56616f")
const C_GRASS := Color("8fcf9a")
const C_GEM := Color("b58cff")
## Apparences des voyageurs dans l'atlas : 6 couleurs de vêtements × 4 visages.
const PAX_LOOKS := [
	"pax_0_0", "pax_0_1", "pax_0_2", "pax_0_3", "pax_1_0", "pax_1_1", "pax_1_2", "pax_1_3",
	"pax_2_0", "pax_2_1", "pax_2_2", "pax_2_3", "pax_3_0", "pax_3_1", "pax_3_2", "pax_3_3",
	"pax_4_0", "pax_4_1", "pax_4_2", "pax_4_3", "pax_5_0", "pax_5_1", "pax_5_2", "pax_5_3",
]
const GATE_NAMES := ["A", "B", "C", "D"]
const CORRIDOR_H := 30.0
const C_BUS_ARR := Color("ffd27d")
const C_BUS_DEP := Color("5b9bec")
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
	var look := 0              # indice dans PAX_LOOKS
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
var accent := C_CORAL

var play_time := 0.0
var texts: Array = []            # {pos, text, t, color}
var events: Array = []           # {kind, pos, t, plane}
var event_timer := 0.0
var events_claimed := 0
var seats_flown := 0             # sièges des avions partis (pour mesurer le remplissage)
var _rng := RandomNumberGenerator.new()
var cv: CanvasItem = self        # calque en cours de dessin
var _bg: Control                 # décor fixe, sous les éléments qui bougent
var wall := Color.WHITE          # couleurs de l'aéroport (Art.THEMES)
var hall_color := Color.WHITE
var seat_color := Color.WHITE


func _ready() -> void:
	_make_background()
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
	_redraw_background()


# --- Mise en page ----------------------------------------------------------

func _layout() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0 or h < 10.0:
		return
	var d := Game.airport_def()
	var th := Art.theme_of(Game.current_airport)
	wall = th["mur"]
	hall_color = th["moquette"]
	seat_color = th["siege"]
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
	_redraw_background()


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
	# Sur les grands écrans, les rangées s'écartent pour occuper la salle.
	var row_h := clampf((hall_rect.size.y - 58.0) / float(rows - 1), 26.0, 46.0)
	for r in rows:
		for c in cols:
			var sx := hall_rect.position.x + 26 + c * (hall_rect.size.x - 52) / float(cols - 1)
			var sy := hall_rect.position.y + 40 + r * row_h
			hall_seats.append(Vector2(sx, sy))
			hall_occupant.append(old_occ[hall_seats.size() - 1] if hall_seats.size() - 1 < old_occ.size() else null)
	# Postes : enregistrement (bas), sûreté et éventuellement passeports (milieu).
	var check_y := t.end.y - t.size.y * 0.205
	var sec_y := hall_rect.end.y + (check_y - hall_rect.end.y) * 0.44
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
	var step := 19.0 if per_row == 9 else 17.0
	# La tête de file reste près du poste : l'écartement ne ralentit pas le service.
	var head := (per_row - 1) * 7.0
	var row := int(i / per_row)
	var col := i % per_row
	var c := col if row % 2 == 0 else per_row - 1 - col
	var x := o.x + c * step - head
	return Vector2(x, o.y + row * 17.0)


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
	p.look = _rng.randi() % PAX_LOOKS.size()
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
				_go(n, desks[i] + Vector2(0, 24))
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
# Deux calques : le décor (_bg, redessiné seulement quand le plan change) et,
# par-dessus, ce qui bouge (redessiné à chaque image). `cv` est le calque en cours.

func _make_background() -> void:
	_bg = Control.new()
	_bg.show_behind_parent = true
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.draw.connect(_draw_background)
	add_child(_bg)


func _redraw_background() -> void:
	if _bg:
		_bg.queue_redraw()


func _draw_background() -> void:
	if size.x < 10.0 or not _laid_out():
		return
	cv = _bg
	var w := size.x
	var h := size.y
	Art.sol(cv, "herbe", Rect2(0, apron_h, w, h - apron_h))
	Art.sol(cv, "beton", Rect2(0, 0, w, apron_h + 2))
	cv.draw_rect(Rect2(0, apron_h + 2, w, 3), Color(0, 0, 0, 0.12))
	for i in plane_x.size():
		var px: float = plane_x[i]
		cv.draw_line(Vector2(px, 0), Vector2(px, apron_h - 5), C_TARMAC_LINE, 3.0)
		cv.draw_line(Vector2(px - 14, apron_h - 5), Vector2(px + 14, apron_h - 5), C_TARMAC_LINE, 3.0)
	_draw_outside()
	# Terminal : murs en relief et sol propre à l'aéroport.
	var t := terminal_rect
	Art.box(cv, t.grow_individual(8, 0, 8, 15), Color(0.1, 0.2, 0.12, 0.16), 20)
	Art.box(cv, t.grow_individual(7, 7, 7, 12), wall.darkened(0.3), 16)
	Art.box(cv, t.grow(7), wall, 16)
	Art.box(cv, t.grow(3), wall.lightened(0.22), 12)
	Art.sol(cv, Game.current_airport, t)
	cv.draw_rect(Rect2(t.position, Vector2(t.size.x, 7)), Color(0.3, 0.18, 0.09, 0.16))
	cv.draw_rect(Rect2(t.position, Vector2(6, t.size.y)), Color(0.3, 0.18, 0.09, 0.10))
	for x in [entrance.x, exit_door.x]:
		cv.draw_rect(Rect2(x - 26, t.end.y, 52, 13), Color("a9d5e2"))
		cv.draw_rect(Rect2(x - 26, t.end.y, 52, 4), Color("d3eef7"))
		Art.box(cv, Rect2(x - 22, t.end.y - 12, 44, 11), Color(0.25, 0.3, 0.38, 0.35), 3)
	_draw_corridor()
	_draw_interior()
	# Panneaux au-dessus des portes du terminal.
	Art.plate(cv, Vector2(entrance.x, road_y - 5), "Départs", Color("b07a1e"))
	Art.plate(cv, Vector2(exit_door.x, road_y - 5), "Arrivées", Color("3f77c9"))
	cv = self


func _draw() -> void:
	if size.x < 10.0 or not _laid_out():
		return
	cv = self
	for i in mini(planes.size(), plane_x.size()):
		_draw_plane(i)
	for i in gate_x.size():
		Art.plate(cv, Vector2(gate_x[i], terminal_rect.position.y - 7), "Porte " + GATE_NAMES[i], accent)
	for b in buses:
		_draw_bus(b)
	if pending.size() > 0:
		# Bus qui attendent d'entrer : embouteillage hors de l'écran.
		Art.plate(cv, Vector2(42, lane_y - 32), "+%d bus" % pending.size(), C_CORAL)
	# Du fond vers l'avant, pour que les voyageurs se recouvrent correctement.
	var order := PackedVector2Array()
	order.resize(pax.size())
	for i in pax.size():
		order[i] = Vector2(pax[i].pos.y, i)
	order.sort()
	for o in order:
		_draw_pax(pax[int(o.y)])
	_draw_above_pax()
	_draw_bus_labels()
	_draw_overlay()
	for e in events:
		_draw_event(e)
	for t in texts:
		var a := 1.0 - clampf((t["t"] - 0.8) / 0.6, 0.0, 1.0)
		Art.text(cv, t["pos"], t["text"], 25, Color(t["color"], a), true, Color(0.1, 0.16, 0.25, 0.85 * a))


func _draw_interior() -> void:
	_draw_hall()
	_draw_station("checkin", "Enregistrement")
	_draw_station("security", "Sûreté")
	if stations.has("passport"):
		_draw_station("passport", "Passeports")
	_draw_zones()
	# Plantes dans les coins libres du hall.
	var side := hall_rect.end.x - 10 if not mirror else hall_rect.position.x + 10
	Art.sprite(cv, "plante", Vector2(side, terminal_rect.end.y - 20))
	if not mirror:
		Art.sprite(cv, "plante", Vector2(side, stations["security"]["origin"].y - 44))


## Dessus des portiques : les voyageurs passent dessous.
func _draw_above_pax() -> void:
	for d in stations["security"]["desks"]:
		Art.sprite(cv, "portique_h", d + Vector2(0, -14))


## Appelé après le dessin des passagers (surimpressions du mode plan).
func _draw_overlay() -> void:
	pass


func _dashed_line(a: Vector2, b: Vector2, c: Color, width: float, dash: float) -> void:
	var d := a.distance_to(b)
	var dir := (b - a) / d
	var t := 0.0
	while t < d:
		cv.draw_line(a + dir * t, a + dir * minf(t + dash, d), c, width)
		t += dash * 2.0


## Trottoir, places de bus marquées au sol et voie de circulation.
func _draw_outside() -> void:
	var w := size.x
	var h := size.y
	cv.draw_rect(Rect2(0, road_y - 8, w, h - road_y + 8), C_ROAD)
	Art.sol(cv, "trottoir", Rect2(0, road_y - 8, w, 21))
	cv.draw_rect(Rect2(0, road_y + 13, w, 4), Color("a59f90"))
	cv.draw_rect(Rect2(0, road_y + 17, w, 5), Color(0, 0, 0, 0.14))
	_dashed_line(Vector2(0, lane_y + 22), Vector2(w, lane_y + 22), Color(1, 1, 1, 0.6), 3.0, 24.0)
	var taken := []
	for kind in bays:
		var col := C_BUS_ARR if kind == "arr" else C_BUS_DEP
		for bay in bays[kind]:
			var x: float = bay["x"]
			var top := road_y + 17.0
			taken.append(x)
			cv.draw_rect(Rect2(x - 25, top, 50, 77), Color(1, 1, 1, 0.05))
			cv.draw_line(Vector2(x - 25, top), Vector2(x - 25, top + 77), Color(1, 1, 1, 0.65), 2.5)
			cv.draw_line(Vector2(x + 25, top), Vector2(x + 25, top + 77), Color(1, 1, 1, 0.65), 2.5)
			cv.draw_rect(Rect2(x - 25, top, 50, 4), col)
	# Arbres sur le trottoir, là où ils ne gênent ni les bus ni les portes.
	var tree: String = Art.theme_of(Game.current_airport)["arbre"]
	var tx := 24.0
	while tx < w - 10.0:
		var free := absf(tx - entrance.x) > 70.0 and absf(tx - exit_door.x) > 70.0
		for x in taken:
			free = free and absf(tx - x) > 46.0
		if free:
			Art.sprite(cv, tree, Vector2(tx, road_y + 7), Color.WHITE, 0.72)
			tx += 92.0
		else:
			tx += 12.0


func _draw_bus(b: Bus) -> void:
	var col := C_BUS_ARR if b.kind == "arr" else C_BUS_DEP
	cv.draw_set_transform(b.pos, b.ang)
	Art.tinted(cv, "bus", Vector2.ZERO, col)
	cv.draw_set_transform(Vector2.ZERO)


## Nombre de voyageurs à bord des bus garés.
func _draw_bus_labels() -> void:
	for b in buses:
		if b.state != BusState.PARKED:
			continue
		var c: Vector2 = b.pos + Vector2(0, 30)
		Art.box(cv, Rect2(c.x - 20, c.y - 11, 40, 22), Color("1c2a3c"), 11)
		Art.text(cv, c, str(b.load), 15, Color.WHITE, true)


## Couloir le long des portes, en haut du terminal.
func _draw_corridor() -> void:
	var t := terminal_rect
	Art.box(cv, Rect2(t.position.x + 6, t.position.y + 9, t.size.x - 12, CORRIDOR_H - 9), Color(wall.darkened(0.12), 0.32), 6)
	var x := t.position.x + 24.0
	while x < t.end.x - 16.0:
		var c := Vector2(x, t.position.y + 9 + (CORRIDOR_H - 9) * 0.5)
		cv.draw_polyline(PackedVector2Array([c + Vector2(-3, -5), c + Vector2(3, 0), c + Vector2(-3, 5)]), Color(wall.darkened(0.25), 0.55), 2.2, true)
		x += 34.0


func _draw_hall() -> void:
	var r := hall_rect
	Art.box(cv, r.grow(2), wall.darkened(0.18), 6)
	Art.sol(cv, "moquette", r, hall_color)
	cv.draw_rect(r.grow(-5), Color(1, 1, 1, 0.22), false, 2.0)
	for s in hall_seats:
		Art.tinted(cv, "siege", s + Vector2(0, 2), seat_color)
	Art.tag(cv, r.position + Vector2(8, 6), "Salle d'embarquement")


func _draw_station(key: String, title: String) -> void:
	var st: Dictionary = stations[key]
	var o: Vector2 = st["origin"]
	var maxd: int = st["max"]
	var desks: Array = st["desks"]
	if key == "checkin":
		var tw := Art.text_w(title, 14) + 16.0
		Art.tag(cv, Vector2(o.x + float(st["width"]) - tw - 2 if mirror else o.x, o.y - 11), title)
	else:
		Art.tag(cv, Vector2(o.x, o.y - 52), title)
	for i in range(desks.size(), maxd):
		var x := _desk_x(st, i, maxd)
		# Emplacement d'un futur poste, s'il ne touche pas un poste ouvert.
		if desks.all(func(d): return absf(d.x - x) > 54.0):
			Art.box(cv, Rect2(x - 24, o.y - 8, 48, 17), Color(0.3, 0.18, 0.09, 0.07), 5)
	for d in desks:
		match key:
			"security":
				Art.sprite(cv, "portique", d)
			"passport":
				_counter(d, accent, "comptoir", "agent2", 1.0, 1.0)
			_:
				_counter(d, C_TEAL, "comptoir", "agent", 1.0, 1.0)
	if key == "security":
		# Tapis à rayons X à gauche du premier portique, agent à droite du dernier.
		var first: Vector2 = desks[0]
		var last: Vector2 = desks[-1]
		if first.x - 62.0 > o.x:
			Art.sprite(cv, "tapis_x", first + Vector2(-46, 2), Color.WHITE, 0.85)
		if last.x + 50.0 < o.x + float(st["width"]):
			Art.sprite(cv, "agent2", last + Vector2(42, 0))


## Agent debout derrière son comptoir.
func _counter(p: Vector2, col: Color, sprite: String, who: String, scale: float, alpha: float) -> void:
	Art.sprite(cv, who, p + Vector2(0, -12) * scale, Color(1, 1, 1, alpha), scale)
	Art.tinted(cv, sprite, p, col, scale, alpha)


func _draw_zones() -> void:
	for z in Game.zone_ids():
		if not zone_rects.has(z):
			continue
		var r: Rect2 = zone_rects[z]
		var def: Dictionary = GameData.ZONES[z]
		if Game.zone_open(z):
			_draw_zone_room(r, z, 1.0)
			# Ouverture côté allée.
			var door := _zone_door(z)
			Art.sol(cv, _zone_floor(z)[0], Rect2(door.x - 5, door.y - 17, 10, 34), _zone_floor(z)[1])
		else:
			Art.box(cv, r, Color(0.3, 0.18, 0.09, 0.09), 9)
			cv.draw_rect(r.grow(-5), Color(0.3, 0.18, 0.09, 0.10), false, 2.0)
			Art.sprite(cv, "cadenas", r.get_center() + Vector2(0, -8), Color.WHITE, 0.8)
		Art.tag(cv, r.position + Vector2(5, 4), def["name"])


## Sol d'un commerce : [image, teinte].
func _zone_floor(z: String) -> Array:
	var def: Dictionary = GameData.ZONES[z]
	var col: Color = def["color"]
	match def["style"]:
		"tables":
			return ["bois", Color.WHITE]
		"rayons":
			return ["dalle", Color.WHITE.lerp(col, 0.16)]
		"fauteuils":
			return ["moquette", col.darkened(0.12).lerp(Color("8fa3b5"), 0.35)]
		"jeux":
			return ["mousse", Color.WHITE.lerp(col, 0.42)] if z == "jeux" else ["sable", Color.WHITE]
	return ["sable", Color.WHITE]


## Commerce meublé. Le mobilier s'adapte à la taille de la salle ; les places des
## clients (_shop_spot) et l'entrée restent dégagées.
func _draw_zone_room(r: Rect2, z: String, alpha: float) -> void:
	var def: Dictionary = GameData.ZONES[z]
	var col: Color = def["color"]
	var fl := _zone_floor(z)
	Art.room(cv, r, wall, fl[0], fl[1], alpha)
	var k := clampf(minf(r.size.y / 108.0, r.size.x / 165.0), 0.66, 1.0 if def["style"] in ["rayons", "etals"] else 1.25)
	var big := k > 0.9
	var white := Color(1, 1, 1, alpha)
	var at := func(fx: float, fy: float) -> Vector2: return r.position + Vector2(r.size.x * fx, r.size.y * fy)
	match def["style"]:
		"tables":
			for fx in [0.35, 0.65]:
				Art.tinted(cv, "table", at.call(fx, 0.50), col.lightened(0.15), k * 0.92, alpha)
			var bw := r.size.x * (0.5 if big else 0.34)
			var b: Vector2 = Vector2(r.position.x + 10, r.end.y - 21 * k)
			Art.sprite(cv, "cook", Vector2(b.x + bw * 0.8, b.y - 7 * k), white, k)
			Art.box(cv, Rect2(b.x, b.y, bw, 15 * k), Color(Color("7a4422"), alpha), 4)
			Art.box(cv, Rect2(b.x, b.y - 4 * k, bw, 14 * k), Color(Color("b06c3e"), alpha), 4)
			Art.sprite(cv, "bar_deco" if big else "vitrine", Vector2(b.x + bw * 0.5, b.y + (3 if big else 0) * k), white, k if big else 0.75)
		"rayons":
			for i in 3:
				Art.tinted(cv, "rayon", at.call(0.2 + i * 0.3, 0.42), col, k, alpha)
			Art.tinted(cv, "presentoir", at.call(0.5 if big else 0.24, 0.80), col.lightened(0.25), k, alpha)
			Art.sprite(cv, "vendeur", at.call(0.68 if big else 0.42, 0.80), white, k)
		"fauteuils":
			for fx in [0.27, 0.73]:
				Art.tinted(cv, "canape", at.call(fx, 0.55), col.lightened(0.12), k, alpha)
			Art.sprite(cv, "gueridon", at.call(0.5, 0.58), white, k)
			Art.sprite(cv, "plante", at.call(0.09, 0.82), white, k * 0.85)
			Art.sprite(cv, "plante", at.call(0.91, 0.30 if not big else 0.82), white, k * 0.85)
		"etals":
			Art.tinted(cv, "tapis", at.call(0.5, 0.78), col.darkened(0.1), k * 0.9, alpha)
			for i in 3:
				Art.tinted(cv, "etal", at.call(0.19 + i * 0.31, 0.50), [col, Color("1f9c91"), Color("5a69cf")][i], k, alpha)
		"jeux":
			if z == "surf":
				Art.sprite(cv, "surf", at.call(0.3, 0.56), white, k)
				Art.tinted(cv, "presentoir", at.call(0.74, 0.48), col, k, alpha)
				Art.sprite(cv, "vendeur", at.call(0.52, 0.42), white, k)
			else:
				Art.sprite(cv, "jeu_tobo", at.call(0.28, 0.58), white, k)
				Art.sprite(cv, "jeu_cubes", at.call(0.62, 0.45), white, k)
				Art.sprite(cv, "ballon", at.call(0.84, 0.72), white, k)


## Avion vu de dessus, nez vers le terminal.
func _draw_plane(i: int) -> void:
	var pl: Jet = planes[i]
	if pl.state == JetState.AWAY:
		return
	var s := plane_scale
	var at := Vector2(plane_x[i], pl.y)
	var livery: Color = [accent, Color("1f9c91"), Color("5a69cf"), Color("e29a1f")][i % 4]
	Art.sprite(cv, "avion_o", at, Color.WHITE, s)
	Art.sprite(cv, "avion_b", at, Color.WHITE, s)
	Art.sprite(cv, "avion_t", at, livery, s)
	# Hublots : ils s'allument à mesure que la cabine se remplit.
	var lit := int(round(20.0 * pl.onboard / maxf(pl.seats, 1)))
	for k in 20:
		var hy := 48.0 - int(k / 2) * 14.0
		var hx := -12.0 if k % 2 == 0 else 12.0
		cv.draw_rect(Rect2(at + Vector2(hx - 2.0, hy) * s, Vector2(4, 6.5) * s), Color("ffb52e") if k < lit else Color("6b87a8"))
	# Passerelle télescopique quand l'avion est à quai
	if pl.state == JetState.DOCKED:
		var door := _door(i)
		var gx: float = gate_x[i]
		var left := at.x + 13.0 * s
		var h := terminal_rect.position.y - 6.0 - door.y
		Art.box(cv, Rect2(gx - 5, door.y - 4, 19, h + 9), Color(0.05, 0.09, 0.15, 0.22), 5)
		Art.box(cv, Rect2(left, door.y - 9, gx - left + 9, 18), Color("d5dde8"), 4)
		Art.box(cv, Rect2(gx - 9, door.y - 9, 18, h + 9), Color("e6ebf2"), 4)
		cv.draw_rect(Rect2(left, door.y - 9, 4, 18), Color("8796ab"))
		var wy := door.y + 9.0
		while wy < door.y + h - 14.0:
			Art.box(cv, Rect2(gx - 5.5, wy, 11, 6), Color("9db7cf"), 2)
			wy += 11.0
		if pl.delayed:
			Art.box(cv, Rect2(gx - 9, door.y - 9, 18, 18), C_CORAL, 4)
			Art.sprite(cv, "ic_alerte", Vector2(gx, door.y), Color.WHITE, 0.5)


func _draw_pax(p: Pax) -> void:
	var walking := not p.path.is_empty()
	var pose := "_f0"
	if p.state == P.SEATED and not walking:
		pose = "_s"
	else:
		# De dos en montant et devant les guichets, de face sinon.
		var back := p.state == P.QUEUED or p.state == P.TO_DESK or p.state == P.SERVED
		if walking:
			var d: Vector2 = p.path[0] - p.pos
			back = d.y < -1.0 and absf(d.y) > absf(d.x) * 0.6
		var f := 0
		if walking:
			var s := sin(p.phase)
			f = 1 if s > 0.35 else (2 if s < -0.35 else 0)
		pose = ("_b" if back else "_f") + str(f)
	var at := p.pos + Vector2(0, -4)
	if walking:
		at.y -= absf(sin(p.phase)) * 1.5
	if p.arriving:
		Art.sprite(cv, "valise2", at + Vector2(10, 5))
	elif p.look % 3 == 0 and pose != "_s" and p.state != P.SHOPPING:
		Art.sprite(cv, "valise", at + Vector2(10, 5))
	Art.sprite(cv, PAX_LOOKS[p.look] + pose, at)


## Bulle à toucher : anneau qui pulse, cercle du temps restant et légende.
func _draw_event(e: Dictionary) -> void:
	var pos: Vector2 = e["pos"]
	var t: float = e["t"]
	var kind: String = e["kind"]
	var r := GameData.EVENT_RADIUS
	var col: Color = {"vip": Color("f2b632"), "retard": C_CORAL, "bagage": Color("a5673a")}[kind]
	var pulse := 1.0 + 0.08 * sin(t * 7.0)
	cv.draw_circle(pos + Vector2(2, 5), r * pulse, Color(0.1, 0.08, 0.05, 0.25), true, -1.0, true)
	cv.draw_circle(pos, r * pulse, Color.WHITE, true, -1.0, true)
	cv.draw_circle(pos, r * 0.72, col, true, -1.0, true)
	var left := 1.0 - t / GameData.EVENT_TTL
	cv.draw_arc(pos, r * pulse - 3, -PI * 0.5, -PI * 0.5 + TAU * left, 32, C_CORAL if kind == "vip" else col, 5, true)
	Art.sprite(cv, {"vip": "ic_couronne", "retard": "ic_alerte", "bagage": "ic_valise"}[kind], pos, Color.WHITE, 1.15)
	Art.plate(cv, pos + Vector2(0, r + 14), GameData.EVENTS[kind]["name"], col.darkened(0.12))
