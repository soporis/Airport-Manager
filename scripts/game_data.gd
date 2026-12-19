class_name GameData
extends RefCounted
## Tables d'équilibrage du jeu. Toutes les valeurs de gameplay sont ici,
## pour pouvoir ajuster l'équilibrage sans toucher à la logique.

const START_COINS := 30.0
const START_GEMS := 10

## Aéroports, dans l'ordre d'ouverture des lignes.
## map: position normalisée (0..1) sur l'écran des lignes.
## mult: multiplicateur de revenus ; cost_mult: multiplicateur des coûts.
## gates: nombre maximal de portes ; seat_bonus: sièges en plus sur les avions de la ligne ;
## plane_scale: taille des avions ; passport: contrôle des passeports (vols internationaux) ;
## mirror: plan inversé (commerces à droite) ; zones: les 3 zones commerciales du terminal ;
## floor/accent: couleurs du terminal.
const AIRPORTS := [
	{"id": "lyon", "name": "Lyon", "map": Vector2(0.42, 0.20), "open_cost": 0.0, "mult": 1.0, "cost_mult": 1.0, "gems": 0,
		"gates": 2, "seat_bonus": 0, "plane_scale": 0.62, "passport": false, "mirror": false,
		"zones": ["cafe", "boutique", "salon"], "floor": Color("f6f1e7"), "accent": Color("ff7a59")},
	{"id": "lisbonne", "name": "Lisbonne", "map": Vector2(0.16, 0.40), "open_cost": 120000.0, "mult": 9.0, "cost_mult": 12.0, "gems": 15,
		"gates": 2, "seat_bonus": 2, "plane_scale": 0.66, "passport": false, "mirror": true,
		"zones": ["pastelaria", "librairie", "salon"], "floor": Color("eef4f8"), "accent": Color("2f7fd1")},
	{"id": "marrakech", "name": "Marrakech", "map": Vector2(0.40, 0.60), "open_cost": 1.0e7, "mult": 80.0, "cost_mult": 140.0, "gems": 20,
		"gates": 3, "seat_bonus": 4, "plane_scale": 0.68, "passport": true, "mirror": false,
		"zones": ["the", "souk", "salon"], "floor": Color("f7ebdc"), "accent": Color("c8553d")},
	{"id": "montreal", "name": "Montréal", "map": Vector2(0.16, 0.84), "open_cost": 8.0e8, "mult": 700.0, "cost_mult": 1600.0, "gems": 25,
		"gates": 3, "seat_bonus": 6, "plane_scale": 0.70, "passport": true, "mirror": true,
		"zones": ["cafe", "jeux", "salon"], "floor": Color("f1f3f5"), "accent": Color("d64545")},
	{"id": "seoul", "name": "Séoul", "map": Vector2(0.74, 0.74), "open_cost": 4.0e10, "mult": 6500.0, "cost_mult": 20000.0, "gems": 30,
		"gates": 3, "seat_bonus": 8, "plane_scale": 0.72, "passport": true, "mirror": false,
		"zones": ["restauration", "duty_free", "spa"], "floor": Color("f2f0f7"), "accent": Color("6c5ce7")},
	{"id": "sydney", "name": "Sydney", "map": Vector2(0.80, 0.34), "open_cost": 2.5e12, "mult": 60000.0, "cost_mult": 250000.0, "gems": 40,
		"gates": 3, "seat_bonus": 10, "plane_scale": 0.74, "passport": true, "mirror": true,
		"zones": ["bar", "surf", "spa"], "floor": Color("f4f1e6"), "accent": Color("f29f05")},
]

## Améliorations par aéroport. tab: onglet du panneau d'améliorations.
const UPGRADES := {
	"walk": {"tab": "terminal", "name": "Tapis roulants", "base_cost": 12.0, "growth": 1.17, "max": 40},
	"desk_speed": {"tab": "terminal", "name": "Agents formés", "base_cost": 18.0, "growth": 1.19, "max": 40},
	"desks": {"tab": "terminal", "name": "Postes en plus", "base_cost": 150.0, "growth": 3.4, "max": 5},
	"ticket": {"tab": "avion", "name": "Tarifs premium", "base_cost": 25.0, "growth": 1.19, "max": 100},
	"seats": {"tab": "avion", "name": "Cabine agrandie", "base_cost": 60.0, "growth": 1.45, "max": 14},
	"turnaround": {"tab": "avion", "name": "Rotation éclair", "base_cost": 35.0, "growth": 1.22, "max": 30},
	## Le maximum réel dépend de l'aéroport (voir AIRPORTS.gates).
	"gates": {"tab": "avion", "name": "Nouvelle porte", "base_cost": 5000.0, "growth": 15.0, "max": 2},
	"shuttle": {"tab": "bus", "name": "Descente rapide", "base_cost": 30.0, "growth": 1.3, "max": 25},
	"arr_bays": {"tab": "bus", "name": "Quai d'arrivée", "base_cost": 400.0, "growth": 9.0, "max": 3},
	"dep_bays": {"tab": "bus", "name": "Quai de départ", "base_cost": 600.0, "growth": 9.0, "max": 3},
	"shop_chance": {"tab": "commerces", "name": "Vitrines attractives", "base_cost": 90.0, "growth": 1.25, "max": 15},
	"shop_spend": {"tab": "commerces", "name": "Panier moyen", "base_cost": 110.0, "growth": 1.2, "max": 50},
}

