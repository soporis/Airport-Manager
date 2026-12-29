extends Node
## État global du joueur (autoload "Game") : monnaies, aéroports, améliorations,
## équipage, boost et sauvegarde.

signal changed
signal airport_changed
signal coins_earned(amount: float)

const SAVE_VERSION := 1

var coins: float = GameData.START_COINS
var gems: int = GameData.START_GEMS
var current_airport: String = "lyon"
## id -> {"upgrades": {key: lv}, "zones": {key: bool}, "layout": [{k, x, y, paid}] (plan libre)}
var airports: Dictionary = {}
var crew: Dictionary = {}
var boost_until: float = 0.0
var boost_ready_at: float = 0.0
var chest_ready_at: float = 0.0
var stats: Dictionary = {"pax": 0, "flights": 0, "earned": 0.0}

## Revenus récents (horodatage, montant) pour le calcul des revenus/min.
var _recent: Array = []
var income_per_min: float = 0.0
var offline_reward: float = 0.0
var offline_seconds: float = 0.0

## Comptes (à partir de Séoul) : écritures de la dernière minute [t, catégorie, montant].
var _ledger_recent: Array = []
var _upkeep_flush := 0.0
var _arrived_at := 0.0

var _save_timer := 0.0
var _passive_acc := 0.0
var disable_save := false
## Modifiable par les tests, pour ne pas toucher à la vraie partie.
var save_path := "user://save.json"


func _ready() -> void:
	_ensure_airport("lyon")
	_arrived_at = now()
	if not disable_save:
		load_game()


func _process(delta: float) -> void:
	_passive_acc += passive_income_per_min() / 60.0 * delta * boost_mult()
	if _passive_acc >= 1.0:
		earn(_passive_acc, false)
		_passive_acc = 0.0
	_pay_upkeep(delta)
	_save_timer += delta
	if _save_timer >= 10.0:
		_save_timer = 0.0
		save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()


## Décalage d'horloge, utilisé par les tests pour simuler l'écoulement du temps.
var time_offset := 0.0


func now() -> float:
	return Time.get_unix_time_from_system() + time_offset


# --- Aéroports -------------------------------------------------------------

func _ensure_airport(id: String) -> void:
	if not airports.has(id):
		var ups := {}
		for k in GameData.UPGRADES:
			ups[k] = 0
		var zones := {}
		for z in GameData.airport_zones(id):
			zones[z] = false
		airports[id] = {"upgrades": ups, "zones": zones}
		if GameData.is_free_build(id):
			airports[id]["layout"] = GameData.starter_layout(id)


func is_open(id: String) -> bool:
	return airports.has(id)


func airport_def() -> Dictionary:
	return GameData.airport_def(current_airport)


## Un aéroport peut être ouvert si le précédent dans la liste l'est déjà.
func can_open(id: String) -> bool:
	var i := GameData.airport_index(id)
	if i <= 0 or is_open(id):
		return false
	return is_open(GameData.AIRPORTS[i - 1]["id"])


func open_airport(id: String) -> bool:
	if not can_open(id):
		return false
	var d := GameData.airport_def(id)
	if not spend(d["open_cost"]):
		return false
	_ensure_airport(id)
	gems += int(d["gems"])
	travel_to(id)
	return true


func travel_to(id: String) -> void:
	if not is_open(id) or id == current_airport:
		return
	# L'aéroport quitté continue de tourner "en gestion automatique" à son rythme actuel.
	airports[current_airport]["ipm"] = base_income_per_min()
	current_airport = id
	_recent.clear()
	_ledger_recent.clear()
	_arrived_at = now()
	income_per_min = 0.0
	airport_changed.emit()
	changed.emit()
	save_game()


# --- Améliorations ---------------------------------------------------------

func lv(key: String) -> int:
	return int(airports[current_airport]["upgrades"].get(key, 0))


func val(key: String) -> float:
	return GameData.upgrade_value(key, lv(key))


