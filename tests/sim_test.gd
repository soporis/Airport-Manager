extends SceneTree
## Test de fumée headless : simule ~20 minutes de jeu avec un joueur "glouton"
## qui achète toujours l'amélioration la moins chère, puis vérifie la progression.
## Lancer : godot --headless -s tests/sim_test.gd

var _frames := 0


func _initialize() -> void:
	var game = root.get_node("Game")
	root.size = Vector2i(720, 1280)
	game.disable_save = true
	game.reset_game()
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	var game = root.get_node("Game")
	var main = root.get_node("Main")
	var view = main.airport_view
	view.set_process(false)
	var dt := 1.0 / 30.0
	var minutes := int(OS.get_environment("SIM_MINUTES")) if OS.get_environment("SIM_MINUTES") != "" else 20
	var ok := true
	for m in minutes:
		var before: float = game.stats["earned"]
		var pax_before: int = game.stats["pax"]
		var seats_before: int = view.seats_flown
		for i in 60 * 30:
			view.step(dt)
			game.time_offset += dt
			game._process(dt)
			if i % 30 == 0:
				_greedy_buy(game)
				# Le joueur touche les événements avec quelques secondes de retard.
				for e in view.events.size():
					if view.events[e]["t"] > 3.0:
						view.claim_event(e)
						break
		print("min %2d | %-9s | coins %-8s | gagné/min %-8s | vols %d | pax %d | pax en terminal %d | portes %d | événements %d | remplissage %d%% | bus %s | trottoir %d" % [
			m + 1, game.current_airport, GameData.fmt(game.coins), GameData.fmt(game.stats["earned"] - before),
			game.stats["flights"], game.stats["pax"], view.pax.size(), game.gate_count(), view.events_claimed,
			roundi(100.0 * (game.stats["pax"] - pax_before) / maxf(1, view.seats_flown - seats_before)),
			view.buses_done, view.curb.size()])
		if OS.get_environment("SIM_DEBUG") != "":
			var counts := {}
			for p in view.pax:
				counts[p.state] = counts.get(p.state, 0) + 1
			var planes := []
			for pl in view.planes:
				planes.append([pl.state, pl.onboard, pl.boarding, pl.seats])
			print("   etats ", counts, " avions [état, à bord, en route, sièges] ", planes)
	if game.stats["flights"] < 10:
		push_error("Trop peu de vols : %d" % game.stats["flights"])
		ok = false
	if view.events_claimed < minutes / 2:
		push_error("Trop peu d'événements touchés : %d" % view.events_claimed)
		ok = false
	if game.airports["lyon"]["upgrades"]["gates"] < 1:
		push_error("La deuxième porte de Lyon n'a jamais été achetée")
		ok = false
	if view.buses_done["arr"] < 3 or view.buses_done["dep"] < 3:
		push_error("Les bus ne tournent pas : %s" % view.buses_done)
		ok = false
	if game.stats["earned"] <= 1000.0:
		push_error("Revenus trop faibles")
		ok = false
	# Sauvegarde : aller-retour JSON
	var d: Dictionary = JSON.parse_string(JSON.stringify(game.to_dict()))
	var coins: float = game.coins
	game.from_dict(d)
	if absf(game.coins - coins) > maxf(0.01, absf(coins) * 1e-9):
		push_error("Sauvegarde incohérente")
		ok = false
	if OS.get_environment("SIM_DEBUG") != "":
		for b in view.buses:
			print("   bus ", b.kind, " état ", b.state, " pos ", b.pos, " charge ", b.load, " réservés ", b.reserved)
		print("   en attente ", view.pending.size(), " trottoir ", view.curb.size())
	print("RESULTAT: ", "OK" if ok else "ECHEC")
	quit(0 if ok else 1)
	return true


func _greedy_buy(game) -> void:
	for _n in 5:
		# Ouvrir la ligne suivante si possible
		for a in GameData.AIRPORTS:
			if game.can_open(a["id"]) and game.coins >= a["open_cost"]:
				game.open_airport(a["id"])
		var best := ""
		var best_cost := INF
		for k in GameData.UPGRADE_ORDER:
			if not game.upgrade_maxed(k) and game.upgrade_cost(k) < best_cost:
				best_cost = game.upgrade_cost(k)
				best = k
		var zone := ""
		for z in game.zone_ids():
			if not game.zone_open(z) and game.zone_cost(z) < best_cost:
				best_cost = game.zone_cost(z)
				zone = z
		if best_cost > game.coins:
			return
		if zone != "":
			game.buy_zone(zone)
		else:
			game.buy_upgrade(best)
