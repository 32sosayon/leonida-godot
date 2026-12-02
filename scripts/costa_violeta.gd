extends Node3D

const SharedMap := preload("res://mapa_compartido/mapa_compartido.gd")
const START := Vector3(5.0, 1.0, 28.0)
const CAR_START := Vector3(2.5, 0.67, 24.0)
const ROUTE := [
	Vector3(2.5, 0.0, -35.0), Vector3(-54.0, 0.0, -69.5),
	Vector3(-92.5, 0.0, 0.0), Vector3(-55.0, 0.0, 62.5),
	Vector3(2.5, 0.0, 34.0)
]

var palette: Dictionary = {}
var player := CharacterBody3D.new()
var car := CharacterBody3D.new()
var player_shape: CollisionShape3D
var camera := Camera3D.new()
var pivot := Node3D.new()
var arm := SpringArm3D.new()
var beacon: Node3D
var avatar: Node3D
var wheels: Array[MeshInstance3D] = []
var status := Label.new()
var detail := Label.new()
var driving := false
var heading := 0.0
var pitch := -0.22
var speed := 0.0
var elapsed := 0.0
var checkpoint := 0
const GHOST_PATH := "user://costa_ghost_v1.cfg"
const GHOST_HZ := 10.0
const GHOST_LIMIT := 6000
var ghost := MeshInstance3D.new()
var record := PackedVector4Array()
var personal_best := PackedVector4Array()
var best_seconds := 0.0
var race_active := false
var race_finished := false
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.seed = 81263
	_register_actions()
	_light_world()
	_build_district()
	_build_actors()
	_build_hud()
	var shell := BoxMesh.new()
	shell.size = Vector3(1.85, 0.76, 3.6)
	var tint := StandardMaterial3D.new()
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.albedo_color = Color(0.33, 0.93, 1.0, 0.34)
	ghost.mesh = shell
	ghost.material_override = tint
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ghost)
	_load_ghost()
	_reset()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _register_actions() -> void:
	var bindings := {
		"coast_forward": KEY_W, "coast_back": KEY_S, "coast_left": KEY_A,
		"coast_right": KEY_D, "coast_brake": KEY_SPACE, "coast_sprint": KEY_SHIFT,
		"coast_use": KEY_F, "coast_reset": KEY_R
	}
	for action: String in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var key := InputEventKey.new()
			key.physical_keycode = bindings[action]
			InputMap.action_add_event(action, key)

func _light_world() -> void:
	var cycle := preload("res://scripts/day_night.gd").new()
	add_child(cycle)
	cycle.hour = 18.9
	cycle.rate = 0.0025
	cycle.setup(self)
	cycle.env.adjustment_saturation = 1.10
	cycle.env.adjustment_contrast = 1.05
	cycle.env.fog_density = 0.0015

func _material(tint: Color, emission: float) -> StandardMaterial3D:
	var key := Vector4(tint.r, tint.g, tint.b, emission)
	if not palette.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.roughness = 0.82
		if emission > 0.0:
			material.emission_enabled = true
			material.emission = tint
			material.emission_energy_multiplier = emission
		palette[key] = material
	return palette[key]

func _mesh(parent: Node3D, geometry: Mesh, at: Vector3, tint: Color, glow := 0.0) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = geometry
	instance.material_override = _material(tint, glow)
	instance.position = at
	parent.add_child(instance)
	return instance

func _box(parent: Node3D, at: Vector3, size: Vector3, tint: Color, solid := false, glow := 0.0) -> MeshInstance3D:
	var geometry := BoxMesh.new()
	geometry.size = size
	var instance := _mesh(parent, geometry, at, tint, glow)
	if solid:
		var body := StaticBody3D.new()
		instance.add_child(body)
		var bounds := BoxShape3D.new()
		bounds.size = size
		_set_shape(body, bounds)
	return instance

func _set_shape(body: CollisionObject3D, shape: Shape3D) -> CollisionShape3D:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	return collider

