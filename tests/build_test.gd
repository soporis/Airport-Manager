extends SceneTree
## Test du plan libre : pose, déplacement et vente d'éléments à Montréal, chemins
## toujours valides, passagers qui continuent d'embarquer, sauvegarde du plan.
## Lancer : godot --headless -s tests/build_test.gd

var _frames := 0
var ok := true


func _initialize() -> void:
	var game = root.get_node("Game")
	root.size = Vector2i(720, 1280)
	game.disable_save = true
	game.reset_game()
	root.add_child(load("res://scenes/main.tscn").instantiate())


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error(msg)
		ok = false


func _run(view, game, seconds: float) -> void:
	var dt := 1.0 / 30.0
	for i in int(seconds * 30):
		view.step(dt)
		game.time_offset += dt
		game._process(dt)


func _tap(view, pos: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = pos
	view._gui_input(e)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	var game = root.get_node("Game")
	var main = root.get_node("Main")
	_check(not main.airport_view.has_method("auto_place"), "Lyon ne doit pas être en plan libre")
	for a in GameData.AIRPORTS:
		game._ensure_airport(a["id"])
		if a["id"] == "montreal":
			break
	game.coins = 1.0e12
	game.travel_to("montreal")
	var view = main.airport_view
	view.set_process(false)
	_check(view.has_method("auto_place"), "Montréal doit être en plan libre")
	_check(game.layout().size() == GameData.STARTER_LAYOUT.size(), "Plan de départ absent")
	_run(view, game, 150.0)
	var flights: int = game.stats["flights"]
	_check(flights >= 2, "Pas de vols avec le plan de départ : %d" % flights)

	# Pose d'une salle par l'interface : choix de l'élément, toucher, valider.
	main._set_tab("plan")
	_check(view.edit_mode, "L'onglet Plan doit activer le mode plan")
	view.start_place("hall")
	_tap(view, view.cell_center(Vector2i(3, 3)))
	var target: Vector2i = view.ghost
	_check(view._ghost_ok(), "Emplacement de salle refusé : %s" % target)
	var seats_before: int = view.hall_seats.size()
	view._confirm()
	_check(game.build_count("hall") == 2, "La salle n'a pas été posée")
	_check(view.hall_seats.size() == seats_before + 12, "Sièges non ajoutés")

	# Emplacement interdit : par-dessus un élément existant.
	view.start_place("checkin")
	view.ghost = target
	_check(not view._ghost_ok(), "Pose acceptée sur un autre élément")
	view.cancel_edit()

	# Un mur de plantes ne peut pas couper l'entrée du reste du terminal.
	var row := GameData.GRID_ROWS - 4
	var placed := 0
	for x in GameData.GRID_COLS:
		if view.can_place("plant", Vector2i(x, row)):
			game.place_item("plant", x, row)
			view._apply_layout()
			placed += 1
	_check(placed < GameData.GRID_COLS, "Le mur de plantes a fermé le terminal")
	for e in game.layout().duplicate():
		if e["k"] == "plant":
			game.sell_item(e)
	view._apply_layout()

	# Déplacement d'un guichet d'enregistrement avec sa file.
	var desk = view._desks("checkin")[0]
	_tap(view, (desk["rect"] as Rect2).get_center())
	_check(view.selected == desk, "Le guichet n'a pas été sélectionné")
	view._start_move()
	var spot = view.find_spot("checkin", desk)
	_check(spot != null, "Aucun autre emplacement pour le guichet")
	view.ghost = spot
	view._confirm()
	_check(desk["cell"] == spot, "Le guichet n'a pas bougé")

	# Achat d'un deuxième portique puis vente du premier.
	_check(view.auto_place("security"), "Pose automatique du portique impossible")
	var coins_before: float = game.coins
	view.selected = view._desks("security")[1]
	view._sell()
	_check(game.build_count("security") == 1, "Le portique n'a pas été vendu")
	_check(game.coins > coins_before, "Pas de remboursement à la vente")
	view.selected = view._desks("security")[0]
	view._sell()
	_check(game.build_count("security") == 1, "On a pu vendre le dernier portique")

	# Commerce posé = commerce ouvert.
	var z: String = game.zone_ids()[0]
	_check(view.auto_place(z), "Pose du commerce impossible")
	_check(game.zone_open(z), "Le commerce posé n'est pas ouvert")

	_run(view, game, 150.0)
	_check(int(game.stats["flights"]) > flights + 2, "Plus de vols après les changements de plan")
	_check(view.waiting.is_empty(), "Des passagers n'ont pas retrouvé de guichet : %d" % view.waiting.size())

	# Sauvegarde : le plan revient à l'identique.
	var before: Array = game.layout().duplicate(true)
	var d: Dictionary = JSON.parse_string(JSON.stringify(game.to_dict()))
	game.from_dict(d)
	var after: Array = game.layout()
	_check(after.size() == before.size(), "Plan perdu à la sauvegarde")
	for i in mini(after.size(), before.size()):
		_check(after[i]["k"] == before[i]["k"] and int(after[i]["x"]) == int(before[i]["x"]) and int(after[i]["y"]) == int(before[i]["y"]),
			"Élément %d différent après sauvegarde" % i)

	# Séoul : dépenses récurrentes et achats de mobilier dans les comptes.
	_check(not game.has_ledger(), "Montréal ne doit pas avoir de comptes")
	game._ensure_airport("seoul")
	game.travel_to("seoul")
	view = main.airport_view
	view.set_process(false)
	_check(game.has_ledger(), "Séoul doit avoir des comptes")
	_check(game.upkeep_per_min() > 0.0, "Pas de dépenses récurrentes à Séoul")
	var coins_s: float = game.coins
	_check(view.auto_place("hall"), "Pose d'une salle impossible à Séoul")
	_check(float(game.ledger_totals().get("mobilier", 0.0)) < 0.0, "Achat de mobilier absent des comptes")
	_run(view, game, 120.0)
	var tot: Dictionary = game.ledger_totals()
	_check(float(tot.get("salaires", 0.0)) < 0.0 and float(tot.get("redevances", 0.0)) < 0.0, "Dépenses récurrentes absentes : %s" % tot)
	_check(float(tot.get("billets", 0.0)) > 0.0, "Recettes des billets absentes : %s" % tot)
	_check(game.coins < coins_s, "Les pièces n'ont pas diminué")
	print("comptes Séoul ", tot)

	# Retour à Lyon : plan fixe.
	game.travel_to("lyon")
	_check(not main.airport_view.has_method("auto_place"), "Lyon doit revenir au plan fixe")
	print("vols ", game.stats["flights"], " plan ", game.airports["montreal"]["layout"].size(), " éléments")
	print("RESULTAT: ", "OK" if ok else "ECHEC")
	quit(0 if ok else 1)
	return true