func upgrade_cost(key: String) -> float:
	var u: Dictionary = GameData.UPGRADES[key]
	return u["base_cost"] * pow(u["growth"], lv(key)) * airport_def()["cost_mult"]


## Améliorations sans objet dans l'aéroport actuel (en plan libre, on pose les postes soi-même).
func upgrade_hidden(key: String) -> bool:
	return key == "desks" and is_free_build()


## Niveau maximal d'une amélioration dans l'aéroport actuel.
func upgrade_max(key: String) -> int:
	if upgrade_hidden(key):
		return 0
	if key == "gates":
		return int(airport_def()["gates"]) - 1
	return int(GameData.UPGRADES[key]["max"])


func upgrade_maxed(key: String) -> bool:
	return lv(key) >= upgrade_max(key)


func buy_upgrade(key: String) -> bool:
	if upgrade_maxed(key) or not spend(upgrade_cost(key)):
		return false
	airports[current_airport]["upgrades"][key] = lv(key) + 1
	changed.emit()
	return true


func zone_open(z: String) -> bool:
	return bool(airports[current_airport]["zones"].get(z, false))


func zone_cost(z: String) -> float:
	return GameData.zone_tier(current_airport, z)["cost"] * airport_def()["cost_mult"]


func buy_zone(z: String) -> bool:
	if zone_open(z) or not spend(zone_cost(z)):
		return false
	airports[current_airport]["zones"][z] = true
	changed.emit()
	return true


## Les 3 zones commerciales de l'aéroport actuel, dans l'ordre.
func zone_ids() -> Array:
	return GameData.airport_zones(current_airport)


func zone_time(z: String) -> float:
	return GameData.zone_tier(current_airport, z)["time"]


func open_zones() -> Array:
	var out := []
	for z in zone_ids():
		if zone_open(z):
			out.append(z)
	return out


# --- Plan libre -------------------------------------------------------------

func is_free_build(id := "") -> bool:
	return GameData.is_free_build(current_airport if id == "" else id)


## Éléments posés dans l'aéroport actuel : [{k, x, y, paid}].
func layout() -> Array:
	return airports[current_airport].get("layout", [])


func build_count(k: String) -> int:
	var n := 0
	for e in layout():
		if e["k"] == k:
			n += 1
	return n


func build_max(k: String) -> int:
	return 1 if GameData.ZONES.has(k) else int(GameData.BUILD_ITEMS[k]["max"])


func build_maxed(k: String) -> bool:
	return build_count(k) >= build_max(k)


func build_cost(k: String) -> float:
	if GameData.ZONES.has(k):
		return zone_cost(k)
	var d: Dictionary = GameData.BUILD_ITEMS[k]
	var extra := maxi(0, build_count(k) - GameData.starter_count(k))
	return float(d["base_cost"]) * pow(float(d["growth"]), extra) * airport_def()["cost_mult"]


## Achète et pose un élément en (x, y). La validité de l'emplacement est vérifiée par la vue.
func place_item(k: String, x: int, y: int, free := false) -> Dictionary:
	if build_maxed(k):
		return {}
	var cost := 0.0 if free else build_cost(k)
	if not spend(cost):
		return {}
	var e := {"k": k, "x": x, "y": y, "paid": cost}
	layout().append(e)
	if GameData.ZONES.has(k):
		airports[current_airport]["zones"][k] = true
	if cost > 0.0:
		_ledger_add("mobilier", -cost)
	changed.emit()
	return e


func move_item(e: Dictionary, x: int, y: int) -> void:
	e["x"] = x
	e["y"] = y
	changed.emit()


## Raison pour laquelle un élément ne peut pas être vendu, ou "" s'il le peut.
func sell_block_reason(e: Dictionary) -> String:
	var k: String = e["k"]
	if GameData.ZONES.has(k):
		return "Les commerces se déplacent mais ne se vendent pas"
	if k != "plant" and (k != "passport" or airport_def()["passport"]) and build_count(k) <= 1:
		return "Il faut garder au moins un élément de ce type"
	return ""


func sell_refund(e: Dictionary) -> float:
	return float(e.get("paid", 0.0)) * GameData.SELL_REFUND


