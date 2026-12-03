class_name WorldStreamer
extends Node3D
## Mundo REAL de GTA San Andreas con streaming por chunks de 200 m.
## Cada chunk se hornea en un hilo: se fusiona la geometría por textura (pocas draw calls)
## y se genera la colisión trimesh. En el hilo principal solo se crean nodos y se cargan texturas con presupuesto.

const CHUNK := 200.0
const SKIP_PREFIX := ["lod", "_lod"]

var assets: SAAssets
var data_dir: String
var baked_dir: String
var available := {}
var chunks := {}                  # key -> {state, body, meshes:[], x, z}
var load_radius := 400.0
var keep_radius := 540.0
var _shadow_t := 0.0
var _models := {}                 # nombre -> Dictionary|null  (caché compartida entre hilos)
var _mutex := Mutex.new()
var _results: Array = []
var _result_mutex := Mutex.new()
var _pending_tex: Array = []      # {mesh, surf, tex}
var _inflight := 0
var max_inflight := 2
var stats := {"chunks": 0, "objects": 0, "tris": 0}
var focus := Vector3.ZERO
var _focus_t := 0.0
var materials := {}
var tex_lists := {}              # "0" solido, "1" follaje -> [nombres]
var page_size := 512
var _page_mats := {}             # "cls_page" -> ShaderMaterial
var _page_state := {}            # "cls_page" -> "idle"|"building"|"ready"
var _page_results: Array = []
var _page_queue: Array = []
var _page_busy := false
var _shader_solid: Shader
var _shader_foliage: Shader

func setup(p_assets: SAAssets, p_dir: String) -> void:
	assets = p_assets
	data_dir = p_dir
	baked_dir = ProjectSettings.globalize_path("res://baked")
	var idx: Variant = {}
	var idx_path := baked_dir.path_join("index.json")
	if FileAccess.file_exists(idx_path):
		idx = JSON.parse_string(FileAccess.get_file_as_string(idx_path))
	if not (idx is Dictionary):
		push_warning("WorldStreamer: baked/index.json ausente o corrupto; se omite el streaming.")
		idx = {}
	for k in idx:
		available[str(k)] = true
	var tl: Variant = {}
	var textures_path := baked_dir.path_join("textures.json")
	if FileAccess.file_exists(textures_path):
		tl = JSON.parse_string(FileAccess.get_file_as_string(textures_path))
	if not (tl is Dictionary) or not tl.has("page") or not tl.has("solid") or not tl.has("foliage"):
		push_warning("WorldStreamer: baked/textures.json ausente o corrupto; se usan texturas vacias.")
		tl = {"page": 512, "solid": [], "foliage": []}
	page_size = int(tl["page"])
	tex_lists = {"0": tl["solid"], "1": tl["foliage"]}
	var code := "shader_type spatial;