const UPGRADE_ORDER := ["walk", "desk_speed", "desks", "ticket", "seats", "turnaround", "gates", "shuttle", "arr_bays", "dep_bays", "shop_chance", "shop_spend"]

## Zones commerciales. Chaque aéroport en choisit 3 (AIRPORTS.zones) ; la place de la
## zone dans cette liste fixe son prix, ses dépenses et sa durée (ZONE_TIERS).
## style: dessin utilisé dans le terminal.
const ZONES := {
	"cafe": {"name": "Café", "color": Color("b07a4f"), "style": "tables"},
	"boutique": {"name": "Boutique", "color": Color("ff7a59"), "style": "rayons"},
	"salon": {"name": "Salon VIP", "color": Color("6c7ce0"), "style": "fauteuils"},
	"pastelaria": {"name": "Pâtisserie", "color": Color("e3a23b"), "style": "tables"},
	"librairie": {"name": "Librairie", "color": Color("2f7fd1"), "style": "rayons"},
	"the": {"name": "Salon de thé", "color": Color("4caf6e"), "style": "tables"},
	"souk": {"name": "Artisanat", "color": Color("c8553d"), "style": "etals"},
	"jeux": {"name": "Aire de jeux", "color": Color("f2b632"), "style": "jeux"},
	"restauration": {"name": "Restauration", "color": Color("e05f9a"), "style": "etals"},
	"duty_free": {"name": "Duty free", "color": Color("6c5ce7"), "style": "rayons"},
	"spa": {"name": "Spa", "color": Color("1fb5a8"), "style": "fauteuils"},
	"bar": {"name": "Bar de plage", "color": Color("f29f05"), "style": "tables"},
	"surf": {"name": "Boutique de surf", "color": Color("2fa6d1"), "style": "jeux"},
}
const ZONE_TIERS := [
	{"cost": 250.0, "spend": 3.0, "time": 2.0},
	{"cost": 2500.0, "spend": 9.0, "time": 2.6},
	{"cost": 18000.0, "spend": 24.0, "time": 3.2},
]

## Équipage : bonus globaux achetés avec des gemmes.
const CREW := {
	"chief": {"name": "Cheffe d'escale", "desc": "+15 % de revenus des billets", "base_cost": 5, "max": 10},
	"ramp": {"name": "Équipe de piste", "desc": "-10 % de temps de rotation", "base_cost": 6, "max": 8},
	"host": {"name": "Responsable commerces", "desc": "+20 % de dépenses en boutique", "base_cost": 5, "max": 10},
}
const CREW_ORDER := ["chief", "ramp", "host"]

const BOOST_DURATION := 180.0
const BOOST_COOLDOWN := 600.0
const OFFLINE_RATE := 0.5
const OFFLINE_MAX_SECONDS := 3.0 * 3600.0
const GEM_CHANCE_PER_FLIGHT := 0.05
const CHEST_GEMS := 5
const CHEST_COOLDOWN := 4.0 * 3600.0

## Événements à toucher dans le terminal.
const EVENT_FIRST_DELAY := 25.0
const EVENT_MIN_DELAY := 45.0
const EVENT_MAX_DELAY := 80.0
const EVENT_TTL := 12.0
const EVENT_RADIUS := 30.0
## reward: part des revenus d'une minute gagnée en touchant l'événement.
const EVENTS := {
	"vip": {"name": "Passager VIP", "reward": 0.3},
	"retard": {"name": "Retard à régler", "reward": 0.25},
	"bagage": {"name": "Bagage oublié", "reward": 0.2, "gem_chance": 0.3, "gems": 2},
}

## Voyageurs qui descendent d'un bus garé, par minute, au niveau 0.
const BASE_ARRIVALS := 75.0
## Bus : 100 voyageurs ; délai avant qu'une place libérée appelle un nouveau bus ;
## voyageurs à l'arrivée qui peuvent attendre sur le trottoir avant que les avions
## arrêtent de débarquer.
const BUS_CAPACITY := 100
const BUS_DELAY := 2.0
const CURB_MAX := 30
const CHECKIN_QUEUE_MAX := 18