func sell_item(e: Dictionary) -> bool:
	if sell_block_reason(e) != "":
		return false
	var lay := layout()
	var i := lay.find(e)
	if i < 0:
		return false
	lay.remove_at(i)
	coins += sell_refund(e)
	_ledger_add("reventes", sell_refund(e))
	changed.emit()
	return true


# --- Comptes ---------------------------------------------------------------

func has_ledger(id := "") -> bool:
	return GameData.has_ledger(current_airport if id == "" else id)


## Dépenses récurrentes de l'aéroport actuel : [[catégorie, libellé, montant/min], ...].
func upkeep_items() -> Array:
	if not has_ledger():
		return []
	var m: float = airport_def()["mult"]
	var desks := 0
	var care := 0.0
	for e in layout():
		var k: String = e["k"]
		if not GameData.ZONES.has(k) and GameData.BUILD_ITEMS[k]["kind"] == "desk":
			desks += 1
		else:
			care += GameData.item_upkeep(k)
	return [
		["salaires", "%d agents" % desks, desks * GameData.UPKEEP["desk"] * m],
		["entretien", "Salles, commerces, décor", care * m],
		["redevances", "%d portes" % gate_count(), gate_count() * GameData.UPKEEP["gate"] * m],
	]


func upkeep_per_min() -> float:
	var t := 0.0
	for it in upkeep_items():
		t += float(it[2])
	return t


## Dépense récurrente d'un élément de plan dans l'aéroport actuel, par minute.
func item_upkeep(k: String) -> float:
	return GameData.item_upkeep(k) * airport_def()["mult"] if has_ledger() else 0.0


func _pay_upkeep(delta: float) -> void:
	if not has_ledger() or not airports.has(current_airport):
		return
	var cost := upkeep_per_min() / 60.0 * delta
	if cost <= 0.0:
		return
	coins = maxf(0.0, coins - cost)
	_upkeep_flush += delta
	if _upkeep_flush >= 1.0:
		for it in upkeep_items():
			_ledger_add(it[0], -float(it[2]) / 60.0 * _upkeep_flush)
		_upkeep_flush = 0.0


func _ledger_add(cat: String, amount: float) -> void:
	if not has_ledger():
		return
	var t := now()
	_ledger_recent.append([t, cat, amount])
	while _ledger_recent.size() > 0 and t - float(_ledger_recent[0][0]) > 60.0:
		_ledger_recent.pop_front()
	var tot: Dictionary = airports[current_airport].get("ledger", {})
	tot[cat] = float(tot.get(cat, 0.0)) + amount
	airports[current_airport]["ledger"] = tot


## Montants par catégorie sur la dernière minute (ramenés à une minute au début).
func ledger_minute() -> Dictionary:
	var out := {}
	var t := now()
	for e in _ledger_recent:
		if t - float(e[0]) <= 60.0:
			out[e[1]] = float(out.get(e[1], 0.0)) + float(e[2])
	var window := clampf(t - _arrived_at, 10.0, 60.0)
	for k in out:
		out[k] = float(out[k]) * 60.0 / window
	return out


## Totaux depuis l'ouverture de l'aéroport, par catégorie.
func ledger_totals() -> Dictionary:
	return airports[current_airport].get("ledger", {})


## Bénéfice par minute : recettes moins dépenses récurrentes (sans les achats ponctuels).
func base_income_per_min() -> float:
	return maxf(0.0, income_per_min / boost_mult() - upkeep_per_min())


# --- Équipage --------------------------------------------------------------

func crew_lv(key: String) -> int:
	return int(crew.get(key, 0))


func crew_maxed(key: String) -> bool:
	return crew_lv(key) >= int(GameData.CREW[key]["max"])


func buy_crew(key: String) -> bool:
	if crew_maxed(key):
		return false
	var c := GameData.crew_cost(key, crew_lv(key))
	if gems < c:
		return false
	gems -= c
	crew[key] = crew_lv(key) + 1
	changed.emit()
	return true


