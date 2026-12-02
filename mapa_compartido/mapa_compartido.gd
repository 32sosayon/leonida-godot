class_name MapaCompartido
extends RefCounted
## Cargador GDScript del mapa compartido (ver ESQUEMA.md). Misma huella que mapa_compartido.js.
## Uso: var m := MapaCompartido.cargar("res://mapa_compartido/mapa_compartido.json")
##      MapaCompartido.selftest("res://mapa_compartido/mapa_compartido.json", "leonida-city")

static func cargar(ruta: String) -> Dictionary:
	var f := FileAccess.open(ruta, FileAccess.READ)
	if f == null:
		push_warning("mapa_compartido: no se pudo abrir " + ruta)
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		push_warning("mapa_compartido: JSON invalido")
		return {}
	var errs := validar(d)
	if not errs.is_empty():
		push_warning("mapa_compartido: " + "; ".join(errs))
		return {}
	return d

static func validar(m: Dictionary) -> PackedStringArray:
	var err := PackedStringArray()
	if m.get("esquema", "") != "mapa_compartido/1":
		err.append("esquema desconocido")
		return err
	var c: Dictionary = m["distritos"]["costa_violeta"]
	var ids := {}
	for e: Dictionary in c["edificios"]:
		ids[e["id"]] = true
	for t: Dictionary in c["tiendas"]:
		if not ids.has(t["edificio"]):
			err.append("tienda sin edificio " + str(t["id"]))
	for b: Dictionary in c["banco"]:
		if not ids.has(b["edificio"]):
			err.append("banco sin edificio " + str(b["id"]))
	return err

static func _r3(v: float) -> float:
	return roundf(v * 1000.0) / 1000.0

static func resumen(m: Dictionary) -> Dictionary:
	var c: Dictionary = m["distritos"]["costa_violeta"]
	var i: Dictionary = m["distritos"]["ciudad_infinita"]
	var t: Dictionary = m["temas_cuadricula"]
	var sum_ed := 0.0
	for e: Dictionary in c["edificios"]:
		sum_ed += float(e["x"]) + float(e["z"]) + float(e["alto"])
	var sum_ruta := 0.0
	for k in ["carrera", "bucle", "entregas"]:
		for p: Array in c["rutas"][k]:
			sum_ruta += float(p[0]) + float(p[1])
	var sum_temas := 0.0
	var celdas := 0
	var keys: Array = t.keys()
	keys.sort()
	for k in keys:
		for fila: Array in t[k]["alturas"]:
			for v in fila:
				sum_temas += float(v)
				celdas += 1
	return {
		"calles": c["calles"].size(), "aceras": c["aceras"].size(), "manzanas": c["manzanas"].size(),
		"edificios": c["edificios"].size(), "tiendas": c["tiendas"].size(), "banco": c["banco"].size(),
		"palmeras": c["palmeras"].size(), "farolas": c["farolas"].size(),
		"portales": c["portales"].size() + i["portales"].size(), "rutas": c["rutas"].size(), "zonas": c["zonas"].size(),
		"temas": t.size(), "celdas_tema": celdas, "hash_chunks": i["muestra_hash"].size(),
		"sum_edificios": _r3(sum_ed), "sum_rutas": _r3(sum_ruta), "sum_temas": int(sum_temas),
	}

static func _fmt(v: Variant) -> String:
	if typeof(v) == TYPE_FLOAT:
		var f := float(v)
		if f == floorf(f) and absf(f) < 1e15:
			return str(int(f))
		return str(f)
	return str(v)

static func huella(m: Dictionary) -> String:
	var r := resumen(m)
	var ks: Array = r.keys()
	ks.sort()
	var parts := PackedStringArray()
	for k in ks:
		parts.append(str(k) + "=" + _fmt(r[k]))
	return ";".join(parts)

static func selftest(ruta: String, nombre: String = "godot") -> String:
	var m := cargar(ruta)
	if m.is_empty():
		print("[mapa_compartido][", nombre, "] FALLO al cargar ", ruta)
		return ""
	var h := huella(m)
	print("[mapa_compartido][", nombre, "] ", JSON.stringify(resumen(m)))
	print("[mapa_compartido][", nombre, "] HUELLA ", h)
	return h
