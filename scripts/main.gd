extends Node3D
## LEONIDA CITY sobre el mapa real de GTA San Andreas (Godot 4).
## Mundo en streaming (chunks fusionados), peatones y trafico por nodos reales, policia, HUD, radio.

const LocalMap := preload("res://scripts/local_map.gd")
const STATIONS := ["RADIO LOS SANTOS", "PLAYBACK FM", "K-DST", "RADIO X", "BOUNCE FM", "K-JAH WEST", "SF-UR"]

var assets: SAAssets
var world: WorldStreamer
var day: DayNight
var player: Player
var director: Director
var audio: SAAudio
var hud: HUD
var wanted_level := 0
var heat := 0.0
var evade_t := 0.0
var started := false
var spawn := Vector3(0, 80, 0)
var shot_at := -1.0
var drive_test := false
var _t := 0.0
var fire_cd := 0.0
var busted_t := 0.0
var dead_t := 0.0
var station_idx := -1
var res_scale := 1.0
var fps_acc := 0.0
var fps_n := 0
var low_n := 0
var hi_n := 0
var start_car: Car = null
var quality := 1
var _last_log := -1
var res_max := 1.0
var perf := false
var perf_step := 0
var chaos: Chaos

func _ready() -> void:
	var data_dir := LocalMap.data_dir()
	if OS.get_cmdline_user_args().has("--costa") or not LocalMap.is_available(data_dir):
		print("Leonida: Costa Violeta (sin mapa local listo o modo Costa solicitado).")
		get_tree().change_scene_to_file.call_deferred("res://costa_violeta.tscn")
		return
	assets = SAAssets.new(data_dir)
	day = DayNight.new()
	add_child(day)
	day.setup(self)
	world = WorldStreamer.new()
	add_child(world)
	world.setup(assets, data_dir)
	player = Player.new()
	add_child(player)
	player.setup(assets, "fam1")
	player.position = spawn
	player.set_physics_process(false)
	audio = SAAudio.new()
	add_child(audio)
	director = Director.new()
	add_child(director)
	director.setup(self, assets)
	hud = HUD.new()
	add_child(hud)
	hud.setup(get_world_3d())
	chaos = Chaos.new()
	add_child(chaos)
	chaos.setup(self, assets)
	var args := OS.get_cmdline_user_args()
	if args.has("--shot"):
		shot_at = 35.0
	drive_test = args.has("--drive")
	perf = args.has("--perf")
	get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	var adapter := RenderingServer.get_video_adapter_name().to_lower()
	_set_quality(0 if (adapter.contains("intel") or adapter.contains("uhd")) else 1)

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		match ev.keycode:
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_F:
				_toggle_car()
			KEY_R:
				if player.in_car != null:
					station_idx = (station_idx + 1) % (STATIONS.size() + 1)
					if station_idx >= STATIONS.size():
						audio.stop_radio()
						hud.toast("Radio apagada", Color("#8a95ad"))
					else:
						audio.play_radio(STATIONS[station_idx])
						hud.toast("♪ " + STATIONS[station_idx], Color("#29e0ff"))
			KEY_H:
				if player.in_car != null:
					audio.play("horn", -8.0, 1.0)
			KEY_F9:
				_add_heat(6.0)
			KEY_G:
				_set_quality((quality + 1) % 3)
				hud.toast("Graficos: " + ["BAJO", "MEDIO", "ALTO"][quality], Color("#29e0ff"))

## 0 = bajo (iGPU), 1 = medio, 2 = alto
func _set_quality(q: int) -> void:
	quality = q
	day.sun.shadow_enabled = q >= 1
	day.env.glow_enabled = q >= 1
	world.load_radius = [220.0, 340.0, 460.0][q]
	world.keep_radius = world.load_radius + 80.0
	director.npc_target = [5, 16, 28][q]
	director.car_target = [0, 6, 13][q]
	res_max = [0.75, 1.0, 1.0][q]
	res_scale = minf(res_scale, res_max)
	get_viewport().scaling_3d_scale = res_scale
	Engine.physics_ticks_per_second = [15, 30, 60][q]

func _ground_y(x: float, z: float, ref: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, ref + 60.0, z), Vector3(x, ref - 60.0, z), 1)
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	return (h["position"] as Vector3).y if not h.is_empty() else ref

func _spawn_start_car() -> void:
	var fwd := Vector3(-sin(player.yaw), 0, -cos(player.yaw))
	var p := player.global_position + fwd * 6.0
	var c := Car.new()
	if c.setup(assets, "infernus", 0, "none"):
		add_child(c)
		c.global_transform = Transform3D(Basis(Vector3.UP, player.yaw + PI * 0.5), Vector3(p.x, _ground_y(p.x, p.z, player.global_position.y) + 0.8, p.z))
		start_car = c

func _nearest_car(maxd := 5.5) -> Car:
	var best: Car = null
	var bd := maxd
	for c in get_tree().get_nodes_in_group("vehicle"):
		if c is Car:
			var d: float = c.global_position.distance_to(player.global_position)
			if d < bd:
				bd = d
				best = c
	return best