func _cylinder(parent: Node3D, at: Vector3, height: float, radius: float, tint: Color) -> MeshInstance3D:
	var geometry := CylinderMesh.new()
	geometry.radial_segments = 10
	geometry.height = height
	geometry.top_radius = radius
	geometry.bottom_radius = radius
	return _mesh(parent, geometry, at, tint)

func _build_district() -> void:
	var asphalt := Color("#292c3b")
	var paving := Color("#bda9ac")
	_box(self, Vector3(-44, -0.51, -3), Vector3(136, 1, 162), asphalt, true)
	_box(self, Vector3(19, -0.18, -3), Vector3(24, 0.35, 162), Color("#dec19d"), true)
	var ocean := _box(self, Vector3(90, -0.48, 0), Vector3(150, 0.12, 300), Color("#28788d"))
	var water := ShaderMaterial.new()
	var wave := Shader.new()
	wave.code = "shader_type spatial; render_mode cull_disabled; varying vec2 p; void vertex(){p=(MODEL_MATRIX*vec4(VERTEX,1.0)).xz;} void fragment(){float t=TIME; float a=sin(p.x*1.2+p.y*.18-t*1.45)+sin(p.y*.52-p.x*.9+t); ALBEDO=mix(vec3(.035,.19,.25),vec3(.12,.53,.56),smoothstep(-1.4,1.8,a)); ROUGHNESS=.24;}"
	water.shader = wave
	ocean.material_override = water
	for x: float in [-97.0, -7.0, 7.0]:
		_box(self, Vector3(x, 0.065, -3), Vector3(1.5, 0.15, 158), paving, true)
	for z: float in [-75.0, 70.0]:
		_box(self, Vector3(-47, 0.065, z), Vector3(104, 0.15, 1.5), paving, true)
	for i in range(-16, 17):
		var z := float(i) * 4.0
		for x: float in [0.0, -92.5]:
			_box(self, Vector3(x, 0.005, z), Vector3(0.14, 0.022, 1.9), Color("#f8c878"))
	for i in range(-21, 1):
		for z: float in [-69.5, 62.5]:
			_box(self, Vector3(i * 4.0, 0.005, z), Vector3(1.9, 0.022, 0.14), Color("#f8c878"))
	var shared: Dictionary = SharedMap.cargar("res://mapa_compartido/mapa_compartido.json")
	if shared.is_empty():
		_build_fallback_district()
	else:
		var coast: Dictionary = shared["distritos"]["costa_violeta"]
		for e: Dictionary in coast["edificios"]:
			_facade(Vector3(float(e["x"]), 0, float(e["z"])), float(e["alto"]), Color(str(e["tono"])), str(e.get("letrero", "")))
		for p: Dictionary in coast["palmeras"]:
			_palm(Vector3(float(p["x"]), 0, float(p["z"])), float(p["alto"]))
		for l: Dictionary in coast["farolas"]:
			_lamp(Vector3(float(l["x"]), 0, float(l["z"])), Color(str(l["color"])))
	for i in 30:
		_box(self, Vector3(27.8, 0.34, -75 + i * 5.1), Vector3(0.23, 0.75, 0.23), Color("#826d78"))
	_box(self, Vector3(27.8, 0.72, -1), Vector3(0.23, 0.11, 149), Color("#826d78"))
	_box(self, Vector3(18, 0.018, -3), Vector3(4, 0.055, 160), paving)
	for x: float in [-110.0, 29.5]:
		var boundary := _box(self, Vector3(x, 0.6, -3), Vector3(0.3, 1.3, 162), paving, true)
		boundary.hide()
	for z: float in [-83.5, 77.0]:
		var boundary := _box(self, Vector3(-42, 0.6, z), Vector3(144, 1.3, 0.3), paving, true)
		boundary.hide()

