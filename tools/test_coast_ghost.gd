extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _check(value: bool, label: String) -> bool:
	if not value:
		push_error(label)
	return value

func _run() -> void:
	var game: Node3D = load("res://costa_violeta.tscn").instantiate()
	root.add_child(game)
	game.player.position = game.car.position + Vector3(1.7, 0, 0)
	game._toggle_vehicle()
	var ok := _check(game.race_active, "subir al auto inicia la carrera")
	for point in game.ROUTE:
		game.car.position = point
		game._update_race(0.4)
	ok = _check(game.race_finished and is_equal_approx(game.best_seconds, 2.0), "vuelta válida guarda marca") and ok
	ok = _check(game.personal_best.size() == 21, "muestras a 10 Hz") and ok
	game._reset()
	game.player.position = game.car.position + Vector3(1.7, 0, 0)
	game._toggle_vehicle()
	game._update_race(0.05)
	ok = _check(game.ghost.visible and not game.ghost is CollisionObject3D, "fantasma visible sin colisión") and ok
	for point in game.ROUTE:
		game.car.position = point
		game._update_race(0.5)
	ok = _check(is_equal_approx(game.best_seconds, 2.0), "vuelta lenta no reemplaza el récord") and ok
	game.best_seconds = 0.0
	game.personal_best.clear()
	game._load_ghost()
	ok = _check(is_equal_approx(game.best_seconds, 2.0), "récord guardado y recargado") and ok
	ok = _check(not game._valid_ghost(-3.0, PackedVector4Array()), "rechaza datos inválidos") and ok
	if ok:
		print("PASS fantasma contrarreloj (7 comprobaciones)")
	quit(0 if ok else 1)
