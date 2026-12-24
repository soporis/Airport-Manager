class_name BuildView
extends AirportView
## Terminal en plan libre (à partir de la 3e ligne ouverte) : guichets, portiques,
## salles d'embarquement et commerces sont posés par le joueur sur une grille.
## Les passagers trouvent leur chemin avec un A* sur la grille ; avions, bus et
## événements fonctionnent comme dans les autres aéroports.

enum Cell { FREE, SOLID, WALK, LANE }

const QUEUE_CAP := 12
const LANE_WEIGHT := 4.0
const OFF_CORRIDOR_WEIGHT := 2.5
const C_OK := Color(0.2, 0.75, 0.45, 0.38)
const C_BAD := Color(0.9, 0.25, 0.2, 0.38)

var cs := 0.0                    # largeur d'une case en pixels (0 tant que pas de mise en page)
var ch := 0.0                    # hauteur d'une case
var csv := Vector2()             # taille d'une case (cs, ch) : la grille remplit tout le terminal
var gorig := Vector2()           # coin haut-gauche de la grille
var cells := PackedInt32Array()  # état de chaque case (Cell)
var astar := AStarGrid2D.new()
var objs: Array = []             # éléments posés : {d, k, type, cell, ...}
var seat_room: Array = []        # salle de chaque siège (parallèle à hall_seats)
var waiting: Array = []          # passagers dont le guichet ou le siège a disparu
var ent_cell := Vector2i()
var corridor: Dictionary = {}    # cases des couloirs de circulation (dessinés au sol)
var _corridor_gates := -1
var exit_cell := Vector2i()

# Mode plan
var edit_mode := false
var placing := ""                # élément en cours de pose
var moving = null                # élément en cours de déplacement
var selected = null              # élément touché en mode plan
var ghost := Vector2i()
var bar: PanelContainer
var bar_hint: Label
var bar_buttons: Array = []
var flash := ""                  # message temporaire dans la barre
var flash_t := 0.0


func _ready() -> void:
	_build_bar()
	super._ready()


func reset_sim() -> void:
	objs.clear()
	waiting.clear()
	seat_room.clear()
	placing = ""
	moving = null
	selected = null
	super.reset_sim()
	_update_bar()


func _laid_out() -> bool:
	return cs > 0.0 and not objs.is_empty()


# --- Grille ----------------------------------------------------------------

func _idx(c: Vector2i) -> int:
	return c.y * GameData.GRID_COLS + c.x


