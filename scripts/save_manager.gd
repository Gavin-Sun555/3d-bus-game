class_name SaveManager
extends RefCounted

const BASE_DIR := "user://bus_saves"


static func ensure_map_dir(map_key: String) -> String:
	var dir_path := "%s/%s" % [BASE_DIR, map_key]
	var abs_path := ProjectSettings.globalize_path(dir_path)
	DirAccess.make_dir_recursive_absolute(abs_path)
	return dir_path


static func now_timestamp_str() -> String:
	var dt := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02d:%02d:%02d" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"]),
	]


static func build_payload(
	map_key: String,
	slot_name: String,
	graph: NetworkGraph,
	pax_spawn_level: int,
	time_hours: float,
	total_delivered: int,
	weather_mode: int = 0,
	run_state: Dictionary = {}
) -> Dictionary:
	return {
		"version": 1,
		"map_key": map_key,
		"name": slot_name,
		"saved_at": now_timestamp_str(),
		"unix_time": int(Time.get_unix_time_from_system()),
		"pax_spawn_level": pax_spawn_level,
		"time_hours": snappedf(time_hours, 0.05),
		"weather": clampi(weather_mode, 0, 2),
		"total_delivered": total_delivered,
		"network": graph.export_state(),
		"run_state": run_state,
	}


static func current_file_path(map_key: String) -> String:
	return "%s/current.json" % ensure_map_dir(map_key)


static func save_current(map_key: String, payload: Dictionary) -> bool:
	var wf := FileAccess.open(current_file_path(map_key), FileAccess.WRITE)
	if wf == null:
		return false
	wf.store_string(JSON.stringify(payload, "\t"))
	return true


static func load_current(map_key: String) -> Dictionary:
	var p := current_file_path(map_key)
	if not FileAccess.file_exists(p):
		return {}
	var rf := FileAccess.open(p, FileAccess.READ)
	if rf == null:
		return {}
	var parsed = JSON.parse_string(rf.get_as_text())
	return parsed as Dictionary if typeof(parsed) == TYPE_DICTIONARY else {}


static func has_current(map_key: String) -> bool:
	return FileAccess.file_exists(current_file_path(map_key))


static func delete_current(map_key: String) -> void:
	var p := current_file_path(map_key)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
