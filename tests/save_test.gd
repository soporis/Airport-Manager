extends SceneTree
## Test des sauvegardes : une partie d'une ancienne version se charge, et une
## sauvegarde coupée ou abîmée ne fait pas perdre la partie.
## Lancer : godot --headless -s tests/save_test.gd

const PATH := "user://save_test.json"

var ok := true


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error(msg)
		ok = false


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _clean() -> void:
	for ext in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(PATH + ext):
			DirAccess.remove_absolute(PATH + ext)


func _process(_delta: float) -> bool:
	var game = root.get_node("Game")
	game.save_path = PATH
	game.disable_save = false
	_clean()

	# Partie du prototype 0.1 : moins d'améliorations, ni plan libre ni comptes.
	_write(PATH, JSON.stringify({
		"version": 1, "coins": 1234.0, "gems": 7, "current": "lisbonne",
		"airports": {
			"lyon": {"upgrades": {"walk": 5}, "zones": {}, "ipm": 80.0},
			"lisbonne": {"upgrades": {"walk": 3, "amelioration_supprimee": 2}, "zones": {}},
		},
		"crew": {}, "stats": {"pax": 900, "flights": 40, "earned": 5000.0},
	}))
	game.load_game()
	_check(game.coins == 1234.0 and game.gems == 7, "Monnaies perdues")
	_check(game.current_airport == "lisbonne", "Aéroport courant perdu")
	_check(int(game.airports["lyon"]["upgrades"]["walk"]) == 5, "Niveaux de Lyon perdus")
	_check(int(game.airports["lisbonne"]["upgrades"]["walk"]) == 3, "Niveaux de Lisbonne perdus")
	_check(game.airports["lyon"]["upgrades"].size() > 1, "Nouvelles améliorations absentes")

	# Deux sauvegardes, puis la dernière est coupée en plein milieu.
	game.save_game()
	game.coins = 2000.0
	game.save_game()
	_write(PATH, FileAccess.get_file_as_string(PATH).left(60))
	game.coins = 0.0
	game.load_game()
	_check(game.coins == 1234.0, "Copie de secours non utilisée : %s" % game.coins)

	# Enregistrer par-dessus un fichier abîmé garde la copie de secours, puis tout redevient normal.
	game.coins = 3000.0
	game.save_game()
	_check(float(game._read_save(PATH + ".bak").get("coins", 0.0)) == 1234.0, "Copie de secours écrasée")
	game.coins = 0.0
	game.load_game()
	_check(game.coins == 3000.0, "Dernière sauvegarde non relue")

	# Coupure entre les deux renommages : il ne reste que la copie de secours.
	DirAccess.remove_absolute(PATH)
	game.coins = 0.0
	game.load_game()
	_check(game.coins == 1234.0, "Partie perdue sans fichier principal")

	_clean()
	game.disable_save = true
	print("RESULTAT: ", "OK" if ok else "ECHEC")
	quit(0 if ok else 1)
	return true