# --- Multiplicateurs -------------------------------------------------------

func boost_active() -> bool:
	return now() < boost_until


func boost_mult() -> float:
	return 2.0 if boost_active() else 1.0


func activate_boost() -> bool:
	# Emplacement prévu pour une publicité récompensée (non branchée dans le prototype).
	if boost_active() or now() < boost_ready_at:
		return false
	boost_until = now() + GameData.BOOST_DURATION
	boost_ready_at = boost_until + GameData.BOOST_COOLDOWN
	changed.emit()
	return true


func ticket_price() -> float:
	return val("ticket") * airport_def()["mult"] * (1.0 + 0.15 * crew_lv("chief")) * boost_mult()


func shop_price(z: String) -> float:
	return GameData.zone_tier(current_airport, z)["spend"] * val("shop_spend") * airport_def()["mult"] \
		* (1.0 + 0.2 * crew_lv("host")) * boost_mult()


func turnaround_time() -> float:
	return val("turnaround") * pow(0.9, crew_lv("ramp"))


func gate_count() -> int:
	return int(val("gates"))


## Places de bus pour les arrivées ("arr") ou les départs ("dep").
func bay_count(kind: String) -> int:
	return int(val(kind + "_bays"))


## Voyageurs amenés par minute quand tous les bus d'arrivée sont garés.
func arrivals_per_min() -> float:
	return val("shuttle") * bay_count("arr")


func max_pax_in_terminal() -> int:
	return GameData.MAX_PAX + 20 * (gate_count() - 1) + 3 * lv("shuttle")


func plane_seats() -> int:
	return int(val("seats")) + int(airport_def()["seat_bonus"])


## Récompense en pièces d'un événement touché : une part des revenus d'une minute,
## avec un minimum d'un avion plein pour que ce soit utile dès le début.
func event_coins(kind: String) -> float:
	var base := maxf(income_per_min, ticket_price() * plane_seats())
	return base * float(GameData.EVENTS[kind]["reward"])


# --- Monnaie ---------------------------------------------------------------

func spend(amount: float) -> bool:
	if coins + 0.0001 < amount:
		return false
	coins -= amount
	changed.emit()
	return true


## Revenus par minute des autres aéroports ouverts (tournent en arrière-plan).
func passive_income_per_min() -> float:
	var total := 0.0
	for id in airports:
		if id != current_airport:
			total += float(airports[id].get("ipm", 0.0))
	return total


func earn(amount: float, track := true, cat := "billets") -> void:
	coins += amount
	stats["earned"] = float(stats["earned"]) + amount
	if not track:
		changed.emit()
		return
	_ledger_add(cat, amount)
	var t := now()
	_recent.append([t, amount])
	while _recent.size() > 0 and t - float(_recent[0][0]) > 60.0:
		_recent.pop_front()
	coins_earned.emit(amount)
	changed.emit()


## Revenus par minute, lissés sur la dernière minute de jeu.
func update_income_rate(play_seconds: float) -> void:
	var total := 0.0
	for e in _recent:
		total += float(e[1])
	var window := clampf(play_seconds, 10.0, 60.0)
	income_per_min = total * 60.0 / window


func chest_ready() -> bool:
	return now() >= chest_ready_at


func open_chest() -> bool:
	if not chest_ready():
		return false
	chest_ready_at = now() + GameData.CHEST_COOLDOWN
	add_gems(GameData.CHEST_GEMS)
	return true


func add_gems(n: int) -> void:
	gems += n
	changed.emit()


# --- Sauvegarde ------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"coins": coins,
		"gems": gems,
		"current": current_airport,
		"airports": airports,
		"crew": crew,
		"boost_until": boost_until,
		"boost_ready_at": boost_ready_at,
		"chest_ready_at": chest_ready_at,
		"stats": stats,
		"income_per_min": base_income_per_min(),
		"saved_at": now(),
	}