func _toggle_car() -> void:
	if not started or player.dead:
		return
	if player.in_car != null:
		var c: Car = player.in_car as Car
		c.driven = false
		player.in_car = null
		player.global_position = c.global_position - c.global_transform.basis.x * 2.4 + Vector3(0, 0.6, 0)
		player.velocity = Vector3.ZERO
		player.visible = true
		player.get_child(0).disabled = false
		player.arm.spring_length = 4.4
		audio.update_engine(false)
		audio.stop_radio()
		station_idx = -1
		player.set_collision_layer_value(2, true)
	else:
		var c := _nearest_car()
		if c == null:
			return
		if c.ai_mode == "police":
			_add_heat(3.0)
		elif c.ai_mode == "traffic" and randf() < 0.4:
			_add_heat(1.0)
		c.ai_mode = "none"
		c.driven = true
		player.in_car = c
		player.visible = false
		player.get_child(0).disabled = true
		player.arm.spring_length = 8.5
		audio.play("horn", -14.0, 1.2)
		hud.toast("Vehiculo: " + c.display_name)

func _add_heat(h: float) -> void:
	heat += h
	evade_t = 0.0
	var w := 5 if heat >= 15.0 else (4 if heat >= 10.0 else (3 if heat >= 6.0 else (2 if heat >= 3.0 else (1 if heat >= 0.9 else 0))))
	if w > wanted_level:
		wanted_level = w
		hud.toast("Nivel de busqueda " + "★".repeat(w), Color("#ffd23d"))

func on_npc_fire(_npc: Node, target: Node) -> void:
	if target == player:
		hurt(7.0)

func hurt(n: float) -> void:
	if player.dead:
		return
	if player.armor > 0.0:
		var a := minf(player.armor, n * 0.7)
		player.armor -= a
		n -= a
	player.hp -= n
	if player.hp <= 0.0:
		_die(false)

func _die(arrest: bool) -> void:
	if player.dead:
		return
	player.dead = true
	dead_t = 3.6
	if player.in_car != null:
		_toggle_car()
	hud.big("ARRESTADO" if arrest else "ABATIDO", Color("#5aa0ff") if arrest else Color("#ff4d6d"))
	player.money = maxi(0, player.money - (200 if arrest else 250))

func _respawn() -> void:
	player.dead = false
	player.hp = 100.0
	var p := Vector3(0, 40, 0)
	player.global_position = Vector3(p.x, _ground_y(p.x, p.z, 0.0) + 1.0, p.z)
	player.velocity = Vector3.ZERO
	wanted_level = 0
	heat = 0.0
	busted_t = 0.0

