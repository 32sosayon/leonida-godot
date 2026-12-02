extends RefCounted
## Detect optional local world data without tying the project to a home directory.

static func data_dir() -> String:
	var value := OS.get_environment("LEONIDA_DATA_DIR").strip_edges()
	if value.is_empty():
		return ProjectSettings.globalize_path("res://data")
	return value.simplify_path()

static func is_available(folder: String) -> bool:
	if not DirAccess.dir_exists_absolute(folder.path_join("world_chunks")):
		return false
	if not DirAccess.dir_exists_absolute(folder.path_join("models")) or not DirAccess.dir_exists_absolute(folder.path_join("textures")):
		return false
	var index = _read_json("res://baked/index.json")
	var textures = _read_json("res://baked/textures.json")
	if not index is Array or index.is_empty() or not textures is Dictionary:
		return false
	return int(textures.get("page", 0)) > 0 and textures.get("solid") is Array and textures.get("foliage") is Array

static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	return parser.data