func _in_grid(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < GameData.GRID_COLS and c.y < GameData.GRID_ROWS


func cell_center(c: Vector2i) -> Vector2:
	return gorig + (Vector2(c) + Vector2(0.5, 0.5)) * csv


func cell_at(pos: Vector2) -> Vector2i:
	var c := Vector2i(floori((pos.x - gorig.x) / cs), floori((pos.y - gorig.y) / ch))
	return c.clamp(Vector2i.ZERO, Vector2i(GameData.GRID_COLS - 1, GameData.GRID_ROWS - 1))


func _type(k: String) -> String:
	if GameData.ZONES.has(k):
		return "zone"
	return GameData.BUILD_ITEMS[k]["kind"]


## Cases occupées par un élément posé en (x, y) : [[case, état], ...].
func footprint(k: String, at: Vector2i) -> Array:
	var out := []
	var fp := GameData.item_footprint(k)
	var t := _type(k)
	for dy in fp.y:
		for dx in fp.x:
			var c := at + Vector2i(dx, dy)
			var st := Cell.SOLID
			if t == "desk":
				st = Cell.WALK if dy == 0 else (Cell.SOLID if dy == 1 else Cell.LANE)
			elif t == "room" or t == "zone":
				st = Cell.WALK if dy == fp.y - 1 else Cell.SOLID
			out.append([c, st])
	return out


## Cases réservées en permanence : allée des portes (rangée du haut), entrée et sortie.
func _base_cells() -> PackedInt32Array:
	var a := PackedInt32Array()
	a.resize(GameData.GRID_COLS * GameData.GRID_ROWS)
	a.fill(Cell.FREE)
	for x in GameData.GRID_COLS:
		a[_idx(Vector2i(x, 0))] = Cell.WALK
	for c in [ent_cell, exit_cell]:
		for dx in [-1, 0]:
			for dy in [0, -1]:
				a[_idx(c + Vector2i(dx, dy))] = Cell.WALK
	return a


func _cells_without(skip) -> PackedInt32Array:
	var a := _base_cells()
	for o in objs:
		if o == skip:
			continue
		for fc in footprint(o["k"], o["cell"]):
			a[_idx(fc[0])] = fc[1]
	return a


## L'élément k peut-il être posé en `at` (en ignorant l'élément `skip`, qu'on déplace) ?
## Il faut que les cases soient libres et que tout reste accessible depuis l'entrée.
func can_place(k: String, at: Vector2i, skip = null) -> bool:
	var a := _cells_without(skip)
	var fpc := footprint(k, at)
	for fc in fpc:
		if not _in_grid(fc[0]) or a[_idx(fc[0])] != Cell.FREE:
			return false
	for fc in fpc:
		a[_idx(fc[0])] = fc[1]
	# Accessibilité : parcours en largeur depuis l'entrée.
	var seen := PackedByteArray()
	seen.resize(a.size())
	var todo: Array = [ent_cell]
	seen[_idx(ent_cell)] = 1
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = c + d
			if _in_grid(n) and seen[_idx(n)] == 0 and a[_idx(n)] != Cell.SOLID:
				seen[_idx(n)] = 1
				todo.append(n)
	if seen[_idx(exit_cell)] == 0 or seen[_idx(Vector2i(0, 0))] == 0:
		return false
	var all := []
	for o in objs:
		if o != skip:
			all.append([o["k"], o["cell"]])
	all.append([k, at])
	for it in all:
		for need in _access_groups(it[0], it[1]):
			var ok := false
			for c in need:
				if seen[_idx(c)] == 1:
					ok = true
					break
			if not ok:
				return false
	return true


## Groupes de cases dont au moins une doit être accessible (sortie et file d'un guichet,
## devant de porte d'une salle).
func _access_groups(k: String, at: Vector2i) -> Array:
	var t := _type(k)
	var fp := GameData.item_footprint(k)
	if t == "desk":
		return [[at, at + Vector2i(1, 0)], [at + Vector2i(0, 4), at + Vector2i(1, 4)]]
	if t == "room" or t == "zone":
		var g := []
		for dx in fp.x:
			g.append(at + Vector2i(dx, fp.y - 1))
		return [g]
	return []


## Premier emplacement valide pour k (guichets plutôt en bas, salles plutôt en haut).
func find_spot(k: String, skip = null) -> Variant:
	var fp := GameData.item_footprint(k)
	var ys := range(1, GameData.GRID_ROWS - fp.y + 1)
	if _type(k) == "desk":
		ys.reverse()
	var xs := range(0, GameData.GRID_COLS - fp.x + 1)
	if mirror:
		xs.reverse()
	for y in ys:
		for x in xs:
			if can_place(k, Vector2i(x, y), skip):
				return Vector2i(x, y)
	return null


# --- Mise en page ----------------------------------------------------------

func _layout_interior() -> void:
	var t := terminal_rect
	var top := t.position.y + CORRIDOR_H + 2.0
	cs = (t.size.x - 8.0) / GameData.GRID_COLS
	ch = (t.end.y - 4.0 - top) / GameData.GRID_ROWS
	csv = Vector2(cs, ch)
	var gw := cs * GameData.GRID_COLS
	gorig = Vector2(t.position.x + 4.0, top)
	var rows := GameData.GRID_ROWS
	# Entrée (départs) et sortie (arrivées) : chacune sur 2 cases au bas du terminal.
	var ex := GameData.GRID_COLS - 5 if mirror else 5
	var en := 6 if mirror else GameData.GRID_COLS - 6
	ent_cell = Vector2i(en, rows - 1)
	exit_cell = Vector2i(ex, rows - 1)
	entrance = Vector2(gorig.x + en * cs, t.end.y - 2)
	exit_door = Vector2(gorig.x + ex * cs, t.end.y - 2)
	aisle_x = exit_door.x
	hall_rect = Rect2(gorig, Vector2(gw, ch * rows))
	chain = ["checkin", "security"]
	if Game.airport_def()["passport"]:
		chain.append("passport")
	_layout_gates()
	_layout_bays()
	_migrate_zones()
	_apply_layout()
	if bar:
		bar.position = Vector2((size.x - bar.size.x) * 0.5, road_y + 18.0)


func _rebuild_desks() -> void:
	if cs <= 0.0:
		return
	_layout_gates()
	if gate_x.size() != _corridor_gates and not cells.is_empty():
		_compute_corridors()
	_layout_bays()


## Commerces déjà ouverts sans emplacement (anciennes sauvegardes) : posés automatiquement.
func _migrate_zones() -> void:
	for z in Game.zone_ids():
		if Game.zone_open(z) and Game.build_count(z) == 0:
			objs.clear()
			_sync_objs()
			var spot = find_spot(z)
			if spot != null:
				Game.place_item(z, spot.x, spot.y, true)


## Crée ou met à jour les éléments d'exécution à partir du plan sauvegardé.
func _sync_objs() -> Array:
	var lay := Game.layout()
	var keep := []
	var removed := []
	for o in objs:
		var still := false
		for e in lay:
			if is_same(e, o["d"]):
				still = true
				break
		if still:
			keep.append(o)
		else:
			removed.append(o)
	for e in lay:
		var found := false
		for o in keep:
			if is_same(o["d"], e):
				found = true
				break
		if not found:
			var k: String = e["k"]
			keep.append({"d": e, "k": k, "type": _type(k), "queue": [], "busy": null})
	objs = keep
	for o in objs:
		o["cell"] = Vector2i(int(o["d"]["x"]), int(o["d"]["y"]))
		_geometry(o)
	return removed


func _geometry(o: Dictionary) -> void:
	var at: Vector2i = o["cell"]
	var sz := GameData.item_size(o["k"])
	match o["type"]:
		"desk":
			var body := Rect2(gorig + Vector2(at.x, at.y + 1) * csv, Vector2(2, 1) * csv)
			o["rect"] = body
			var cx := body.get_center().x
			var bb := body.end.y
			var ey := body.position.y - ch * 0.5
			if o["k"] == "security":
				o["front"] = Vector2(cx, bb + 12.0)
				o["pass"] = [Vector2(cx, ey)]
			else:
				o["front"] = Vector2(cx - cs * 0.5, bb + 12.0)
				o["pass"] = [Vector2(cx + cs * 0.5, bb + 4.0), Vector2(cx + cs * 0.5, ey)]
			o["tail"] = at + Vector2i(0, 4)
		"room", "zone":
			var r := Rect2(gorig + Vector2(at) * csv, Vector2(sz) * csv)
			o["rect"] = r
			o["door"] = Vector2(r.get_center().x, r.end.y)
			o["front"] = at + Vector2i(int(sz.x / 2), sz.y)
			if o["type"] == "room":
				var seats := []
				var n: int = GameData.BUILD_ITEMS[o["k"]]["seats"]
				var per := int(n / 2)
				for row in 2:
					for c in per:
						seats.append(Vector2(r.position.x + 18.0 + c * (r.size.x - 36.0) / maxf(1, per - 1),
							r.position.y + 30.0 + row * 24.0))
				o["seats"] = seats
		_:
			o["rect"] = Rect2(gorig + Vector2(at) * csv, Vector2(sz) * csv)


## Applique le plan : grille, chemins, sièges, commerces, et replace les passagers concernés.
func _apply_layout() -> void:
	if cs <= 0.0:
		return
	var removed := _sync_objs()
	cells = _cells_without(null)
	astar.region = Rect2i(0, 0, GameData.GRID_COLS, GameData.GRID_ROWS)
	astar.cell_size = csv
	astar.offset = gorig + csv * 0.5
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for y in GameData.GRID_ROWS:
		for x in GameData.GRID_COLS:
			var c := Vector2i(x, y)
			match cells[_idx(c)]:
				Cell.SOLID:
					astar.set_point_solid(c, true)
				Cell.LANE:
					astar.set_point_weight_scale(c, LANE_WEIGHT)
	# Passagers d'un guichet vendu : ils iront à un autre guichet du même type.
	for o in removed:
		if o["type"] == "desk":
			var lost: Array = o["queue"].duplicate()
			if o["busy"] != null:
				lost.append(o["busy"])
			for p in lost:
				_orphan(p, o["k"])
	# Sièges : un passager garde sa place si son siège existe toujours au même endroit.
	var old_seats := hall_seats.duplicate()
	var old_occ := hall_occupant.duplicate()
	hall_seats.clear()
	hall_occupant.clear()
	seat_room.clear()
	for o in objs:
		if o["type"] == "room":
			for s in o["seats"]:
				hall_seats.append(s)
				hall_occupant.append(null)
				seat_room.append(o)
	for i in old_occ.size():
		var p = old_occ[i]
		if p == null:
			continue
		var j := hall_seats.find(old_seats[i])
		if j >= 0:
			hall_occupant[j] = p
			p.seat = j
			p.obj = seat_room[j]
		else:
			_orphan(p, "seat")
	# Commerces posés.
	zone_rects.clear()
	for o in objs:
		if o["type"] == "zone":
			zone_rects[o["k"]] = o["rect"]
			if not zone_slots.has(o["k"]):
				zone_slots[o["k"]] = [null, null, null, null]
	_reroute_all()
	_compute_corridors()
	queue_redraw()


func _orphan(p: Pax, need: String) -> void:
	p.obj = null
	p.seat = -1
	p.state = P.QUEUED
	p.shop = need  # besoin : type de guichet, ou "seat"
	p.path = []
	if not waiting.has(p):
		waiting.append(p)


func _obj_for_zone(z: String):
	for o in objs:
		if o["k"] == z:
			return o
	return null


func _desks(k: String) -> Array:
	return objs.filter(func(o): return o["k"] == k)


## Après un changement de plan, chacun recalcule son chemin.
func _reroute_all() -> void:
	for o in objs:
		if o["type"] == "desk":
			var q: Array = o["queue"]
			for i in q.size():
				var p: Pax = q[i]
				p.path = _route(p.pos, o["tail"]) + [_spot(o, i)]
			if o["busy"] != null:
				var b: Pax = o["busy"]
				b.path = [o["front"]]
	for p in pax:
		if waiting.has(p):
			continue
		match p.state:
			P.TO_SEAT:
				if p.seat >= 0:
					p.path = _room_in(seat_room[p.seat], p.pos) + [hall_seats[p.seat]]
			P.SEATED:
				if p.seat >= 0 and p.pos.distance_to(hall_seats[p.seat]) > 1.0:
					p.path = _room_in(seat_room[p.seat], p.pos) + [hall_seats[p.seat]]
			P.TO_SHOP, P.SHOPPING:
				var zo = _obj_for_zone(p.shop)
				if zo != null:
					var spot := _shop_spot(p.shop, p.slot)
					if p.pos.distance_to(spot) > 1.0:
						p.path = _room_in(zo, p.pos) + [spot]
			P.TO_EXIT:
				if p.pos.y < gorig.y + ch * GameData.GRID_ROWS - 2.0:
					_to_exit(p, [])
			P.TO_PLANE:
				if p.pos.y > gorig.y and p.plane < gate_x.size():
					p.path = _gate_path(p.pos, p.plane)


## Couloirs : cases par lesquelles passent les trajets principaux des voyageurs
## (entrée → enregistrement → sûreté → passeports → salles et commerces → portes,
## et portes → commerces → sortie). Ils sont dessinés au sol.
func _compute_corridors() -> void:
	corridor.clear()
	_corridor_gates = gate_x.size()
	if cells.is_empty():
		return
	var gates := []
	for i in gate_x.size():
		gates.append(Vector2i(_gate_col(i), 0))
	var stage_in := {}   # type de guichet -> cases d'arrivée (bas des files)
	var stage_out := {}  # type de guichet -> cases de sortie
	for k in chain:
		stage_in[k] = []
		stage_out[k] = []
	var fronts := []
	var shops := []
	for o in objs:
		match o["type"]:
			"desk":
				if stage_in.has(o["k"]):
					stage_in[o["k"]].append(o["tail"])
					stage_out[o["k"]].append(o["cell"] + Vector2i(0 if o["k"] == "security" else 1, 0))
			"room":
				fronts.append(o["front"])
			"zone":
				fronts.append(o["front"])
				shops.append(o["front"])
	var pairs := []
	for c in stage_in.get("checkin", []):
		pairs.append([ent_cell, c])
	for i in chain.size() - 1:
		pairs += _link(stage_out[chain[i]], stage_in[chain[i + 1]])
	pairs += _link(stage_out.get(chain.back(), []), fronts)
	pairs += _link(fronts, gates)
	for g in gates:
		pairs.append([g, exit_cell])
	pairs += _link(gates, shops)
	for f in shops:
		pairs.append([f, exit_cell])
	# Les trajets réutilisent les couloirs déjà tracés : on obtient un réseau net.
	var ca := AStarGrid2D.new()
	ca.region = astar.region
	ca.cell_size = astar.cell_size
	ca.offset = astar.offset
	ca.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	ca.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	ca.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	ca.update()
	for y in GameData.GRID_ROWS:
		for x in GameData.GRID_COLS:
			var c := Vector2i(x, y)
			match cells[_idx(c)]:
				Cell.SOLID:
					ca.set_point_solid(c, true)
				Cell.LANE:
					ca.set_point_weight_scale(c, 6.0)
				_:
					ca.set_point_weight_scale(c, 1.0 if y > 0 else 0.6)
	for pr in pairs:
		for c in ca.get_id_path(pr[0], pr[1]):
			if cells[_idx(c)] != Cell.LANE:
				corridor[c] = true
				ca.set_point_weight_scale(c, 0.25)
	# Les voyageurs préfèrent marcher dans les couloirs.
	for y in GameData.GRID_ROWS:
		for x in GameData.GRID_COLS:
			var c := Vector2i(x, y)
			var st := cells[_idx(c)]
			if st == Cell.FREE or st == Cell.WALK:
				astar.set_point_weight_scale(c, 1.0 if corridor.has(c) or y == 0 else OFF_CORRIDOR_WEIGHT)
	queue_redraw()


## Paires (départ, arrivée) : chaque départ vers l'arrivée la plus proche, et chaque
## arrivée depuis le départ le plus proche.
func _link(from: Array, to: Array) -> Array:
	var out := []
	if from.is_empty() or to.is_empty():
		return out
	for a in from:
		out.append([a, _nearest(a, to)])
	for b in to:
		out.append([_nearest(b, from), b])
	return out


func _nearest(c: Vector2i, list: Array) -> Vector2i:
	var best: Vector2i = list[0]
	for o in list:
		var d: int = absi(o.x - c.x) + absi(o.y - c.y)
		if d < absi(best.x - c.x) + absi(best.y - c.y):
			best = o
	return best


# --- Chemins ---------------------------------------------------------------

## Case praticable la plus proche d'une position.
func _walkable_near(pos: Vector2) -> Vector2i:
	var c := cell_at(pos)
	if not astar.is_point_solid(c):
		return c
	for r in range(1, GameData.GRID_COLS):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var n := c + Vector2i(dx, dy)
				if _in_grid(n) and not astar.is_point_solid(n):
					return n
	return c


## Chemin praticable (points en pixels) d'une position vers une case.
func _route(from: Vector2, to: Vector2i) -> Array:
	var fc := _walkable_near(from)
	var pts := astar.get_point_path(fc, to)
	if pts.is_empty():
		return [cell_center(to)]
	var out: Array = []
	for i in pts.size():
		if i > 0 and i < pts.size() - 1:
			var d0 := (pts[i] - pts[i - 1]).normalized()
			var d1 := (pts[i + 1] - pts[i]).normalized()
			if d0.is_equal_approx(d1):
				continue
		out.append(pts[i])
	if out.size() > 1:
		out.pop_front()
	return out


func _room_in(o: Dictionary, from: Vector2) -> Array:
	var door: Vector2 = o["door"]
	return _route(from, o["front"]) + [door + Vector2(0, 6), door + Vector2(0, -12)]


func _room_out(o: Dictionary) -> Array:
	var door: Vector2 = o["door"]
	return [door + Vector2(0, -12), door + Vector2(0, ch * 0.5)]


func _gate_col(i: int) -> int:
	return clampi(floori((gate_x[i] - gorig.x) / cs), 0, GameData.GRID_COLS - 1)


func _gate_path(from: Vector2, i: int) -> Array:
	var door := _door(i)
	return _route(from, Vector2i(_gate_col(i), 0)) + [Vector2(gate_x[i], corridor_y), door,
		Vector2(plane_x[i] + 8.0 * plane_scale, door.y)]


## Place n° i dans la file d'un guichet (serpentin de 3 de large).
func _spot(o: Dictionary, i: int) -> Vector2:
	var r: Rect2 = o["rect"]
	var row := int(i / 3)
	var col := i % 3
	if row % 2 == 1:
		col = 2 - col
	return Vector2(r.get_center().x + (col - 1) * 16.0, r.end.y + 24.0 + row * minf(15.0, (ch * 3.0 - 30.0) / 3.0))


# --- Simulation ------------------------------------------------------------

## Guichet du type k avec la file la plus courte, ou null si tous sont pleins.
func _pick_desk(k: String):
	var best = null
	var best_n := QUEUE_CAP
	for o in objs:
		if o["k"] != k:
			continue
		var n: int = o["queue"].size() + (1 if o["busy"] != null else 0)
		if o["queue"].size() < QUEUE_CAP and (best == null or n < best_n):
			best = o
			best_n = n
	return best


func _can_take_departing() -> bool:
	if _pick_desk("checkin") == null:
		return false
	var n := 0
	for p in pax:
		if not p.arriving:
			n += 1
	return n < Game.max_pax_in_terminal()


func _enter_departing(p: Pax) -> void:
	var o = _pick_desk("checkin")
	var before := [Vector2(entrance.x, road_y), Vector2(entrance.x, entrance.y - 10.0)]
	if o == null:
		p.pos = before[1]
		_orphan(p, "checkin")
		return
	_join_queue(p, o, before)


func _join_queue(p: Pax, o: Dictionary, before: Array) -> void:
	var q: Array = o["queue"]
	q.append(p)
	p.obj = o
	p.shop = ""
	p.state = P.WALK_QUEUE
	var start: Vector2 = before.back() if not before.is_empty() else p.pos
	_walk(p, before + _route(start, o["tail"]) + [_spot(o, q.size() - 1)])


func _refresh_desk_queue(o: Dictionary) -> void:
	var q: Array = o["queue"]
	for i in q.size():
		var p: Pax = q[i]
		var spot := _spot(o, i)
		if p.state == P.WALK_QUEUE and p.path.size() > 1:
			p.path[p.path.size() - 1] = spot
		else:
			_go(p, spot)


func _update_terminal(delta: float) -> void:
	var svc := Game.val("desk_speed")
	for o in objs:
		if o["type"] == "desk":
			_update_desk(o, svc if o["k"] == "checkin" else svc * 0.9, delta)
	_update_shops(delta)
	# Passagers sans guichet ou sans siège : on leur en cherche un.
	for p in waiting.duplicate():
		var need: String = p.shop
		if need == "seat":
			if _to_seat(p, []):
				waiting.erase(p)
		else:
			var o = _pick_desk(need)
			if o != null:
				waiting.erase(p)
				_join_queue(p, o, [])


func _update_desk(o: Dictionary, service: float, delta: float) -> void:
	var q: Array = o["queue"]
	if o["busy"] == null:
		if q.size() > 0 and (q[0] as Pax).state == P.QUEUED:
			var n: Pax = q.pop_front()
			o["busy"] = n
			n.state = P.TO_DESK
			n.timer = service
			_go(n, o["front"])
			_refresh_desk_queue(o)
		return
	var sp: Pax = o["busy"]
	if sp.state == P.TO_DESK and sp.path.is_empty():
		sp.state = P.SERVED
	if sp.state == P.SERVED:
		sp.timer -= delta
		if sp.timer <= 0.0 and _leave_desk(o, sp):
			o["busy"] = null


func _leave_desk(o: Dictionary, p: Pax) -> bool:
	var idx := chain.find(o["k"])
	var out: Array = o["pass"]
	if idx >= 0 and idx < chain.size() - 1:
		var nxt = _pick_desk(chain[idx + 1])
		if nxt == null:
			return false  # étape suivante pleine : le passager attend au guichet
		_join_queue(p, nxt, out.duplicate())
		return true
	if _try_shop(p, out.duplicate()):
		return true
	return _to_seat(p, out.duplicate())


func _try_shop(p: Pax, before: Array) -> bool:
	var zones := Game.open_zones().filter(func(z): return zone_slots.has(z))
	if zones.is_empty() or _rng.randf() >= Game.val("shop_chance"):
		return false
	var z: String = zones[_rng.randi() % zones.size()]
	var slots: Array = zone_slots[z]
	var free := slots.find(null)
	if free < 0:
		return false
	slots[free] = p
	p.shop = z
	p.slot = free
	p.state = P.TO_SHOP
	var start: Vector2 = before.back() if not before.is_empty() else p.pos
	_walk(p, before + _room_in(_obj_for_zone(z), start) + [_shop_spot(z, free)])
	return true


func _shop_spot(z: String, slot: int) -> Vector2:
	var r: Rect2 = zone_rects[z]
	return r.position + Vector2(r.size.x * (0.22 + 0.56 * (slot % 2)), r.size.y * (0.5 + 0.28 * int(slot / 2)))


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
	p.obj = seat_room[s]
	p.shop = ""
	p.state = P.TO_SEAT
	var start: Vector2 = before.back() if not before.is_empty() else p.pos
	_walk(p, before + _room_in(seat_room[s], start) + [hall_seats[s]])
	return true


func _update_shops(delta: float) -> void:
	for z in zone_slots:
		var slots: Array = zone_slots[z]
		var zo = _obj_for_zone(z)
		if zo == null:
			continue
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
			var done := false
			if sp.arriving:
				_to_exit(sp, _room_out(zo))
				done = true
			else:
				done = _to_seat(sp, _room_out(zo))
			if done:
				slots[i] = null
				var gain := Game.shop_price(z)
				Game.earn(gain, true, "commerces")
				_text(zone_rects[z].get_center() + Vector2(0, -10), "+" + GameData.fmt(gain), C_TEAL)


func _boarding_path(p: Pax, i: int) -> Array:
	var o = p.obj
	if o == null or not o.has("door"):
		return _gate_path(p.pos, i)
	var pts := _room_out(o)
	pts.insert(0, Vector2(p.pos.x, p.pos.y + 14.0))
	return pts + _gate_path(pts.back(), i)


func _deplane(i: int) -> void:
	var door := _door(i)
	var p := _new_pax(Vector2(plane_x[i] + 8.0 * plane_scale, door.y))
	p.arriving = true
	var pts := [door, Vector2(gate_x[i], corridor_y), cell_center(Vector2i(_gate_col(i), 0))]
	if _try_shop(p, pts):
		return
	_to_exit(p, pts)


func _to_exit(p: Pax, before: Array) -> void:
	var start: Vector2 = before.back() if not before.is_empty() else p.pos
	p.obj = null
	super._to_exit(p, before + _route(start, exit_cell))


func _event_pos(kind: String) -> Vector2:
	if kind == "vip" and not hall_seats.is_empty():
		return hall_seats[_rng.randi() % hall_seats.size()] + Vector2(0, -6)
	return Vector2(entrance.x + (-60.0 if mirror else 60.0), entrance.y - ch * 1.5)


# --- Pose, déplacement et vente -------------------------------------------

## Pose automatique au premier emplacement libre (utilisé par le test de simulation).
func auto_place(k: String) -> bool:
	var spot = find_spot(k)
	if spot == null:
		return false
	if Game.place_item(k, spot.x, spot.y).is_empty():
		return false
	_apply_layout()
	return true


func start_place(k: String) -> void:
	selected = null
	moving = null
	placing = k
	var spot = find_spot(k)
	ghost = spot if spot != null else _clamp_ghost(k, cell_at(hall_rect.get_center()))
	_update_bar()


func cancel_edit() -> void:
	placing = ""
	moving = null
	selected = null
	_update_bar()


func set_edit_mode(on: bool) -> void:
	edit_mode = on
	if not on:
		cancel_edit()
	_update_bar()
	queue_redraw()


func _ghost_kind() -> String:
	return placing if placing != "" else (moving["k"] if moving != null else "")


func _clamp_ghost(k: String, c: Vector2i) -> Vector2i:
	var fp := GameData.item_footprint(k)
	return c.clamp(Vector2i(0, 1), Vector2i(GameData.GRID_COLS - fp.x, GameData.GRID_ROWS - fp.y))


## Le doigt désigne le centre de l'élément (sa partie visible, pas la file).
func _ghost_from(pos: Vector2, k: String) -> Vector2i:
	var sz := GameData.item_size(k)
	var c := cell_at(pos)
	var off := Vector2i(int(sz.x / 2), 1 if _type(k) == "desk" else int(sz.y / 2))
	return _clamp_ghost(k, c - off)


func _ghost_ok() -> bool:
	var k := _ghost_kind()
	return k != "" and can_place(k, ghost, moving)


func _confirm() -> void:
	if placing != "":
		if not _ghost_ok():
			return
		if Game.place_item(placing, ghost.x, ghost.y).is_empty():
			_flash("Pas assez de pièces")
			return
		placing = ""
		_apply_layout()
	elif moving != null:
		if not _ghost_ok():
			return
		Game.move_item(moving["d"], ghost.x, ghost.y)
		moving = null
		_apply_layout()
	_update_bar()


func _start_move() -> void:
	if selected == null:
		return
	moving = selected
	selected = null
	ghost = moving["cell"]
	_update_bar()


func _sell() -> void:
	if selected == null:
		return
	var reason := Game.sell_block_reason(selected["d"])
	if reason != "":
		_flash(reason)
		return
	Game.sell_item(selected["d"])
	selected = null
	_apply_layout()
	_update_bar()


func obj_at(pos: Vector2):
	for o in objs:
		var r: Rect2 = o["rect"]
		if o["type"] == "desk":
			r = r.grow_individual(0, ch, 0, ch * 3.0)
		if r.has_point(pos):
			return o
	return null


func _gui_input(event: InputEvent) -> void:
	var press: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	var drag: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if not press and not drag:
		return
	var k := _ghost_kind()
	if k != "":
		ghost = _ghost_from(event.position, k)
		_update_bar()
		accept_event()
		return
	if not press:
		return
	if _try_claim_at(event.position):
		return
	if edit_mode:
		selected = obj_at(event.position)
		_update_bar()
		accept_event()


func _process(delta: float) -> void:
	super._process(delta)
	if flash_t > 0.0:
		flash_t -= delta
		if flash_t <= 0.0:
			flash = ""
			_update_bar()


func _flash(msg: String) -> void:
	flash = msg
	flash_t = 2.5
	_update_bar()


# --- Barre d'outils du mode plan ------------------------------------------

func _build_bar() -> void:
	bar = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.95)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	bar.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	bar.add_child(v)
	bar_hint = Label.new()
	bar_hint.add_theme_font_size_override("font_size", 17)
	bar_hint.add_theme_color_override("font_color", C_WALL)
	bar_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(bar_hint)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	for i in 3:
		var b := Button.new()
		b.add_theme_font_size_override("font_size", 19)
		b.custom_minimum_size = Vector2(150, 48)
		b.pressed.connect(_on_bar_button.bind(i))
		h.add_child(b)
		bar_buttons.append(b)
	bar.visible = false
	add_child(bar)


