class_name GameData
extends RefCounted
## Tables d'équilibrage du jeu. Toutes les valeurs de gameplay sont ici,
## pour pouvoir ajuster l'équilibrage sans toucher à la logique.

const START_COINS := 30.0
const START_GEMS := 10

## Aéroports, dans l'ordre d'ouverture des lignes.
## map: position normalisée (0..1) sur l'écran des lignes.
## mult: multiplicateur de revenus ; cost_mult: multiplicateur des coûts.
const AIRPORTS := [
	{"id": "lyon", "name": "Lyon", "map": Vector2(0.42, 0.20), "open_cost": 0.0, "mult": 1.0, "cost_mult": 1.0, "gems": 0},
	{"id": "lisbonne", "name": "Lisbonne", "map": Vector2(0.16, 0.40), "open_cost": 20000.0, "mult": 9.0, "cost_mult": 9.0, "gems": 15},
	{"id": "marrakech", "name": "Marrakech", "map": Vector2(0.40, 0.60), "open_cost": 350000.0, "mult": 80.0, "cost_mult": 80.0, "gems": 20},
	{"id": "montreal", "name": "Montréal", "map": Vector2(0.16, 0.84), "open_cost": 6.0e6, "mult": 700.0, "cost_mult": 700.0, "gems": 25},
	{"id": "seoul", "name": "Séoul", "map": Vector2(0.74, 0.74), "open_cost": 1.2e8, "mult": 6500.0, "cost_mult": 6500.0, "gems": 30},
	{"id": "sydney", "name": "Sydney", "map": Vector2(0.80, 0.34), "open_cost": 2.5e9, "mult": 60000.0, "cost_mult": 60000.0, "gems": 40},
]

## Améliorations par aéroport. tab: onglet du panneau d'améliorations.
const UPGRADES := {
	"walk": {"tab": "terminal", "name": "Tapis roulants", "base_cost": 12.0, "growth": 1.17, "max": 40},
	"desk_speed": {"tab": "terminal", "name": "Agents formés", "base_cost": 18.0, "growth": 1.19, "max": 40},
	"desks": {"tab": "terminal", "name": "Postes en plus", "base_cost": 150.0, "growth": 3.4, "max": 5},
	"ticket": {"tab": "avion", "name": "Tarifs premium", "base_cost": 25.0, "growth": 1.16, "max": 100},
	"seats": {"tab": "avion", "name": "Cabine agrandie", "base_cost": 60.0, "growth": 1.45, "max": 14},
	"turnaround": {"tab": "avion", "name": "Rotation éclair", "base_cost": 35.0, "growth": 1.22, "max": 30},
	"shop_chance": {"tab": "commerces", "name": "Vitrines attractives", "base_cost": 90.0, "growth": 1.25, "max": 15},
	"shop_spend": {"tab": "commerces", "name": "Panier moyen", "base_cost": 110.0, "growth": 1.2, "max": 50},
}

const UPGRADE_ORDER := ["walk", "desk_speed", "desks", "ticket", "seats", "turnaround", "shop_chance", "shop_spend"]

## Zones commerciales à débloquer dans chaque aéroport.
const ZONES := {
	"cafe": {"name": "Café", "cost": 250.0, "spend": 3.0, "time": 2.0},
	"boutique": {"name": "Boutique", "cost": 2500.0, "spend": 9.0, "time": 2.6},
	"salon": {"name": "Salon VIP", "cost": 18000.0, "spend": 24.0, "time": 3.2},
}
const ZONE_ORDER := ["cafe", "boutique", "salon"]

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

const HALL_SEATS := 24
const MAX_PAX := 60


static func airport_index(id: String) -> int:
	for i in AIRPORTS.size():
		if AIRPORTS[i]["id"] == id:
			return i
	return -1


static func airport_def(id: String) -> Dictionary:
	var i := airport_index(id)
	return AIRPORTS[i] if i >= 0 else AIRPORTS[0]


## Valeur d'une amélioration pour un niveau donné.
static func upgrade_value(key: String, lv: int) -> float:
	match key:
		"walk":
			return 75.0 * (1.0 + 0.08 * lv)
		"desk_speed":
			return maxf(0.4, 2.4 * pow(0.95, lv))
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