render_mode %s;
uniform sampler2DArray tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float ready = 0.0;
varying flat float layer;
void vertex() { layer = UV2.x; }
void fragment() {
	vec4 c = texture(tex, vec3(UV, layer));
%s	ALBEDO = mix(vec3(0.5), c.rgb, ready);
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
}
"
	_shader_solid = Shader.new()
	_shader_solid.code = code % ["cull_back", ""]
	_shader_foliage = Shader.new()
	_shader_foliage.code = code % ["cull_disabled", "	if (ready > 0.5 && c.a < 0.45) discard;
"]

func key_of(cx: int, cz: int) -> String:
	return "%d_%d" % [cx, cz]

func is_ready_at(p: Vector3) -> bool:
	var k := key_of(int(floor(p.x / CHUNK)), int(floor(p.z / CHUNK)))
	if not available.has(k):
		return true
	return chunks.has(k) and chunks[k]["state"] == "ready"

func ready_ratio(p: Vector3, rad: float) -> float:
	var total := 0
	var ok := 0
	for cx in range(int(floor((p.x - rad) / CHUNK)), int(floor((p.x + rad) / CHUNK)) + 1):
		for cz in range(int(floor((p.z - rad) / CHUNK)), int(floor((p.z + rad) / CHUNK)) + 1):
			var k := key_of(cx, cz)
			if available.has(k):
				total += 1
				if chunks.has(k) and chunks[k]["state"] == "ready":
					ok += 1
	return 1.0 if total == 0 else float(ok) / float(total)

func update_focus(p: Vector3) -> void:
	focus = p
	var dt := get_process_delta_time()
	var c0x := int(floor((p.x - load_radius) / CHUNK))
	var c1x := int(floor((p.x + load_radius) / CHUNK))
	var c0z := int(floor((p.z - load_radius) / CHUNK))
	var c1z := int(floor((p.z + load_radius) / CHUNK))
	var wanted: Array = []
	for cx in range(c0x, c1x + 1):
		for cz in range(c0z, c1z + 1):
			var k := key_of(cx, cz)
			if not available.has(k) or chunks.has(k):
				continue
			var d := Vector2((cx + 0.5) * CHUNK - p.x, (cz + 0.5) * CHUNK - p.z).length()
			if d > load_radius + 90.0:
				continue
			wanted.append({"k": k, "cx": cx, "cz": cz, "d": d})
	wanted.sort_custom(func(a, b): return a["d"] < b["d"])
	for w in wanted:
		if _inflight >= max_inflight:
			break
		chunks[w["k"]] = {"state": "baking", "x": w["cx"], "z": w["cz"], "meshes": [], "body": null, "objs": 0, "tris": 0}
		_inflight += 1
		WorkerThreadPool.add_task(_bake.bind(w["k"]), false, "bake " + w["k"])
	# sombras solo en chunks cercanos — throttle cada 2 s
	_shadow_t -= dt
	if _shadow_t <= 0.0:
		_shadow_t = 2.0
		for k2 in chunks:
			var c2: Dictionary = chunks[k2]
			if c2["state"] != "ready":
				continue
			var dist2 := Vector2((c2["x"] + 0.5) * CHUNK - p.x, (c2["z"] + 0.5) * CHUNK - p.z).length()
			# sombras
			var near := dist2 < 190.0
			var shadow_val := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if near else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if c2.get("shadow_near", !near) != near:
				c2["shadow_near"] = near
				for mi in c2["meshes"]:
					if is_instance_valid(mi):
						mi.cast_shadow = shadow_val
			# colision solo en chunks cercanos (<= 160 m): desconectar del espacio fisico los lejanos
			var phys_active := dist2 <= 160.0
			if c2.get("phys_active", !phys_active) != phys_active:
				c2["phys_active"] = phys_active
				var body: Node = c2.get("body")
				if body != null and is_instance_valid(body):
					var sb := body as StaticBody3D
					if phys_active:
						PhysicsServer3D.body_set_space(sb.get_rid(), get_world_3d().get_space())
					else:
						PhysicsServer3D.body_set_space(sb.get_rid(), RID())
	# descarga lejana
	var drop: Array = []
	for k in chunks:
		var c: Dictionary = chunks[k]
		if c["state"] != "ready":
			continue
		var d2 := Vector2((c["x"] + 0.5) * CHUNK - p.x, (c["z"] + 0.5) * CHUNK - p.z).length()
		if d2 > keep_radius:
			drop.append(k)
	for k in drop:
		_unload(k)

func _unload(k: String) -> void:
	var c: Dictionary = chunks[k]
	for m in c["meshes"]:
		if is_instance_valid(m):
			m.queue_free()
	if c["body"] != null and is_instance_valid(c["body"]):
		c["body"].queue_free()
	stats["chunks"] -= 1
	stats["objects"] -= int(c["objs"])
	stats["tris"] -= int(c["tris"])
	chunks.erase(k)

## Se ejecuta en un hilo de trabajo: lee el binario pre-horneado (tools/bake_chunks.js).
func _bake(key: String) -> void:
	var out := {"key": key, "tex": [], "mesh": null, "shape": null, "objs": 0, "tris": 0}
	var base := baked_dir.path_join("c_" + key)
	var meta = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
	if meta is Dictionary:
		var bytes := FileAccess.get_file_as_bytes(base + ".bin")
		var mesh := ArrayMesh.new()
		for s in meta["surfaces"]:
			var vc := int(s["vc"])
			var off := int(s["off"])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = bytes.slice(off, off + vc * 12).to_vector3_array()
			arrays[Mesh.ARRAY_NORMAL] = bytes.slice(off + vc * 12, off + vc * 24).to_vector3_array()
			arrays[Mesh.ARRAY_TEX_UV] = bytes.slice(off + vc * 24, off + vc * 32).to_vector2_array()
			arrays[Mesh.ARRAY_TEX_UV2] = bytes.slice(off + vc * 32, off + vc * 40).to_vector2_array()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			out["tex"].append("%d_%d" % [int(s["cls"]), int(s["page"])])
		out["mesh"] = mesh
		var cnt := int(meta["colVerts"])
		if cnt >= 3:
			var coff := int(meta["colOff"])
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(bytes.slice(coff, coff + cnt * 12).to_vector3_array())
			out["shape"] = shape
		out["objs"] = int(meta["objs"])
		out["tris"] = int(meta["tris"])
	_result_mutex.lock()
	_results.append(out)
	_result_mutex.unlock()

func _process(_dt: float) -> void:
	# integrar como máximo un chunk por frame; saltar pages si se acaba de integrar uno
	var r = null
	_result_mutex.lock()
	if _results.size() > 0:
		r = _results.pop_front()
	_result_mutex.unlock()
	if r != null:
		_inflight = maxi(0, _inflight - 1)
		_finish(r)
		return  # no cargar páginas el mismo frame que se integra un chunk
	_pump_pages()

var _job: Dictionary = {}

## Paginas pre-construidas con tools/build_pages.gd (bytes DXT5 ya comprimidos). Se montan en el hilo principal,
## 64 capas por frame (crear recursos de render en hilos provoca segfault con ANGLE/Compatibilidad).
func _pump_pages() -> void:
	if _job.is_empty():
		if _page_queue.is_empty():
			return
		var k: String = _page_queue.pop_front()
		var path := baked_dir.path_join("page_%s.bin" % k)
		if not FileAccess.file_exists(path):
			push_warning("falta " + path + " (ejecuta tools/build_pages.gd)")
			return
		var bytes := FileAccess.get_file_as_bytes(path)
		var lsize := bytes.decode_u32(0)
		_job = {"key": k, "bytes": bytes, "lsize": lsize, "i": 0, "images": []}
		return
	var bytes: PackedByteArray = _job["bytes"]
	var lsize: int = _job["lsize"]
	var n := 0
	while int(_job["i"]) < page_size and n < 32:
		var off := 4 + int(_job["i"]) * lsize
		var img := Image.create_from_data(256, 256, true, Image.FORMAT_DXT5, bytes.slice(off, off + lsize))
		(_job["images"] as Array).append(img)
		_job["i"] = int(_job["i"]) + 1
		n += 1
	if int(_job["i"]) >= page_size:
		var key: String = _job["key"]
		var arr := Texture2DArray.new()
		if arr.create_from_images(_job["images"]) == OK:
			var m: ShaderMaterial = _page_mats[key]
			m.set_shader_parameter("tex", arr)
			m.set_shader_parameter("ready", 1.0)
		_page_state[key] = "ready"
		_job = {}

func page_material(key: String) -> ShaderMaterial:
	if _page_mats.has(key):
		return _page_mats[key]
	var parts := key.split("_")
	var m := ShaderMaterial.new()
	m.shader = _shader_foliage if parts[0] == "1" else _shader_solid
	m.set_shader_parameter("ready", 0.0)
	_page_mats[key] = m
	_page_state[key] = "idle"
	_page_queue.append(key)
	return m

func _finish(r: Dictionary) -> void:
	var k: String = r["key"]
	if not chunks.has(k):
		return
	var c: Dictionary = chunks[k]
	if r["mesh"] != null and (r["mesh"] as ArrayMesh).get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.mesh = r["mesh"]
		mi.visibility_range_end = load_radius + 120.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mi)
		c["meshes"].append(mi)
		for s in mi.mesh.get_surface_count():
			mi.mesh.surface_set_material(s, page_material(r["tex"][s]))
	if r["shape"] != null:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = r["shape"]
		body.add_child(cs)
		body.collision_layer = 1
		add_child(body)
		c["body"] = body
	c["objs"] = r["objs"]
	c["tris"] = r["tris"]
	c["state"] = "ready"
	stats["chunks"] += 1
	stats["objects"] += int(r["objs"])
	stats["tris"] += int(r["tris"])