func _build_fallback_district() -> void:
	var signs := ["HOTEL VIOLETA", "SALON LUNA", "PASEO AZUL", "CLUB MAREA", "RADIO COSTA", "CAFÉ PALMA"]
	var tones := [Color("#e7aab6"), Color("#84c3b9"), Color("#ece0bf"), Color("#a2b5dc")]
	for row in range(6):
		var z := -54.0 + row * 21.0
		for col in range(4):
			var x := -18.0 - col * 20.5
			_facade(Vector3(x, 0, z), rng.randf_range(9.0, 20.0), tones[(row + col) % 4], signs[row] if col == 0 else "")
		_palm(Vector3(11.0, 0.0, z + 3.0), rng.randf_range(4.2, 6.5))
		_lamp(Vector3(8.6, 0, z - 4.0), Color("#ffb1ae") if row % 2 == 0 else Color("#68d7ff"))

func _facade(at: Vector3, height: float, tint: Color, title: String) -> void:
	var b := Node3D.new()
	b.position = at
	add_child(b)
	var neon := Color("#ff58b6") if tint.r > 0.7 else Color("#47e7ed")
	_box(b, Vector3(0, height * 0.5, 0), Vector3(13, height, 16), tint, true)
	_box(b, Vector3(0, height + 0.5, 0), Vector3(10.4, 1.0, 12.7), tint.lightened(0.22))
	_box(b, Vector3(0, height + 1.45, 0), Vector3(6.1, 0.92, 8.3), tint)
	for level in range(1, int(height / 2.7)):
		for side in range(-2, 3):
			var at_window := Vector3(6.53, 1.0 + level * 2.52, side * 2.85)
			var lit := rng.randf() < 0.45
			_box(b, at_window, Vector3(0.1, 1.03, 1.75), Color("#f7c886") if lit else Color("#333652"),  false, 0.55 if lit else 0.0)
		_box(b, Vector3(6.57, level * 2.52 + 0.28, 0), Vector3(0.35, 0.13, 16.3), tint.lightened(0.25))
	_box(b, Vector3(6.7, height - 0.5, 0), Vector3(0.2, 0.11, 16.2), neon, false, 1.9)
	if title.is_empty():
		return
	_box(b, Vector3(7.2, 2.8, 0), Vector3(1.6, 0.16, 8.4), neon, false, 1.35)
	_box(b, Vector3(6.63, 1.25, 0), Vector3(0.12, 2.5, 3.3), Color("#30324a"))
	var text := Label3D.new()
	text.position = Vector3(6.76, 4.0, 0)
	text.rotation.y = PI * 0.5
	text.pixel_size = 0.02
	text.font_size = 52
	text.outline_size = 9
	text.text = title
	text.modulate = neon.lightened(0.45)
	b.add_child(text)

func _palm(at: Vector3, height: float) -> void:
	var trunk := _cylinder(self, at + Vector3.UP * height * 0.5, height, 0.18, Color("#754f4b"))
	trunk.rotation.z = -0.09
	for i in 8:
		var yaw := i * TAU / 8.0
		var frond := SphereMesh.new()
		frond.radial_segments = 8
		frond.rings = 4
		var crown := at + Vector3(0.24, height, 0)
		crown += Vector3(sin(yaw), 0.02, cos(yaw)) * 0.89
		var leaf := _mesh(self, frond, crown, Color("#3b7864").darkened((i % 3) * 0.09))
		leaf.scale = Vector3(0.52, 0.19, 3.3)
		leaf.rotation = Vector3(0.18, yaw, 0.0)

func _lamp(at: Vector3, tint: Color) -> void:
	_cylinder(self, at + Vector3.UP * 2.0, 4.0, 0.085, Color("#504652"))
	_box(self, at + Vector3.UP * 4.0, Vector3(0.63, 0.15, 0.63), tint, false, 1.5)
	var light := OmniLight3D.new()
	light.position = at + Vector3.UP * 3.85
	light.light_color = tint
	light.light_energy = 0.82
	light.omni_range = 8.0
	add_child(light)