func _bar_actions() -> Array:
	if placing != "":
		return [["Annuler", "cancel"], ["Poser  " + GameData.fmt(Game.build_cost(placing)), "confirm"]]
	if moving != null:
		return [["Annuler", "cancel"], ["Poser ici", "confirm"]]
	if selected != null:
		var sell := "Vendre"
		var refund := Game.sell_refund(selected["d"])
		if refund >= 1.0:
			sell += "  +" + GameData.fmt(refund)
		return [["Déplacer", "move"], [sell, "sell"], ["Fermer", "cancel"]]
	return []


func _on_bar_button(i: int) -> void:
	var acts := _bar_actions()
	if i >= acts.size():
		return
	match acts[i][1]:
		"cancel":
			cancel_edit()
		"confirm":
			_confirm()
		"move":
			_start_move()
		"sell":
			_sell()


func _update_bar() -> void:
	if bar == null:
		return
	var acts := _bar_actions()
	bar.visible = not acts.is_empty() or flash != ""
	if placing != "":
		bar_hint.text = GameData.item_name(placing) + " : touchez le terminal pour choisir où"
	elif moving != null:
		bar_hint.text = "Touchez le nouvel emplacement"
	elif selected != null:
		bar_hint.text = GameData.item_name(selected["k"])
	else:
		bar_hint.text = ""
	if flash != "":
		bar_hint.text = flash
	for i in bar_buttons.size():
		var b: Button = bar_buttons[i]
		b.visible = i < acts.size()
		if b.visible:
			b.text = acts[i][0]
			b.disabled = false
			if acts[i][1] == "confirm":
				b.disabled = not _ghost_ok() or (placing != "" and Game.coins < Game.build_cost(placing))
	bar.reset_size()
	bar.position = Vector2((size.x - bar.size.x) * 0.5, road_y + 14.0)
	queue_redraw()


