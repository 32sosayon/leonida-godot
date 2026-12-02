extends SceneTree

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var m := MapaCompartido.cargar("res://mapa_compartido/mapa_compartido.json")
	if m.is_empty() or m["distritos"]["costa_violeta"]["edificios"].size() != 24:
		push_error("Mapa compartido ausente o incompleto.")
		quit(1)
		return
	if not WorldStreamer.has_local_data():
		change_scene_to_file("res://main.tscn")
		for i in 8:
			await process_frame
		if current_scene == null or current_scene.scene_file_path != "res://costa_violeta.tscn":
			push_error("El inicio sin archivos externos no abre Costa Violeta.")
			quit(1)
			return
	print("OK: mapa compartido y arranque sin datos externos")
	quit()
