class_name L10n
extends RefCounted

const SETTINGS_PATH := "user://bus_settings.json"

static var lang_pref: String = "auto"
static var lang: String = "zh"
static var _initialized: bool = false


static func detect_system_lang() -> String:
	var loc := ""
	if OS.has_method("get_locale"):
		loc = str(OS.get_locale()).to_lower()
	if loc.is_empty() and OS.has_method("get_locale_language"):
		loc = str(OS.get_locale_language()).to_lower()
	if loc.begins_with("zh"):
		return "zh"
	return "en"


static func init_from_settings() -> void:
	if _initialized:
		return
	_initialized = true
	var pref := "auto"
	if FileAccess.file_exists(SETTINGS_PATH):
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				var saved_p := str((parsed as Dictionary).get("lang", "auto")).to_lower()
				if saved_p in ["auto", "zh", "en"]:
					pref = saved_p
	lang_pref = pref
	lang = detect_system_lang() if pref == "auto" else pref


static func set_language(pref: String) -> void:
	_initialized = true
	var p := pref.to_lower()
	if not (p in ["auto", "zh", "en"]):
		p = "auto"
	lang_pref = p
	lang = detect_system_lang() if p == "auto" else p
	_save_settings()


static func _save_settings() -> void:
	var data := {"lang": lang_pref}
	var wf := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if wf != null:
		wf.store_string(JSON.stringify(data, "\t"))


static func is_en() -> bool:
	if not _initialized:
		init_from_settings()
	return lang == "en"


static func t(zh: String, en: String) -> String:
	if not _initialized:
		init_from_settings()
	return en if lang == "en" else zh


static func model_name(spec: Dictionary) -> String:
	if is_en():
		var en_n := str(spec.get("name_en", ""))
		if not en_n.is_empty():
			return en_n
	return str(spec.get("name_zh", spec.get("name_en", spec.get("key", "Bus"))))


static func model_origin(spec: Dictionary) -> String:
	return str(spec.get("origin", ""))


static func station_display_name(raw_name: String) -> String:
	if not is_en():
		return raw_name
	var parts := raw_name.split("·")
	if parts.size() >= 2:
		return parts[0].strip_edges()
	return raw_name.replace(" 站", " Stop").replace("站", " Stop")


static func line_display_name(raw_name: String) -> String:
	if not is_en():
		return raw_name
	var parts := raw_name.split("·")
	if parts.size() >= 2:
		return parts[0].strip_edges()
	return raw_name