# --- Dessin ----------------------------------------------------------------

func _draw_interior() -> void:
	_draw_corridors()
	if edit_mode:
		var line := Color(0, 0, 0, 0.05)
		for x in GameData.GRID_COLS + 1:
			draw_line(gorig + Vector2(x * cs, 0), gorig + Vector2(x * cs, ch * GameData.GRID_ROWS), line, 1.0)
		for y in GameData.GRID_ROWS + 1:
			draw_line(gorig + Vector2(0, y * ch), gorig + Vector2(cs * GameData.GRID_COLS, y * ch), line, 1.0)
		for c in [ent_cell, exit_cell]:
			draw_rect(Rect2(gorig + Vector2(c.x - 1, c.y - 1) * csv, Vector2(2, 2) * csv), Color(accent, 0.12))
	for o in objs:
		if o == moving:
			continue
		_draw_obj(o, 1.0)
	if selected != null:
		var r: Rect2 = selected["rect"]
		if selected["type"] == "desk":
			r = r.grow_individual(0, ch, 0, ch * 3.0)
		draw_rect(r.grow(3), accent, false, 3.0)


## Couloirs au sol : bande plus foncée, bords marqués et pointillés au centre.
func _draw_corridors() -> void:
	var fill := floor_color.darkened(0.07)
	var edge := floor_color.darkened(0.16)
	for c in corridor:
		draw_rect(Rect2(gorig + Vector2(c) * csv, csv), fill)
	for c in corridor:
		var r := Rect2(gorig + Vector2(c) * csv, csv)
		var dirs := [[Vector2i.LEFT, r.position, Vector2(r.position.x, r.end.y)],
			[Vector2i.RIGHT, Vector2(r.end.x, r.position.y), r.end],
			[Vector2i.UP, r.position, Vector2(r.end.x, r.position.y)],
			[Vector2i.DOWN, Vector2(r.position.x, r.end.y), r.end]]
		for d in dirs:
			var n: Vector2i = c + d[0]
			# Bord du couloir là où il ne continue pas (sauf contre l'allée des portes).
			if not corridor.has(n) and _in_grid(n) and not (n.y == 0 and c.y <= 1):
				draw_line(d[1], d[2], edge, 2.0)
	# Flèches discrètes au centre des couloirs droits.
	var dash := Color(1, 1, 1, 0.75)
	for c in corridor:
		var h: bool = corridor.has(c + Vector2i.LEFT) and corridor.has(c + Vector2i.RIGHT) \
			and not corridor.has(c + Vector2i.UP) and not corridor.has(c + Vector2i.DOWN)
		var v: bool = corridor.has(c + Vector2i.UP) and corridor.has(c + Vector2i.DOWN) \
			and not corridor.has(c + Vector2i.LEFT) and not corridor.has(c + Vector2i.RIGHT)
		var p := cell_center(c)
		if h:
			draw_line(p - Vector2(cs * 0.25, 0), p + Vector2(cs * 0.25, 0), dash, 2.0)
		elif v:
			draw_line(p - Vector2(0, ch * 0.25), p + Vector2(0, ch * 0.25), dash, 2.0)