func from_dict(d: Dictionary) -> void:
	coins = float(d.get("coins", GameData.START_COINS))
	gems = int(d.get("gems", GameData.START_GEMS))
	airports = {}
	var a: Dictionary = d.get("airports", {})
	for id in a:
		if GameData.airport_index(id) < 0:
			continue
		_ensure_airport(id)
		var ups: Dictionary = a[id].get("upgrades", {})
		for k in ups:
			if GameData.UPGRADES.has(k):
				airports[id]["upgrades"][k] = int(ups[k])
		airports[id]["ipm"] = float(a[id].get("ipm", 0.0))
		var led = a[id].get("ledger")
		if led is Dictionary:
			var tot := {}
			for c in led:
				tot[str(c)] = float(led[c])
			airports[id]["ledger"] = tot
		var zones: Dictionary = a[id].get("zones", {})
		for z in zones:
			if airports[id]["zones"].has(z):
				airports[id]["zones"][z] = bool(zones[z])
		if GameData.is_free_build(id) and a[id].get("layout") is Array:
			var lay := []
			for e in a[id]["layout"]:
				if e is Dictionary and (GameData.BUILD_ITEMS.has(str(e.get("k", ""))) or airports[id]["zones"].has(str(e.get("k", "")))):
					lay.append({"k": str(e["k"]), "x": int(e.get("x", 0)), "y": int(e.get("y", 0)), "paid": float(e.get("paid", 0.0))})
			airports[id]["layout"] = lay
	_ensure_airport("lyon")
	current_airport = str(d.get("current", "lyon"))
	if not airports.has(current_airport):
		current_airport = "lyon"
	crew = {}
	var c: Dictionary = d.get("crew", {})
	for k in c:
		if GameData.CREW.has(k):
			crew[k] = int(c[k])
	boost_until = float(d.get("boost_until", 0.0))
	boost_ready_at = float(d.get("boost_ready_at", 0.0))
	chest_ready_at = float(d.get("chest_ready_at", 0.0))
	var s: Dictionary = d.get("stats", {})
	stats = {"pax": int(s.get("pax", 0)), "flights": int(s.get("flights", 0)), "earned": float(s.get("earned", 0.0))}
	# Gains hors ligne : une partie des revenus/min sur le temps d'absence (plafonné).
	var away := clampf(now() - float(d.get("saved_at", now())), 0.0, GameData.OFFLINE_MAX_SECONDS)
	offline_seconds = away
	offline_reward = 0.0
	if away > 60.0:
		var ipm := float(d.get("income_per_min", 0.0)) + passive_income_per_min()
		offline_reward = ipm * away / 60.0 * GameData.OFFLINE_RATE


func claim_offline() -> void:
	if offline_reward > 0.0:
		earn(offline_reward)
	offline_reward = 0.0


func _backup_path() -> String:
	return save_path + ".bak"


## Écrit à côté puis remplace : si Android coupe le jeu en pleine écriture (mise à
## jour, mémoire pleine), la sauvegarde précédente reste intacte.
func save_game() -> void:
	if disable_save:
		return
	var tmp := save_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(to_dict()))
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK:
		return
	# Une sauvegarde abîmée ne doit pas écraser la copie de secours.
	if not _read_save(save_path).is_empty():
		DirAccess.rename_absolute(save_path, _backup_path())
	DirAccess.rename_absolute(tmp, save_path)


func load_game() -> void:
	var d := _read_save(save_path)
	if d.is_empty():
		d = _read_save(_backup_path())
	if d.is_empty():
		return
	from_dict(d)
	changed.emit()


## Contenu d'un fichier de sauvegarde, ou {} s'il est absent ou illisible.
func _read_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data


func reset_game() -> void:
	coins = GameData.START_COINS
	gems = GameData.START_GEMS
	airports = {}
	crew = {}
	_ensure_airport("lyon")
	current_airport = "lyon"
	boost_until = 0.0
	boost_ready_at = 0.0
	chest_ready_at = 0.0
	stats = {"pax": 0, "flights": 0, "earned": 0.0}
	_recent.clear()
	_ledger_recent.clear()
	income_per_min = 0.0
	save_game()
	airport_changed.emit()
	changed.emit()