const HALL_SEATS := 24
const MAX_PAX := 60

## Plan libre : à partir de cet aéroport (index dans AIRPORTS, donc la 3e ligne ouverte
## après Lyon), le joueur place lui-même guichets, salles et commerces sur une grille.
const FREE_BUILD_FROM := 3
const GRID_COLS := 25
const GRID_ROWS := 15
## kind: desk (poste 2 cases + sortie au-dessus + file de 3 cases en dessous),
## room (salle avec une porte en bas), deco (décor).
## base_cost est multiplié par le cost_mult de l'aéroport ; growth s'applique à chaque
## exemplaire en plus de ceux du plan de départ.
const BUILD_ITEMS := {
	"checkin": {"name": "Guichet d'enregistrement", "short": "Enregistrement", "kind": "desk", "base_cost": 150.0, "growth": 2.2, "max": 6,
		"desc": "+1 guichet"},
	"security": {"name": "Portique de sûreté", "short": "Sûreté", "kind": "desk", "base_cost": 180.0, "growth": 2.2, "max": 6,
		"desc": "+1 portique"},
	"passport": {"name": "Contrôle des passeports", "short": "Passeports", "kind": "desk", "base_cost": 180.0, "growth": 2.2, "max": 6,
		"desc": "+1 aubette"},
	"hall": {"name": "Salle d'embarquement", "short": "Embarquement", "kind": "room", "w": 6, "h": 3, "seats": 12,
		"base_cost": 300.0, "growth": 2.6, "max": 4, "desc": "+12 sièges"},
	"plant": {"name": "Plante verte", "short": "Plante", "kind": "deco", "w": 1, "h": 1, "base_cost": 4.0, "growth": 1.25, "max": 20,
		"desc": "Pour le décor"},
}
const BUILD_ORDER := ["checkin", "security", "passport", "hall", "plant"]
## Les zones commerciales se placent aussi : salles de 5 × 3 cases.
const ZONE_W := 5
const ZONE_H := 3
## Postes et salle déjà posés à l'ouverture (plan non inversé ; x, y en cases).
const STARTER_LAYOUT := [
	{"k": "hall", "x": 10, "y": 1},
	{"k": "passport", "x": 12, "y": 9},
	{"k": "security", "x": 16, "y": 9},
	{"k": "checkin", "x": 20, "y": 9},
]
## Comptes : à partir de cet aéroport (Séoul), le terminal a des dépenses récurrentes
## (par minute, multipliées par le multiplicateur de revenus de l'aéroport) et
## l'onglet Comptes détaille recettes et dépenses.
const LEDGER_FROM := 4
const UPKEEP := {"desk": 120.0, "hall": 60.0, "zone": 80.0, "plant": 1.0, "gate": 150.0}
const LEDGER_INCOME := [["billets", "Billets"], ["commerces", "Commerces"], ["evenements", "Événements"], ["reventes", "Reventes"]]
const LEDGER_EXPENSE := [["salaires", "Salaires des agents"], ["entretien", "Entretien"], ["redevances", "Redevances des portes"],
	["mobilier", "Achat de mobilier"]]

## Remboursement à la revente d'un élément.
const SELL_REFUND := 0.5


static func airport_index(id: String) -> int:
	for i in AIRPORTS.size():
		if AIRPORTS[i]["id"] == id:
			return i
	return -1


static func airport_def(id: String) -> Dictionary:
	var i := airport_index(id)
	return AIRPORTS[i] if i >= 0 else AIRPORTS[0]


static func has_ledger(id: String) -> bool:
	return airport_index(id) >= LEDGER_FROM


## Dépense récurrente d'un élément de plan, par minute, avant multiplicateur.
static func item_upkeep(k: String) -> float:
	if ZONES.has(k):
		return UPKEEP["zone"]
	match BUILD_ITEMS[k]["kind"]:
		"desk":
			return UPKEEP["desk"]
		"room":
			return UPKEEP["hall"]
	return UPKEEP["plant"]


static func is_free_build(id: String) -> bool:
	return airport_index(id) >= FREE_BUILD_FROM


## Taille en cases d'un élément de plan (zones commerciales comprises), sans les
## cases de passage réservées autour.
static func item_size(k: String) -> Vector2i:
	if ZONES.has(k):
		return Vector2i(ZONE_W, ZONE_H)
	var d: Dictionary = BUILD_ITEMS[k]
	if d["kind"] == "desk":
		return Vector2i(2, 1)
	return Vector2i(int(d["w"]), int(d["h"]))