func _draw_overlay() -> void:
	var k := _ghost_kind()
	if k != "":
		var col := C_OK if _ghost_ok() else C_BAD
		for fc in footprint(k, ghost):
			var c: Vector2i = fc[0]
			if _in_grid(c):
				draw_rect(Rect2(gorig + Vector2(c) * csv, csv).grow(-1), col)
		var tmp := {"k": k, "type": _type(k), "cell": ghost}
		_geometry(tmp)
		_draw_obj(tmp, 0.75)
	elif edit_mode and selected == null:
		_pill(Vector2(size.x * 0.5, gorig.y - 2), "Touchez un élément pour le déplacer ou le vendre", C_WALL)


func _draw_obj(o: Dictionary, alpha: float) -> void:
	var r: Rect2 = o["rect"]
	var k: String = o["k"]
	match o["type"]:
		"desk":
			_draw_desk(o, alpha)
		"room":
			_rounded(r.grow(-2), Color(C_ZONE, alpha), 8)
			_label(r.position + Vector2(8, 17), "Embarquement", 14, Color("7a6f60", alpha))
			for s in o["seats"]:
				_rounded(Rect2(s.x - 8, s.y - 7, 16, 14), Color(Color("c9bfae"), alpha), 4)
			_door_gap(o)
		"zone":
			var def: Dictionary = GameData.ZONES[k]
			_rounded(r.grow(-2), Color(C_ZONE, alpha), 8)
			_label(r.position + Vector2(8, 17), def["name"], 14, Color("7a6f60", alpha))
			_draw_small_zone_art(r, def["style"], Color(def["color"], alpha))
			_door_gap(o)
		_:
			var c := r.get_center()
			_rounded(Rect2(c.x - 7, c.y + 2, 14, 10), Color(Color("b07a4f"), alpha), 3)
			draw_circle(c + Vector2(-5, -3), 7, Color(Color("4caf6e"), alpha))
			draw_circle(c + Vector2(5, -4), 7, Color(Color("3d9a5c"), alpha))
			draw_circle(c + Vector2(0, -9), 6, Color(Color("5cc27c"), alpha))