func _build_actors() -> void:
	add_child(player)
	player.collision_layer = 2
	player.collision_mask = 1 | 4
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.33
	capsule.height = 1.75
	player_shape = _set_shape(player, capsule)
	avatar = Node3D.new()
	player.add_child(avatar)
	_box(avatar, Vector3(0, 0.19, 0), Vector3(0.58, 0.62, 0.3), Color("#56cbbf"))
	for sign: float in [-1.0, 1.0]:
		_box(avatar, Vector3(sign * 0.14, -0.42, 0.02), Vector3(0.24, 0.78, 0.26), Color("#26293d"))
		_box(avatar, Vector3(sign * 0.4, 0.1, 0), Vector3(0.17, 0.62, 0.19), Color("#347f81"))
	var head := SphereMesh.new()
	head.radius = 0.22
	head.height = 0.44
	_mesh(avatar, head, Vector3(0, 0.66, 0), Color("#b67e65"))
	add_child(car)
	car.collision_layer = 4
	car.collision_mask = 1 | 2
	var hull := BoxShape3D.new()
	hull.size = Vector3(1.86, 0.9, 4.14)
	_set_shape(car, hull)
	var pink := Color("#ce466f")
	_box(car, Vector3.ZERO, Vector3(1.87, 0.55, 4.13), pink)
	_box(car, Vector3(0, 0.15, -1.22), Vector3(1.77, 0.21, 1.54), pink.lightened(0.16))
	_box(car, Vector3(0, 0.39, 0.16), Vector3(1.47, 0.55, 1.91), Color("#27384d"))
	_box(car, Vector3(0, 0.7, 0.18), Vector3(1.48, 0.1, 1.42), pink)
	for sign: float in [-1.0, 1.0]:
		_box(car, Vector3(0.62 * sign, 0.07, -2.075), Vector3(0.45, 0.14, 0.08), Color("#fff0ba"), false, 1.4)
		_box(car, Vector3(0.65 * sign, 0.04, 2.075), Vector3(0.36, 0.12, 0.08), Color("#ff243c"), false, 1.7)
		for z: float in [-1.27, 1.31]:
			var wheel := _cylinder(car, Vector3(sign * 0.86, -0.34, z), 0.25, 0.34, Color("#20212a"))
			wheel.rotation.z = PI * 0.5
			wheels.append(wheel)
	add_child(pivot)
	pivot.add_child(arm)
	arm.collision_mask = 1
	arm.margin = 0.17
	arm.add_excluded_object(player.get_rid())
	arm.add_excluded_object(car.get_rid())
	arm.add_child(camera)
	camera.current = true
	camera.fov = 71
	camera.far = 330
	beacon = Node3D.new()
	add_child(beacon)
	for sign: float in [-1.0, 1.0]:
		_box(beacon, Vector3(sign * 2.65, 1.25, 0), Vector3(0.16, 2.5, 0.16), Color("#5afbe6"), false, 1.7)
	_box(beacon, Vector3(0, 2.5, 0), Vector3(5.45, 0.13, 0.15), Color("#5afbe6"), false, 1.7)

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var panel := PanelContainer.new()
	panel.position = Vector2(25, 25)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#181727df")
	style.border_color = Color("#ef649d")
	style.border_width_left = 3
	style.content_margin_left = 16
	style.content_margin_right = 18
	style.content_margin_top = 10
	style.content_margin_bottom = 11
	panel.add_theme_stylebox_override("panel", style)
	hud.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	var title := Label.new()
	title.text = "COSTA VIOLETA"
	title.add_theme_color_override("font_color", Color("#ff8dc4"))
	title.add_theme_font_size_override("font_size", 24)
	stack.add_child(title)
	stack.add_child(status)
	detail.modulate = Color("#b4e9e4")
	stack.add_child(detail)