## Emprise totale (cases réservées comprises) : x, y = coin haut-gauche de l'élément posé.
static func item_footprint(k: String) -> Vector2i:
	var sz := item_size(k)
	if not ZONES.has(k) and BUILD_ITEMS[k]["kind"] == "desk":
		return Vector2i(2, 5)
	if not ZONES.has(k) and BUILD_ITEMS[k]["kind"] == "deco":
		return sz
	return Vector2i(sz.x, sz.y + 1)


static func item_name(k: String) -> String:
	return ZONES[k]["name"] if ZONES.has(k) else BUILD_ITEMS[k]["name"]


## Plan de départ d'un aéroport en plan libre (inversé si l'aéroport l'est).
static func starter_layout(id: String) -> Array:
	var out := []
	var mirror: bool = airport_def(id)["mirror"]
	for e in STARTER_LAYOUT:
		var fp := item_footprint(e["k"])
		var x: int = GRID_COLS - int(e["x"]) - fp.x if mirror else int(e["x"])
		out.append({"k": e["k"], "x": x, "y": int(e["y"]), "paid": 0.0})
	return out


static func starter_count(k: String) -> int:
	var n := 0
	for e in STARTER_LAYOUT:
		if e["k"] == k:
			n += 1
	return n


static func airport_zones(id: String) -> Array:
	return airport_def(id)["zones"]


## Prix, dépenses et durée d'une zone, selon sa place dans l'aéroport.
static func zone_tier(airport_id: String, z: String) -> Dictionary:
	var i := airport_zones(airport_id).find(z)
	return ZONE_TIERS[clampi(i, 0, ZONE_TIERS.size() - 1)]


## Valeur d'une amélioration pour un niveau donné.
static func upgrade_value(key: String, lv: int) -> float:
	match key:
		"walk":
			return 75.0 * (1.0 + 0.08 * lv)
		"desk_speed":
			return maxf(0.12, 2.4 * pow(0.93, lv))
		"desks":
			return float(lv)
		"ticket":
			return 5.0 * pow(1.13, lv)
		"seats":
			return 10.0 + 2.0 * lv
		"turnaround":
			return maxf(1.0, 5.0 * pow(0.93, lv))
		"shop_chance":
			return minf(0.9, 0.3 + 0.04 * lv)
		"shop_spend":
			return pow(1.15, lv)
		"gates":
			return 1.0 + lv
		"shuttle":
			return BASE_ARRIVALS * (1.0 + 0.1 * lv)
		"arr_bays", "dep_bays":
			return 1.0 + lv
	return 0.0


static func checkin_desks(lv: int) -> int:
	return 1 + int((lv + 1) / 2)


static func security_lanes(lv: int) -> int:
	return 1 + int(lv / 2)


static func crew_cost(key: String, lv: int) -> int:
	return int(CREW[key]["base_cost"] * pow(2.0, lv))


## Texte "avant → après" affiché sur les cartes d'amélioration.
static func upgrade_label(key: String, lv: int) -> String:
	var now := upgrade_value(key, lv)
	var nxt := upgrade_value(key, lv + 1)
	match key:
		"walk":
			return "%d → %d px/s" % [roundi(now), roundi(nxt)]
		"desk_speed":
			return "%.2fs → %.2fs" % [now, nxt]
		"desks":
			return "%d+%d → %d+%d" % [checkin_desks(lv), security_lanes(lv), checkin_desks(lv + 1), security_lanes(lv + 1)]
		"ticket":
			return "×%.2f → ×%.2f" % [now / 5.0, nxt / 5.0]
		"seats":
			return "%d → %d sièges" % [roundi(now), roundi(nxt)]
		"turnaround":
			return "%.1fs → %.1fs" % [now, nxt]
		"shop_chance":
			return "%d%% → %d%%" % [roundi(now * 100), roundi(nxt * 100)]
		"shop_spend":
			return "×%.2f → ×%.2f" % [now, nxt]
		"gates":
			return "%d → %d portes" % [roundi(now), roundi(nxt)]
		"shuttle":
			return "%d → %d voyageurs/min" % [roundi(now), roundi(nxt)]
		"arr_bays", "dep_bays":
			return "%d → %d places" % [roundi(now), roundi(nxt)]
	return ""


## Formatage compact des grands nombres : 1.5K, 12.3M, 4.0B...
static func fmt(v: float) -> String:
	if v < 1000.0:
		return str(floori(v))
	var units := ["K", "M", "B", "T", "aa", "ab", "ac", "ad"]
	var i := -1
	while v >= 1000.0 and i < units.size() - 1:
		v /= 1000.0
		i += 1
	if v >= 100.0:
		return "%d%s" % [floori(v), units[i]]
	elif v >= 10.0:
		return "%.1f%s" % [floorf(v * 10.0) / 10.0, units[i]]
	return "%.2f%s" % [floorf(v * 100.0) / 100.0, units[i]]