func _door_gap(o: Dictionary) -> void:
	var d: Vector2 = o["door"]
	draw_rect(Rect2(d.x - 12, d.y - 6, 24, 6), floor_color)


func _draw_desk(o: Dictionary, alpha: float) -> void:
	var r: Rect2 = o["rect"]
	var k: String = o["k"]
	var lane := Rect2(r.position.x, r.end.y, r.size.x, ch * 3.0)
	var post := Color(Color("9aa6b8"), alpha)
	# Cordons de la file d'attente.
	draw_line(lane.position + Vector2(4, 6), Vector2(lane.position.x + 4, lane.end.y - 4), Color(post, 0.5 * alpha), 2.0)
	draw_line(Vector2(lane.end.x - 4, lane.position.y + 6), lane.end - Vector2(4, 4), Color(post, 0.5 * alpha), 2.0)
	var cx := r.get_center().x
	var y := r.get_center().y
	match k:
		"security":
			var col := Color(Color("6c7ce0"), alpha)
			draw_rect(Rect2(cx - 24, y - 14, 9, 28), post)
			draw_rect(Rect2(cx + 15, y - 14, 9, 28), post)
			draw_rect(Rect2(cx - 24, y - 17, 48, 6), col)
			draw_circle(Vector2(cx + 34, y - 4), 6, Color(C_WALL, alpha))
		_:
			var col := Color(C_TEAL if k == "checkin" else accent, alpha)
			var lx := cx - cs * 0.5
			if k == "checkin":
				_rounded(Rect2(lx - 13, y - 6, 26, 14), col, 4)
			else:
				_rounded(Rect2(lx - 12, y - 11, 24, 20), col, 5)
			draw_circle(Vector2(lx, y - 12), 6, Color(C_WALL, alpha))
			draw_rect(Rect2(cx + 2, y - 10, 3, 20), post)
			draw_rect(Rect2(cx + cs - 5, y - 10, 3, 20), post)
	if edit_mode or alpha < 1.0:
		_label(Vector2(cx, lane.end.y - 8), GameData.BUILD_ITEMS[k]["short"], 12, Color(Color("7a6f60"), alpha), true)