func _reset() -> void:
	driving = false
	player.position = START
	player.velocity = Vector3.ZERO
	player.show()
	player.collision_layer = 2
	player.collision_mask = 1 | 4
	car.position = CAR_START
	car.rotation = Vector3.ZERO
	car.velocity = Vector3.ZERO
	heading = 0.0
	speed = 0.0
	race_active = false
	race_finished = false
	checkpoint = 0
	elapsed = 0.0
	record.clear()
	ghost.hide()
	beacon.hide()
	pivot.position = START + Vector3.UP * 0.55

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		heading = wrapf(heading - event.relative.x * 0.0027, -PI, PI)
		pitch = clampf(pitch - event.relative.y * 0.0027, -0.8, 0.17)

func _physics_process(dt: float) -> void:
	if Input.is_action_just_pressed("coast_reset"):
		_reset()
	if Input.is_action_just_pressed("coast_use"):
		_toggle_vehicle()
	var input := Input.get_vector("coast_left", "coast_right", "coast_forward", "coast_back")
	if driving:
		_drive(input, dt)
	else:
		_walk(input, dt)
	_update_race(dt)
	var subject := car if driving else player
	pivot.position = pivot.position.lerp(subject.position + Vector3.UP * (1.16 if driving else 0.57), 1.0 - exp(-12.0 * dt))
	pivot.rotation = Vector3(pitch, heading, 0)
	arm.spring_length = lerpf(arm.spring_length, 6.3 if driving else 3.6, 1.0 - exp(-9.0 * dt))
	_update_hud()

func _toggle_vehicle() -> void:
	if driving:
		if absf(speed) > 2.0:
			return
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = player_shape.shape
		query.collision_mask = 1 | 4
		for side: float in [1.0, -1.0]:
			var exit := car.position + car.basis.x * side * 1.85 + Vector3.UP * 0.29
			query.transform = Transform3D(Basis.IDENTITY, exit)
			if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
				player.position = exit
				player.velocity = Vector3.ZERO
				player.collision_layer = 2
				player.collision_mask = 1 | 4
				player.show()
				driving = false
				speed = 0.0
				return
	elif player.position.distance_to(car.position) < 3.8:
		driving = true
		player.hide()
		player.collision_layer = 0
		player.collision_mask = 0
		heading = car.rotation.y
		if not race_active and not race_finished:
			race_active = true
			_capture_ghost_frame()
			_show_checkpoint()

func _walk(input: Vector2, dt: float) -> void:
	var dir := Vector3(input.x, 0, input.y).rotated(Vector3.UP, heading)
	var target := dir * (7.1 if Input.is_action_pressed("coast_sprint") else 4.3)
	player.velocity.x = move_toward(player.velocity.x, target.x, 30.0 * dt)
	player.velocity.z = move_toward(player.velocity.z, target.z, 30.0 * dt)
	player.velocity.y -= 24.0 * dt
	if player.is_on_floor() and Input.is_action_just_pressed("coast_brake"):
		player.velocity.y = 6.9
	if dir.length_squared() > 0.01:
		avatar.rotation.y = lerp_angle(avatar.rotation.y, atan2(-dir.x, -dir.z), 1.0 - exp(-14.0 * dt))
	player.move_and_slide()

func _drive(input: Vector2, dt: float) -> void:
	var throttle := -input.y
	var handbrake := Input.is_action_pressed("coast_brake")
	var goal := throttle * (30.0 if throttle >= 0.0 else 8.0)
	var acceleration := 10.0 if absf(throttle) > 0.01 else 3.3
	if throttle * speed < -0.1:
		acceleration = 21.0
	speed = move_toward(speed, 0.0 if handbrake else goal, (23.0 if handbrake else acceleration) * dt)
	var steer_rate := (0.45 if handbrake else 0.35) + 1.62 / (1.0 + absf(speed) * 0.047)
	car.rotation.y = wrapf(car.rotation.y - input.x * steer_rate * clampf(speed / 4.0, -1.0, 1.0) * dt, -PI, PI)
	var wanted := -car.basis.z * speed
	var current := Vector3(car.velocity.x, 0, car.velocity.z)
	var traction := 3.5 if handbrake else 11.0
	current = current.lerp(wanted, 1.0 - exp(-traction * dt))
	car.velocity = Vector3(current.x, car.velocity.y - 24.0 * dt, current.z)
	car.move_and_slide()
	if car.is_on_wall():
		speed = move_toward(speed, 0.0, 35.0 * dt)
	heading = lerp_angle(heading, car.rotation.y, 1.0 - exp(-4.2 * dt))
	for wheel in wheels:
		wheel.rotate_object_local(Vector3.UP, speed * dt / 0.34)