func _shoot() -> void:
	var cam := player.cam
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * 140.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 | 8 | 16, [player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if Input.is_key_pressed(KEY_SHIFT) and not hit.is_empty():
		chaos.explode(hit["position"], 8.0)  # Shift+clic: bala explosiva
	audio.play("pistol", -9.0, randf_range(0.92, 1.08))
	if hit.is_empty():
		return
	var col: Object = hit["collider"]
	var dirv := (to - from).normalized()
	if col is BlockMonster or col is Dragon:
		col.take_damage(34.0)
	if col is NPC:
		var npc := col as NPC
		var was := npc.dead
		npc.take_damage(34.0, dirv, true)
		if npc.dead and not was:
			_add_heat(2.0 if npc.faction == "police" else 1.2)
			player.money += npc.money
			audio.play("cash", -9.0)
			hud.toast("+$%d" % npc.money, Color("#7dffb0"))
		elif npc.faction == "police":
			_add_heat(1.0)
	elif col is Car:
		var car := col as Car
		if car.ai_mode == "police":
			_add_heat(1.0)
		car.apply_central_impulse(dirv * 400.0)

func _process(dt: float) -> void:
	_t += dt
	if int(_t) % 5 == 0 and int(_t) != _last_log:
		_last_log = int(_t)
		print('T=', _t, ' fps=', Engine.get_frames_per_second(), ' started=', started, ' chunks=', world.stats['chunks'])
	world.update_focus(player.global_position if started else spawn)
	day.advance(dt)
	if not perf:
		_adapt_resolution(dt)
	if not started:
		var r := world.ready_ratio(spawn, 150.0)
		hud.info_l.text = "Cargando San Andreas... %d%%" % int(r * 100.0)
		if r >= 0.99:
			started = true
			player.set_physics_process(true)
			_spawn_start_car()
			hud.toast("Camina hasta el Infernus y pulsa F", Color("#29e0ff"))
		return
	var ppos := player.global_position
	director.update(dt, ppos, wanted_level)
	# disparo / camara
	fire_cd -= dt
	if player.in_car == null and not player.dead and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and fire_cd <= 0.0:
			fire_cd = 0.28
			_shoot()
	if player.in_car != null:
		var car: Car = player.in_car as Car
		player.global_position = car.global_position
		var fwd := -car.global_transform.basis.z
		if absf(Input.get_last_mouse_velocity().x) < 5.0:
			player.yaw = lerp_angle(player.yaw, atan2(-fwd.x, -fwd.z), minf(1.0, dt * 2.5))
		audio.update_engine(true, car.linear_velocity.length())
	# busqueda: pasa el tiempo sin ver policia (grupos cacheados, no cada frame)
	if wanted_level > 0:
		var near_cop := false
		for n in get_tree().get_nodes_in_group("npc"):
			if n is NPC and (n as NPC).faction == "police" and not (n as NPC).dead:
				var dn: float = n.global_position.distance_to(ppos)
				if dn < 110.0:
					near_cop = true
					if dn < 2.4 and player.in_car == null:
						busted_t += dt
		for v in get_tree().get_nodes_in_group("vehicle"):
			if v is Car and (v as Car).ai_mode == "police" and v.global_position.distance_to(ppos) < 90.0:
				near_cop = true
		evade_t = 0.0 if near_cop else evade_t + dt
		if evade_t > 14.0:
			wanted_level = 0
			heat = 0.0
			hud.toast("Ya no te buscan", Color("#7dffb0"))
		if busted_t > 1.8:
			busted_t = 0.0
			_die(true)
	else:
		busted_t = 0.0
	if player.dead:
		dead_t -= dt
		if dead_t <= 0.0:
			_respawn()
	var kmh := 0.0
	var car_hint := ""
	if player.in_car != null:
		kmh = (player.in_car as Car).linear_velocity.length() * 3.6
	elif not player.dead:
		var nc := _nearest_car()
		if nc != null:
			car_hint = "[F] Entrar: " + nc.display_name
	hud.update(dt, {
		"money": player.money, "clock": day.clock_text(), "wanted": wanted_level, "hp": player.hp, "armor": player.armor,
		"in_car": player.in_car != null, "kmh": kmh, "radio": STATIONS[station_idx] if station_idx >= 0 and station_idx < STATIONS.size() else "APAGADA",
		"hint": car_hint, "aiming": player.aiming, "pos": ppos, "yaw": player.yaw,
		"info": "%d FPS  res x%.2f  dc %d  tris %dk  chunks %d  npc %d" % [Engine.get_frames_per_second(), res_scale, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000), world.stats["chunks"], get_tree().get_nodes_in_group("npc").size()]
	})
	if drive_test and _t > 14.0 and player.in_car == null and start_car != null:
		player.global_position = start_car.global_position + Vector3(2.0, 0.5, 0)
		_toggle_car()
	if perf:
		var steps := [[16.0, "base", 0], [22.0, "sin minimapa", 1], [28.0, "sin sombras", 2], [34.0, "sin glow", 3], [40.0, "res 0.5+todo off", 4], [46.0, "sin npc/coches", 5]]
		if perf_step < steps.size() and _t > float(steps[perf_step][0]):
			print("PERF ", steps[perf_step][1], " fps=", Engine.get_frames_per_second(), " dc=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " prims=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " res=", res_scale, " npc=", get_tree().get_nodes_in_group("npc").size(), " cars=", get_tree().get_nodes_in_group("vehicle").size())
			match perf_step:
				0: hud.mini_vp.process_mode = Node.PROCESS_MODE_DISABLED; hud.mini_t = 1e9
				1: day.sun.shadow_enabled = false
				2: day.env.glow_enabled = false
				3: get_viewport().scaling_3d_scale = 0.5
				4:
					for n in get_tree().get_nodes_in_group("npc"): n.queue_free()
					for c in get_tree().get_nodes_in_group("vehicle"): c.queue_free()
					director.npc_target = 0; director.car_target = 0
			perf_step += 1
			if perf_step >= steps.size():
				get_tree().quit()
	if shot_at > 0.0 and _t > shot_at:
		shot_at = -1.0
		var image := get_viewport().get_texture().get_image()
		if image != null and not image.is_empty():
			var status := image.save_png("user://shot.png")
			if status != OK:
				push_warning("No se pudo guardar user://shot.png: %s" % error_string(status))
		print("SHOT chunks=", world.stats["chunks"], " objs=", world.stats["objects"], " npcs=", get_tree().get_nodes_in_group("npc").size(), " cars=", get_tree().get_nodes_in_group("vehicle").size(), " incar=", player.in_car != null, " fps=", Engine.get_frames_per_second(), " res=", res_scale)
		get_tree().quit()

## Resolucion dinamica: busca 60 FPS estables.
func _adapt_resolution(dt: float) -> void:
	fps_acc += dt
	fps_n += 1
	if fps_acc < 0.6:
		return
	var fps := float(fps_n) / fps_acc
	fps_acc = 0.0
	fps_n = 0
	if fps < 54.0:
		low_n += 1
		hi_n = 0
		if low_n >= 2 and res_scale > 0.52:
			low_n = 0
			res_scale = maxf(0.5, res_scale - 0.1)
			get_viewport().scaling_3d_scale = res_scale
	elif fps > 59.0:
		hi_n += 1
		low_n = 0
		if hi_n >= 6 and res_scale < res_max:
			hi_n = 0
			res_scale = minf(res_max, res_scale + 0.05)
			get_viewport().scaling_3d_scale = res_scale
	else:
		low_n = 0