## Dessin des commerces à l'échelle des salles de la grille.
func _draw_small_zone_art(r: Rect2, style: String, col: Color) -> void:
	var c := r.get_center() + Vector2(0, 6)
	match style:
		"tables":
			draw_circle(c + Vector2(-22, 0), 10, col)
			draw_circle(c + Vector2(22, 0), 10, col)
			_rounded(Rect2(r.position.x + 8, r.end.y - 16, r.size.x - 16, 8), col.darkened(0.3), 3)
		"rayons":
			for i in 3:
				_rounded(Rect2(r.position.x + 10 + i * (r.size.x - 20) / 3.0, r.position.y + 26, (r.size.x - 20) / 3.0 - 6, 8), col, 3)
			_rounded(Rect2(c.x - 18, r.end.y - 20, 36, 10), col.darkened(0.25), 3)
		"fauteuils":
			_rounded(Rect2(c.x - 40, c.y - 8, 30, 20), col, 6)
			_rounded(Rect2(c.x + 10, c.y - 8, 30, 20), col, 6)
		"etals":
			var sw := (r.size.x - 20) / 3.0
			for i in 3:
				var x := r.position.x + 10 + i * sw
				for k in 3:
					draw_rect(Rect2(x + k * (sw - 6) / 3.0, r.position.y + 26, (sw - 6) / 3.0, 6), col if k % 2 == 0 else Color.WHITE)
				_rounded(Rect2(x, r.position.y + 32, sw - 6, 9), col.darkened(0.3), 3)
		"jeux":
			draw_circle(c + Vector2(-26, -2), 9, col)
			draw_circle(c + Vector2(0, 6), 7, col.lightened(0.3))
			draw_circle(c + Vector2(24, -4), 10, col.darkened(0.2))