func _show_checkpoint() -> void:
	beacon.position = ROUTE[checkpoint]
	beacon.rotation.y = PI * 0.5 if checkpoint in [1, 3] else 0.0
	beacon.show()

func _capture_ghost_frame() -> void:
	var at := car.position
	record.append(Vector4(at.x, at.y, at.z, car.rotation.y))

func _draw_ghost(t: float) -> void:
	var f := t * GHOST_HZ
	var index := floori(f)
	if personal_best.is_empty() or index >= personal_best.size():
		ghost.hide()
		return
	var a := personal_best[index]
	var b := personal_best[mini(index + 1, personal_best.size() - 1)]
	var blend := f - float(index)
	ghost.position = Vector3(a.x, a.y, a.z).lerp(Vector3(b.x, b.y, b.z), blend)
	ghost.rotation.y = lerp_angle(a.w, b.w, blend)
	ghost.show()

func _valid_ghost(seconds: float, frames: PackedVector4Array) -> bool:
	if not is_finite(seconds) or seconds <= 0.0 or seconds * GHOST_HZ >= GHOST_LIMIT:
		return false
	if frames.size() != floori(seconds * GHOST_HZ) + 1:
		return false
	for frame in frames:
		if not frame.is_finite() or Vector3(frame.x, frame.y, frame.z).length_squared() > 1.0e8:
			return false
	return true

func _load_ghost() -> void:
	var file := ConfigFile.new()
	if file.load(GHOST_PATH) != OK:
		return
	var frames: Variant = file.get_value("record", "frames", PackedVector4Array())
	var seconds: Variant = file.get_value("record", "seconds", 0.0)
	if frames is PackedVector4Array and (seconds is float or seconds is int) and _valid_ghost(float(seconds), frames):
		personal_best = frames
		best_seconds = float(seconds)

func _save_ghost() -> void:
	if (best_seconds > 0.0 and elapsed >= best_seconds) or not _valid_ghost(elapsed, record):
		return
	personal_best = record.duplicate()
	best_seconds = elapsed
	var file := ConfigFile.new()
	file.set_value("record", "frames", personal_best)
	file.set_value("record", "seconds", best_seconds)
	if file.save(GHOST_PATH) != OK:
		push_warning("No se pudo guardar el fantasma de Costa Violeta.")

func _update_race(dt: float) -> void:
	if not race_active:
		return
	elapsed += dt
	while record.size() <= floori(elapsed * GHOST_HZ) and record.size() < GHOST_LIMIT:
		_capture_ghost_frame()
	_draw_ghost(elapsed)
	if not driving or car.position.distance_to(ROUTE[checkpoint]) >= 5.0:
		return
	checkpoint += 1
	if checkpoint == ROUTE.size():
		race_active = false
		race_finished = true
		_save_ghost()
		ghost.hide()
		beacon.hide()
	else:
		_show_checkpoint()

func _update_hud() -> void:
	if race_finished:
		status.text = "Vuelta completada · %.2f s" % elapsed
	elif race_active:
		status.text = "Control %d/%d · %.1f s · %03d km/h" % [checkpoint + 1, ROUTE.size(), elapsed, roundi(absf(speed) * 3.6)]
	else:
		status.text = "Sube al coche rosa para iniciar la contrarreloj"
	if best_seconds > 0.0:
		status.text += " · Récord %.2f s" % best_seconds
	detail.text = "WASD  Conducir   ESPACIO  Freno de mano   F  Salir detenido   R  Reiniciar" if driving else "WASD  Caminar   RATÓN  Cámara   F  Subir   ESPACIO  Saltar   R  Reiniciar"
