extends Node3D

const MAP_ORDER: Array[String] = ["seattle"]

const MAP_PRESETS := {
	"seattle": {
		"key": "seattle",
		"index": "01",
		"title": "西雅图 · 城区公交网",
		"title_en": "Seattle · Metro Bus Network",
		"subtitle": "西湖中心 · 亚马逊球体 · 太空针塔 · 联合湖 · 派克市场 · 滨海区",
		"subtitle_en": "Westlake · Amazon Spheres · Space Needle · Lake Union · Pike Place · Waterfront",
		"desc": "复用真实 OSM 西雅图三维城市与地形建模：约 5 万栋真实高度建筑、太空针塔、亚马逊球体、五大道单轨，规划 RapidRide 铰接公交、双层快线与无轨电车。",
		"desc_en": "Full OSM 3D Seattle city & terrain: ~50k real-height buildings, Space Needle, Amazon Spheres & Monorail. Build RapidRide BRT lanes, double-decker & trolleybus routes.",
		"data_path": "res://data/seattle_expanded.json",
		"default_target": Vector3(-160.0, 0.0, 260.0),
		"default_height": 580.0,
	},
}

enum GameMode {
	BUILD = 0,
	PLAN = 1,
	RUN = 2,
}

enum BuildTool {
	BUS_STOP = 0,
	LANE_SINGLE = 1,
	LANE_PATH = 2,
	DEMOLISH = 3,
}

enum CamMode {
	CAB = 0,
	CHASE = 1,
	INTERIOR = 2,
	DOOR_ACTION = 3,
	BIRD = 4,
}

var _cjk_font: Font
var _building_mat: ShaderMaterial
var _road_mat: ShaderMaterial
var _sidewalk_mat: ShaderMaterial
var _night_mats: Array[ShaderMaterial] = []
var _globe_mat: StandardMaterial3D

var _world_env: WorldEnvironment
var _sun: DirectionalLight3D
var _camera: Camera3D
var _sound: SoundSynth
var _weather: WeatherSystem

var _city_root: Node3D
var _infra_root: Node3D
var _overlay_root: Node3D
var _preview_mi: MeshInstance3D
var _route_preview_mi: MeshInstance3D
var _city_tiles: CityTiles = null

var _graph: NetworkGraph
var _pax_sim: PassengerSim
var _bus_sim: BusSim
var _traffic_sim: TrafficSim
var _nav_display: BusNavDisplay

var _current_map_key := "seattle"
var _selected_home_map := "seattle"
var _in_home_menu := true
var _startup_loading := true
var _map_data: Dictionary = {}
var _loaded_city_map_key := ""
var _bus_models: Array = []
var _city_lights: Array[OmniLight3D] = []
var _stop_lights: Array[OmniLight3D] = []
var _station_views: Dictionary = {}
var _pan_limit_x := 1600.0
var _pan_limit_z := 2200.0

# Background Seattle 5th Ave Monorail landmark animation
var _monorail_curve: Curve3D = null
var _monorail_cars: Array = []
var _monorail_s := 55.0
var _monorail_dir := 1.0
var _monorail_pause := 0.0

# Mode & Build/Plan state
var _game_mode: int = GameMode.RUN
var _build_tool: int = BuildTool.BUS_STOP
var _build_stop_style: int = BusStopBuilder.StopStyle.RAPIDRIDE_BRT
var _build_stop_side := 1
var _build_lane_style: int = BusLaneBuilder.LaneStyle.RED_BUS_LANE
var _path_start_node := -1

var _draft_station_ids: Array[int] = []
var _plan_cat_filter := "all"
var _plan_model_idx := 0
var _plan_fleet_count := 3
var _plan_express := false
var _plan_tsp := true
var _editing_line_id := -1

# Time & Weather
var _time_hours := 13.5
var _night_factor := 0.0
var _weather_mode: int = WeatherSystem.WeatherType.SUNNY
var _updating_slider := false
var _run_paused := false
var _home_orbit_angle := 0.35
var _hud_refresh_timer := 0.0
var _fps_ema := 60.0

# Camera state
var _cam_mode: int = CamMode.CHASE
var _orbit_yaw := deg_to_rad(-28.0)
var _orbit_pitch := deg_to_rad(14.0)
var _orbit_dist := 18.5
var _cab_yaw := 0.0
var _cab_pitch := deg_to_rad(-8.5)
var _door_cam_yaw := 0.0
var _door_cam_pitch := deg_to_rad(8.0)
var _plan_target := Vector3(-160.0, 0.0, 260.0)
var _plan_height := 580.0
var _plan_yaw := 0.0
var _dragging_rmb := false
var _dragging_lmb_pan := false
var _last_mouse_pos := Vector2.ZERO

# Zoomed-out overview LOD
var _overview_root: Node3D = null
var _overview_active := false

# CLI args & automated screenshot tour
var _cli_auto_demo := false
var _cli_shot_dir := ""
var _shot_stage := -1
var _shot_wait := 0

# UI nodes
var _ui_layer: CanvasLayer
var _home_overlay: Control
var _loading_overlay: Control
var _loading_bar: ProgressBar
var _loading_lbl: Label
var _top_bar: PanelContainer
var _btn_mode_build: Button
var _btn_mode_plan: Button
var _btn_mode_run: Button
var _btn_weather: Button
var _btn_pax_rate: Button
var _btn_lang: Button
var _time_slider: HSlider
var _lbl_time: Label
var _lbl_fps: Label
var _toast_panel: PanelContainer
var _toast_lbl: Label
var _toast_timer := 0.0

var _build_panel: PanelContainer
var _build_tool_btns: Array[Button] = []
var _stop_style_btns: Array[Button] = []
var _lane_style_btns: Array[Button] = []

var _plan_panel: PanelContainer
var _plan_cat_btns: Array[Button] = []
var _lbl_plan_model: Label
var _lbl_plan_spec: Label
var _lbl_plan_fleet: Label
var _btn_plan_express: Button
var _btn_plan_tsp: Button
var _draft_lbl: Label
var _btn_commit_line: Button
var _lines_list_vbox: VBoxContainer

var _run_hud: PanelContainer
var _lbl_bus_title: Label
var _lbl_bus_stats: Label
var _lbl_bus_route: Label
var _btn_drive_mode: Button
var _btn_gear: Button
var _btn_doors: Button
var _btn_wipers: Button
var _btn_tsp_line: Button
var _cam_btns: Array[Button] = []
var _line_ai_style_btns: Array[Button] = []
var _bus_ai_style_btns: Array[Button] = []
var _lbl_ai_max: Label

# Top-Right Navigation & Rear-Door Docking HUD Box
var _nav_hud: PanelContainer
var _nav_hud_title: Label
var _nav_hud_limit: Label
var _nav_map_rect: TextureRect
var _nav_dock_lbl: Label
var _door_cam_box: VBoxContainer
var _door_cam_rect: TextureRect
var _door_cam_status: Label
var _force_door_cam := false

var _stats_modal: PanelContainer
var _stats_body: VBoxContainer


func _ready() -> void:
	L10n.init_from_settings()
	_parse_cli_args()
	_setup_font()
	_setup_environment()
	_setup_scene_nodes()
	_load_bus_catalogue()
	_build_ui()
	call_deferred("_async_startup_load")


func _parse_cli_args() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a == "--demo":
			_cli_auto_demo = true
		elif a == "--map" and i + 1 < args.size():
			i += 1
			var mk := str(args[i]).to_lower()
			if MAP_PRESETS.has(mk):
				_selected_home_map = mk
		elif a == "--shot-dir" and i + 1 < args.size():
			i += 1
			_cli_shot_dir = str(args[i])
			_cli_auto_demo = true
		i += 1


func _setup_font() -> void:
	for p: String in [
		"/System/Library/Fonts/PingFang.ttc",
		"/System/Library/Fonts/STHeiti Medium.ttc",
		"/System/Library/Fonts/Hiragino Sans GB.ttc",
		"/Library/Fonts/Arial Unicode.ttf",
	]:
		if FileAccess.file_exists(p):
			var ff := FontFile.new()
			ff.load_dynamic_font(p)
			_cjk_font = ff
			break


func _setup_environment() -> void:
	_world_env = WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_curve = 0.12
	sky_mat.ground_curve = 0.08
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.77, 0.79)
	env.ambient_light_energy = 0.70
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.08
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.45
	env.ssil_enabled = false
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_bloom = 0.03
	_world_env.environment = env
	add_child(_world_env)

	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_split_1 = 0.22
	_sun.directional_shadow_blend_splits = false
	_sun.directional_shadow_max_distance = 220.0
	_sun.shadow_bias = 0.06
	_sun.shadow_normal_bias = 1.6
	_sun.shadow_blur = 0.9
	add_child(_sun)

	_camera = Camera3D.new()
	_camera.fov = 58.0
	_camera.near = 0.18
	_camera.far = 3600.0
	add_child(_camera)

	_weather = WeatherSystem.new()
	_weather.name = "WeatherSystem"
	add_child(_weather)

	_sound = SoundSynth.new()
	_sound.name = "SoundSynth"
	add_child(_sound)


func _setup_scene_nodes() -> void:
	_building_mat = ShaderMaterial.new()
	_building_mat.shader = load("res://shaders/building.gdshader") as Shader
	_road_mat = ShaderMaterial.new()
	_road_mat.shader = load("res://shaders/road_asphalt.gdshader") as Shader
	_sidewalk_mat = ShaderMaterial.new()
	_sidewalk_mat.shader = load("res://shaders/sidewalk.gdshader") as Shader

	_globe_mat = StandardMaterial3D.new()
	_globe_mat.albedo_color = Color(1.0, 0.94, 0.78)
	_globe_mat.emission_enabled = true
	_globe_mat.emission = Color(1.0, 0.86, 0.56)
	_globe_mat.emission_energy_multiplier = 0.2

	_city_root = Node3D.new(); _city_root.name = "CityWorld"; add_child(_city_root)
	_infra_root = Node3D.new(); _infra_root.name = "BusInfra"; add_child(_infra_root)
	_overlay_root = Node3D.new(); _overlay_root.name = "MapOverlay"; add_child(_overlay_root)

	_preview_mi = MeshInstance3D.new(); _preview_mi.name = "HoverPreview"; _overlay_root.add_child(_preview_mi)
	_route_preview_mi = MeshInstance3D.new(); _route_preview_mi.name = "RoutePreview"; _overlay_root.add_child(_route_preview_mi)

	_graph = NetworkGraph.new()
	_pax_sim = PassengerSim.new(); _pax_sim.name = "PassengerSim"; add_child(_pax_sim)
	_bus_sim = BusSim.new(); _bus_sim.name = "BusSim"; add_child(_bus_sim)
	_traffic_sim = TrafficSim.new(); _traffic_sim.name = "TrafficSim"; add_child(_traffic_sim)
	_nav_display = BusNavDisplay.new(); _nav_display.name = "BusNavDisplay"; add_child(_nav_display)


func _load_bus_catalogue() -> void:
	var d := _read_json("res://data/bus_models.json")
	_bus_models = d.get("models", [])


func _async_startup_load() -> void:
	_startup_loading = true
	_set_loading(true, 10.0, L10n.t("正在加载西雅图三维城市数据...", "Loading 3D Seattle city data..."))
	await get_tree().process_frame

	_load_map_world("seattle", true, true)
	_set_loading(true, 78.0, L10n.t("正在部署公交车队与站台...", "Deploying Seattle bus fleet & stops..."))
	await get_tree().process_frame

	_apply_lighting_from_clock()
	_set_loading(false, 100.0, "")
	_startup_loading = false

	if _cli_auto_demo:
		_start_map_demo_network()
		if not _cli_shot_dir.is_empty():
			_shot_stage = 0
			_shot_wait = 18
	else:
		_enter_home_screen()


func _load_map_world(map_key: String, use_starter: bool, seed_pax: bool) -> void:
	var preset: Dictionary = MAP_PRESETS.get(map_key, MAP_PRESETS["seattle"])
	_current_map_key = str(preset["key"])
	var need_rebuild_city := (_loaded_city_map_key != _current_map_key or _map_data.is_empty())
	if need_rebuild_city:
		_map_data = _read_json(str(preset["data_path"]))
		Terrain.load_for(_current_map_key, _map_data.get("areas", []), _map_data.get("graph_edges", []))
		_build_city_world()
		_loaded_city_map_key = _current_map_key

	var b: Array = _map_data.get("bounds", [-1400.0, -1400.0, 1400.0, 1400.0])
	_pan_limit_x = maxf(absf(float(b[0])), absf(float(b[2])))
	_pan_limit_z = maxf(absf(float(b[1])), absf(float(b[3])))
	_plan_target = preset["default_target"] as Vector3
	_plan_height = float(preset["default_height"])

	_graph.load_from_map_data(_map_data, use_starter)
	_rebuild_infra_and_operations(seed_pax)


func _build_city_world() -> void:
	for c in _city_root.get_children():
		c.queue_free()
	_city_lights.clear()
	_night_mats.clear()
	_monorail_curve = null
	_monorail_cars.clear()
	if _overview_root != null and is_instance_valid(_overview_root):
		_overview_root.queue_free()
		_overview_root = null

	var lm_info := CityBuilder.build_city(_city_root, _map_data, _building_mat, _road_mat, _sidewalk_mat, _globe_mat)
	for l in lm_info.get("lights", []):
		if l is OmniLight3D:
			_city_lights.append(l as OmniLight3D)
	for nm in lm_info.get("night_mats", []):
		if nm is ShaderMaterial:
			_night_mats.append(nm as ShaderMaterial)
	_monorail_curve = lm_info.get("monorail_curve")
	_monorail_cars = lm_info.get("monorail_cars", [])

	# Stream outer Seattle neighborhoods (Fremont, UW, Queen Anne, Capitol Hill, SoDo) around core!
	if CityTiles.has_tiles(_map_data):
		_city_tiles = CityTiles.new()
		_city_tiles.name = "CityTiles"
		_city_root.add_child(_city_tiles)
		_city_tiles.setup(_map_data, {
			"building": _building_mat,
			"road": _road_mat,
			"sidewalk": _sidewalk_mat,
			"globe": _globe_mat,
		})
		_city_tiles.focus = _plan_target
	else:
		_city_tiles = null


func _rebuild_infra_and_operations(seed_pax: bool = false) -> void:
	for c in _infra_root.get_children():
		c.queue_free()
	_stop_lights.clear()
	_station_views.clear()

	# 1. Build dedicated bus lanes, BRT curbs & overhead trolleybus twin wires
	var lane_res := BusLaneBuilder.build_bus_lanes(_infra_root, _graph)
	var tp_arr: Array[Dictionary] = []
	for tp_raw in lane_res.get("trolley_poles", []):
		tp_arr.append(tp_raw as Dictionary)
	_graph.register_dynamic_poles(tp_arr, "trolley")

	# 2. Build 3D curbside bus stops & RapidRide BRT shelters
	for sid: int in _graph.stations.keys():
		var st_d: Dictionary = _graph.stations[sid]
		var sv := BusStopBuilder.build_bus_stop(_infra_root, st_d, _cjk_font, _stop_lights)
		_station_views[sid] = sv

	# 3. Rebuild bus fleet, passenger queues & ambient street traffic
	_bus_sim.rebuild_fleet(_graph, _bus_models, _night_factor)
	_pax_sim.reset_for_stations(_station_views, _graph, seed_pax)
	var focus_p := _plan_target
	var ab := _bus_sim.get_active_bus()
	if not ab.is_empty():
		focus_p = ((ab["bus_info"]["sections"] as Array)[0] as Node3D).global_position
	_traffic_sim.rebuild_traffic(_graph, focus_p, _bus_sim.buses)
	_refresh_lines_list_ui()
	_refresh_plan_ui()
	_refresh_build_buttons()


# =========================================================================
# HOME MENU & MODE TRANSITIONS
# =========================================================================

func _enter_home_screen() -> void:
	_in_home_menu = true
	_home_overlay.visible = true
	_top_bar.visible = false
	_build_panel.visible = false
	_plan_panel.visible = false
	_run_hud.visible = false
	if _nav_hud != null: _nav_hud.visible = false
	_stats_modal.visible = false
	_sound.set_menu_silenced(true)


func _start_map_demo_network() -> void:
	_in_home_menu = false
	_home_overlay.visible = false
	_top_bar.visible = true
	_load_map_world(_selected_home_map, true, true)
	_set_game_mode(GameMode.RUN)
	_set_cam_mode(CamMode.CHASE)
	_sound.set_menu_silenced(false)
	_show_toast(L10n.t("已加载西雅图 3 条示范公交线网 (RapidRide 铰接 / 双层快线 / 无轨电车)", "Loaded Seattle 3-Line Demo (RapidRide Artic / Double-Decker / Trolleybus)"))


func _start_map_continue_or_new() -> void:
	_in_home_menu = false
	_home_overlay.visible = false
	_top_bar.visible = true
	var saved := SaveManager.load_current(_selected_home_map)
	if not saved.is_empty():
		_load_map_world(_selected_home_map, false, false)
		_apply_loaded_save_state(saved)
		_set_game_mode(GameMode.RUN if not _graph.lines.is_empty() else GameMode.BUILD)
		_show_toast(L10n.t("已继续上次西雅图公交存档", "Resumed saved Seattle bus network"))
	else:
		_load_map_world(_selected_home_map, false, false)
		_set_game_mode(GameMode.BUILD)
		_show_toast(L10n.t("全新西雅图地图已就绪！点击街道建造公交站台与专用道", "Fresh Seattle map ready! Click streets to place bus stops & lanes"))
	_sound.set_menu_silenced(false)


func _reset_current_save() -> void:
	SaveManager.delete_current(_selected_home_map)
	_show_toast(L10n.t("已清除西雅图本地存档", "Cleared local Seattle save"))


func _set_game_mode(mode: int) -> void:
	_game_mode = clampi(mode, 0, 2)
	_build_panel.visible = (_game_mode == GameMode.BUILD)
	_plan_panel.visible = (_game_mode == GameMode.PLAN)
	_run_hud.visible = (_game_mode == GameMode.RUN)
	if _nav_hud != null:
		_nav_hud.visible = (_game_mode == GameMode.RUN)
	_preview_mi.visible = (_game_mode == GameMode.BUILD)
	_route_preview_mi.visible = (_game_mode == GameMode.PLAN)
	_highlight_btn(_btn_mode_build, _game_mode == GameMode.BUILD)
	_highlight_btn(_btn_mode_plan, _game_mode == GameMode.PLAN)
	_highlight_btn(_btn_mode_run, _game_mode == GameMode.RUN)

	if _game_mode == GameMode.RUN:
		if _bus_sim.buses.is_empty() and not _graph.lines.is_empty():
			_rebuild_infra_and_operations(true)
		if _cam_mode == CamMode.BIRD and not _bus_sim.buses.is_empty():
			_set_cam_mode(CamMode.CHASE)
	else:
		_path_start_node = -1
		if not _bus_sim.buses.is_empty():
			var ab := _bus_sim.get_active_bus()
			var p := ((ab["bus_info"]["sections"] as Array)[0] as Node3D).global_position
			_plan_target = Vector3(p.x, 0.0, p.z)
			_plan_height = clampf(_plan_height, 140.0, 900.0)


func _set_cam_mode(mode: int) -> void:
	_cam_mode = clampi(mode, 0, 4)
	for i in range(_cam_btns.size()):
		_highlight_btn(_cam_btns[i], i == _cam_mode)
	_sound.weather_rain_muffled = (_cam_mode == CamMode.CAB or _cam_mode == CamMode.INTERIOR)


# =========================================================================
# MAIN PROCESS LOOP, WEATHER, LIGHTING & CAMERA
# =========================================================================

func _process(delta: float) -> void:
	if _startup_loading:
		return
	var dt := clampf(delta, 0.001, 0.1)
	_fps_ema = lerpf(_fps_ema, 1.0 / maxf(0.001, delta), 0.08)

	if _toast_timer > 0.0:
		_toast_timer -= dt
		if _toast_timer <= 0.0:
			_toast_panel.visible = false

	_update_monorail(dt)
	_weather.update_camera_follow(_camera, _cam_mode == CamMode.CAB or _cam_mode == CamMode.INTERIOR)
	if _city_tiles != null:
		_city_tiles.focus = _camera.global_position
		_city_tiles.step()

	if _in_home_menu:
		_home_orbit_angle += dt * 0.08
		var center := Vector3(-180.0, 50.0, 220.0)
		var r := 620.0
		_camera.global_position = center + Vector3(cos(_home_orbit_angle) * r, 240.0, sin(_home_orbit_angle) * r)
		_camera.look_at(Vector3(-220.0, 20.0, 120.0), Vector3.UP)
		return

	if _game_mode == GameMode.RUN and not _run_paused:
		_poll_manual_bus_inputs()
		_traffic_sim.step(dt, _graph, _bus_sim.buses)
		_pax_sim.step(dt, _graph)
		_bus_sim.step_all_buses(dt, _graph, _pax_sim, _traffic_sim, _sound, _camera.global_position)
		if _nav_display != null:
			_nav_display.update_for_bus(dt, _bus_sim.get_active_bus(), _graph, _cam_mode == CamMode.CAB or _force_door_cam)

	if _game_mode != GameMode.RUN or _cam_mode == CamMode.BIRD:
		_handle_bird_pan_keys(dt)
	else:
		_handle_run_arrow_camera_keys(dt)
	_update_camera(dt)

	_hud_refresh_timer += dt
	if _hud_refresh_timer >= 0.14:
		_hud_refresh_timer = 0.0
		_lbl_fps.text = "%d FPS" % int(round(_fps_ema))
		if _game_mode == GameMode.RUN:
			_update_run_hud()
		if _stats_modal.visible:
			_refresh_stats_modal()

	if _shot_stage >= 0:
		_process_shot_tour()


func _update_monorail(dt: float) -> void:
	if _monorail_curve == null or _monorail_cars.is_empty():
		return
	var total := _monorail_curve.get_baked_length()
	if total < 40.0:
		return
	if _monorail_pause > 0.0:
		_monorail_pause -= dt
		return
	_monorail_s += _monorail_dir * 13.5 * dt
	if _monorail_s > total - 38.0:
		_monorail_s = total - 38.0
		_monorail_dir = -1.0
		_monorail_pause = 3.5
	elif _monorail_s < 38.0:
		_monorail_s = 38.0
		_monorail_dir = 1.0
		_monorail_pause = 3.5
	for ci in range(_monorail_cars.size()):
		var car := _monorail_cars[ci] as Node3D
		if not is_instance_valid(car):
			continue
		var cs := clampf(_monorail_s - float(ci) * 11.4 * _monorail_dir, 2.0, total - 2.0)
		car.transform = BusLaneBuilder.sample_track_frame(_monorail_curve, cs, total, false)


func _poll_manual_bus_inputs() -> void:
	if not _bus_sim.manual_drive:
		_bus_sim.player_throttle = 0.0
		_bus_sim.player_brake = 0.0
		_bus_sim.player_steer = 0.0
		_bus_sim.player_handbrake = false
		return
	if _shot_stage >= 0:
		return # Preserve scripted steering during automated verification tour
	_bus_sim.player_throttle = 1.0 if Input.is_key_pressed(KEY_W) else 0.0
	_bus_sim.player_brake = 1.0 if Input.is_key_pressed(KEY_S) else 0.0
	var st := 0.0
	if Input.is_key_pressed(KEY_A): st += 1.0
	if Input.is_key_pressed(KEY_D): st -= 1.0
	_bus_sim.player_steer = st
	_bus_sim.player_handbrake = Input.is_key_pressed(KEY_SPACE)


func _handle_run_arrow_camera_keys(dt: float) -> void:
	# Matching 3d-train-mode: Arrow keys smoothly pan/look around inside Cab, Interior, Door, or Chase camera!
	var look := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT): look.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT): look.x += 1.0
	if Input.is_key_pressed(KEY_UP): look.y += 1.0
	if Input.is_key_pressed(KEY_DOWN): look.y -= 1.0
	if look.length_squared() < 0.01:
		return
	var yaw_spd := 1.45 * dt
	var pitch_spd := 1.05 * dt
	if _cam_mode == CamMode.CAB:
		_cab_yaw = clampf(_cab_yaw - look.x * yaw_spd, deg_to_rad(-105.0), deg_to_rad(105.0))
		_cab_pitch = clampf(_cab_pitch + look.y * pitch_spd, deg_to_rad(-36.0), deg_to_rad(30.0))
	elif _cam_mode == CamMode.INTERIOR:
		_cab_yaw = wrapf(_cab_yaw - look.x * yaw_spd, -PI, PI)
		_cab_pitch = clampf(_cab_pitch + look.y * pitch_spd, deg_to_rad(-38.0), deg_to_rad(32.0))
	elif _cam_mode == CamMode.DOOR_ACTION:
		_door_cam_yaw = clampf(_door_cam_yaw + look.x * yaw_spd, deg_to_rad(-75.0), deg_to_rad(75.0))
		_door_cam_pitch = clampf(_door_cam_pitch + look.y * pitch_spd, deg_to_rad(-18.0), deg_to_rad(42.0))
	else:
		_orbit_yaw += look.x * yaw_spd
		_orbit_pitch = clampf(_orbit_pitch + look.y * pitch_spd, deg_to_rad(4.0), deg_to_rad(82.0))


func _handle_bird_pan_keys(dt: float) -> void:
	var spd := clampf(_plan_height * 0.95, 80.0, 750.0)
	var fwd := Vector3(-sin(_plan_yaw), 0.0, -cos(_plan_yaw))
	var rt := Vector3(cos(_plan_yaw), 0.0, -sin(_plan_yaw))
	var mv := Vector3.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): mv += fwd
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): mv -= fwd
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): mv += rt
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): mv -= rt
	if mv.length_squared() > 0.001:
		_plan_target += mv.normalized() * spd * dt
		_plan_target.x = clampf(_plan_target.x, -_pan_limit_x, _pan_limit_x)
		_plan_target.z = clampf(_plan_target.z, -_pan_limit_z, _pan_limit_z)


func _update_camera(dt: float) -> void:
	var is_bird := (_game_mode != GameMode.RUN or _cam_mode == CamMode.BIRD or _bus_sim.buses.is_empty())
	if is_bird:
		var back := Vector3(sin(_plan_yaw), 0.0, cos(_plan_yaw)) * (_plan_height * 0.42)
		var gy := Terrain.surface(_plan_target.x, _plan_target.z) if Terrain.active else 0.0
		var pos := Vector3(_plan_target.x, gy + _plan_height, _plan_target.z) + back
		_camera.fov = 52.0
		_camera.far = maxf(3600.0, _plan_height * 3.8)
		_camera.global_position = pos
		_camera.look_at(Vector3(_plan_target.x, gy, _plan_target.z), Vector3.UP)
		return

	var b := _bus_sim.get_active_bus()
	var binfo: Dictionary = b["bus_info"]
	var sec0: Node3D = (binfo["sections"] as Array)[0]
	var tf := sec0.global_transform
	_camera.far = 3600.0

	if _cam_mode == CamMode.CAB:
		var anc: Node3D = binfo.get("cab_anchor")
		if is_instance_valid(anc):
			_camera.fov = 66.0
			_camera.global_position = anc.global_position
			var look_b := anc.global_transform.basis * Basis(Vector3.UP, _cab_yaw) * Basis(Vector3.RIGHT, _cab_pitch)
			_camera.global_basis = look_b
	elif _cam_mode == CamMode.INTERIOR:
		var ianc: Node3D = binfo.get("interior_anchor")
		if is_instance_valid(ianc):
			_camera.fov = 68.0
			_camera.global_position = ianc.global_position
			_camera.global_basis = ianc.global_transform.basis * Basis(Vector3.UP, _cab_yaw) * Basis(Vector3.RIGHT, _cab_pitch)
	elif _cam_mode == CamMode.DOOR_ACTION:
		_camera.fov = 52.0
		var tgt := tf * Vector3(1.1, 1.35, -1.6)
		var base_off := Vector3(5.6, 2.25, -4.4)
		var rot_off := Basis(Vector3.UP, _door_cam_yaw) * Basis(Vector3.RIGHT, _door_cam_pitch * 0.4) * base_off
		var cam_p := tf * rot_off
		_camera.global_position = cam_p
		_camera.look_at(tgt, Vector3.UP)
	else:
		# CHASE 3rd-person orbit camera
		_camera.fov = 56.0
		var bus_h := float(binfo.get("height", 3.2))
		var focus := tf.origin + Vector3(0.0, bus_h * 0.52, 0.0)
		var bus_yaw := atan2(tf.basis.z.x, tf.basis.z.z)
		var yaw := bus_yaw + _orbit_yaw
		var cp := cos(_orbit_pitch)
		var off := Vector3(sin(yaw) * cp, sin(_orbit_pitch), cos(yaw) * cp) * _orbit_dist
		var cam_p := focus + off
		if Terrain.active:
			cam_p.y = maxf(cam_p.y, Terrain.surface(cam_p.x, cam_p.z) + 1.2)
		_camera.global_position = cam_p
		_camera.look_at(focus, Vector3.UP)


func _set_time_hours(h: float) -> void:
	_time_hours = fposmod(h, 24.0)
	_apply_lighting_from_clock()
	if not _updating_slider and _time_slider != null:
		_updating_slider = true
		_time_slider.value = _time_hours
		_updating_slider = false
	if _lbl_time != null:
		var hh := int(floor(_time_hours))
		var mm := int(round((_time_hours - float(hh)) * 60.0)) % 60
		_lbl_time.text = "%02d:%02d" % [hh, mm]


func _set_weather_mode(mode: int, show_msg: bool = true) -> void:
	_weather_mode = clampi(mode, 0, 2)
	_apply_lighting_from_clock()
	_bus_sim.wipers_on = (_weather_mode == WeatherSystem.WeatherType.RAINY)
	if _btn_weather != null:
		_btn_weather.text = WeatherSystem.weather_name(_weather_mode)
	if show_msg:
		_show_toast(L10n.t("天气已切换：", "Weather: ") + WeatherSystem.weather_name(_weather_mode))


func _apply_lighting_from_clock() -> void:
	var env := _world_env.environment
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial

	var hour_angle := ((_time_hours - 13.0) / 12.0) * PI
	var elev_deg := cos(hour_angle) * 56.0
	var azim_deg := -110.0 + ((_time_hours - 6.0) / 14.0) * 155.0

	var day_fac := smoothstep(-4.0, 14.0, elev_deg)
	var dusk_fac := smoothstep(20.0, 1.0, elev_deg) * smoothstep(-6.0, 1.0, elev_deg)
	_night_factor = smoothstep(9.0, -5.0, elev_deg)

	var is_cloudy := (_weather_mode == WeatherSystem.WeatherType.CLOUDY)
	var is_rainy := (_weather_mode == WeatherSystem.WeatherType.RAINY)
	var overcast_amt := 1.0 if is_rainy else (0.72 if is_cloudy else 0.0)

	var sunny_top := Color(0.025, 0.035, 0.065).lerp(Color(0.32, 0.52, 0.78), day_fac).lerp(Color(0.18, 0.26, 0.46), dusk_fac * 0.75)
	var sunny_hor := Color(0.055, 0.075, 0.12).lerp(Color(0.76, 0.82, 0.89), day_fac).lerp(Color(0.94, 0.58, 0.36), dusk_fac * 0.85)
	var cloud_top := Color(0.028, 0.036, 0.052).lerp(Color(0.42, 0.46, 0.52), day_fac).lerp(Color(0.30, 0.30, 0.34), dusk_fac * 0.65)
	var cloud_hor := Color(0.058, 0.070, 0.095).lerp(Color(0.64, 0.67, 0.71), day_fac).lerp(Color(0.54, 0.46, 0.43), dusk_fac * 0.60)
	var rain_top := Color(0.018, 0.024, 0.038).lerp(Color(0.28, 0.33, 0.39), day_fac).lerp(Color(0.20, 0.22, 0.27), dusk_fac * 0.55)
	var rain_hor := Color(0.042, 0.054, 0.076).lerp(Color(0.48, 0.53, 0.59), day_fac).lerp(Color(0.35, 0.34, 0.38), dusk_fac * 0.50)

	if sky_mat != null:
		if is_rainy:
			sky_mat.sky_top_color = rain_top
			sky_mat.sky_horizon_color = rain_hor
			sky_mat.sky_curve = 0.30
			sky_mat.sun_angle_max = 88.0
		elif is_cloudy:
			sky_mat.sky_top_color = cloud_top
			sky_mat.sky_horizon_color = cloud_hor
			sky_mat.sky_curve = 0.22
			sky_mat.sun_angle_max = 62.0
		else:
			sky_mat.sky_top_color = sunny_top
			sky_mat.sky_horizon_color = sunny_hor
			sky_mat.sky_curve = 0.12
			sky_mat.sun_angle_max = 30.0
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color.lerp(Color(0.30, 0.40, 0.46), 0.25 * day_fac)
		sky_mat.ground_bottom_color = Color(0.03, 0.03, 0.04).lerp(Color(0.28, 0.28, 0.27) if not is_rainy else Color(0.18, 0.20, 0.22), day_fac)

	if elev_deg > -2.5:
		_sun.rotation_degrees = Vector3(-maxf(elev_deg, 2.0), azim_deg, 0.0)
		var base_sun_col := Color(1.0, 0.97, 0.92).lerp(Color(1.0, 0.66, 0.38), dusk_fac)
		var base_sun_e := lerpf(0.08, 2.35, smoothstep(-2.5, 18.0, elev_deg))
		if is_rainy:
			_sun.light_color = base_sun_col.lerp(Color(0.76, 0.82, 0.90), 0.78)
			_sun.light_energy = base_sun_e * 0.20
			_sun.shadow_opacity = 0.32
		elif is_cloudy:
			_sun.light_color = base_sun_col.lerp(Color(0.86, 0.89, 0.93), 0.58)
			_sun.light_energy = base_sun_e * 0.38
			_sun.shadow_opacity = 0.50
		else:
			_sun.light_color = base_sun_col
			_sun.light_energy = base_sun_e
			_sun.shadow_opacity = 1.0
	else:
		_sun.rotation_degrees = Vector3(-48.0, 125.0, 0.0)
		_sun.light_color = Color(0.68, 0.72, 0.82)
		_sun.light_energy = 0.14 if is_rainy else (0.18 if is_cloudy else 0.24)
		_sun.shadow_opacity = 0.45 if overcast_amt > 0.0 else 1.0

	_weather.set_weather(_weather_mode)
	_weather.update_lighting(_night_factor)
	if is_rainy:
		env.ambient_light_color = Color(0.15, 0.17, 0.22).lerp(Color(0.56, 0.61, 0.68), day_fac)
		env.ambient_light_energy = lerpf(0.42, 0.76, day_fac)
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 38.0
		env.fog_depth_end = 310.0
		env.fog_density = 0.68
		env.fog_sky_affect = 0.55
		_sound.weather_rain_intensity = 1.0
	elif is_cloudy:
		env.ambient_light_color = Color(0.16, 0.18, 0.24).lerp(Color(0.68, 0.70, 0.74), day_fac)
		env.ambient_light_energy = lerpf(0.44, 0.82, day_fac)
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 90.0
		env.fog_depth_end = 680.0
		env.fog_density = 0.42
		env.fog_sky_affect = 0.35
		_sound.weather_rain_intensity = 0.0
	else:
		env.ambient_light_color = Color(0.18, 0.20, 0.26).lerp(Color(0.76, 0.77, 0.79), day_fac)
		env.ambient_light_energy = lerpf(0.36, 0.72, day_fac)
		env.fog_enabled = false
		_sound.weather_rain_intensity = 0.0
	_sound.weather_rain_muffled = (_cam_mode == CamMode.CAB or _cam_mode == CamMode.INTERIOR)
	_building_mat.set_shader_parameter("night_factor", _night_factor)
	for nm: ShaderMaterial in _night_mats:
		nm.set_shader_parameter("night_factor", _night_factor)
	_globe_mat.emission_energy_multiplier = lerpf(0.15, 2.8, _night_factor)
	for l: OmniLight3D in _city_lights:
		if is_instance_valid(l):
			l.visible = _night_factor > 0.28
			l.light_energy = _night_factor * 2.1
	for sl: OmniLight3D in _stop_lights:
		if is_instance_valid(sl):
			sl.visible = _night_factor > 0.25
			sl.light_energy = _night_factor * 2.2
	_bus_sim.apply_night_lights(_night_factor)


# =========================================================================
# INPUT HANDLING (DRIVING, CAMERAS, BUILDING & ROUTE PLANNING)
# =========================================================================

func _unhandled_input(event: InputEvent) -> void:
	if _in_home_menu or _startup_loading:
		return

	if event is InputEventKey and (event as InputEventKey).pressed:
		var ke := event as InputEventKey
		match ke.keycode:
			KEY_TAB:
				_set_game_mode((_game_mode + 1) % 3)
			KEY_1:
				if _game_mode == GameMode.RUN: _set_cam_mode(CamMode.CAB)
				else: _set_game_mode(GameMode.BUILD)
			KEY_2:
				if _game_mode == GameMode.RUN: _set_cam_mode(CamMode.CHASE)
				else: _set_game_mode(GameMode.PLAN)
			KEY_3:
				if _game_mode == GameMode.RUN: _set_cam_mode(CamMode.INTERIOR)
				else: _set_game_mode(GameMode.RUN)
			KEY_4:
				if _game_mode == GameMode.RUN: _set_cam_mode(CamMode.DOOR_ACTION)
			KEY_5:
				if _game_mode == GameMode.RUN: _set_cam_mode(CamMode.BIRD)
			KEY_F:
				if _game_mode == GameMode.RUN:
					_bus_sim.cycle_active_bus(1)
			KEY_Q:
				if _game_mode == GameMode.RUN:
					var is_man := _bus_sim.toggle_manual_drive()
					_show_toast(L10n.t("手动自由驾驶：W油门 / S刹车 / A,D转向 / X换挡D-R / E开关门 / 方向键转视角", "Manual Free-Drive: W Gas / S Brake / A,D Steer / X Gear / E Doors / Arrows Look") if is_man else L10n.t("已切换为 AI 自动运营", "Switched to AI Autopilot"))
			KEY_X:
				if _game_mode == GameMode.RUN and _bus_sim.manual_drive:
					var g := _bus_sim.toggle_gear_drive_reverse()
					_sound.play_notch_click()
					_show_toast(L10n.t("换挡：", "Gear: ") + BusSim.gear_label(g))
			KEY_C:
				if _game_mode == GameMode.RUN:
					_cab_yaw = 0.0
					_cab_pitch = deg_to_rad(-8.5)
					_door_cam_yaw = 0.0
					_door_cam_pitch = deg_to_rad(8.0)
			KEY_E:
				if _game_mode == GameMode.RUN and _bus_sim.manual_drive:
					_bus_sim.toggle_manual_doors(_sound)
			KEY_H:
				if _game_mode == GameMode.RUN:
					_sound.play_horn()
			KEY_R:
				if _game_mode == GameMode.BUILD:
					_build_stop_side = -_build_stop_side
					_show_toast(L10n.t("站台侧边已翻转", "Flipped bus stop curb side"))
			KEY_P:
				_cycle_pax_rate()
			KEY_F5:
				_save_current_progress(true)
			KEY_F9:
				_load_saved_progress()

	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_camera(-1.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_camera(1.0)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_rmb = mb.pressed
			_last_mouse_pos = mb.position
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging_lmb_pan = mb.pressed
			_last_mouse_pos = mb.position
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if _game_mode == GameMode.BUILD or _game_mode == GameMode.PLAN:
				_handle_map_left_click(mb.position)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_rmb:
			if _game_mode == GameMode.RUN and _cam_mode == CamMode.CHASE:
				_orbit_yaw -= mm.relative.x * 0.0065
				_orbit_pitch = clampf(_orbit_pitch + mm.relative.y * 0.0055, deg_to_rad(3.0), deg_to_rad(72.0))
			elif _game_mode == GameMode.RUN and (_cam_mode == CamMode.CAB or _cam_mode == CamMode.INTERIOR):
				_cab_yaw = clampf(_cab_yaw - mm.relative.x * 0.0045, -1.2, 1.2)
				_cab_pitch = clampf(_cab_pitch - mm.relative.y * 0.0045, -0.55, 0.45)
			else:
				_plan_yaw -= mm.relative.x * 0.005
		elif _dragging_lmb_pan:
			var sc := _plan_height * 0.0014
			var rt := Vector3(cos(_plan_yaw), 0.0, -sin(_plan_yaw))
			var fwd := Vector3(-sin(_plan_yaw), 0.0, -cos(_plan_yaw))
			_plan_target += (-rt * mm.relative.x + fwd * mm.relative.y) * sc
		elif _game_mode == GameMode.BUILD:
			_update_build_hover_preview(mm.position)


func _zoom_camera(step_dir: float) -> void:
	if _game_mode == GameMode.RUN and _cam_mode == CamMode.CHASE:
		_orbit_dist = clampf(_orbit_dist * (1.14 if step_dir > 0.0 else 0.88), 6.5, 90.0)
	else:
		_plan_height = clampf(_plan_height * (1.16 if step_dir > 0.0 else 0.86), 55.0, 2200.0)


func _screen_to_ground_xz(screen_pos: Vector2) -> Variant:
	var orig := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.001:
		return null
	var base_y := Terrain.surface(_plan_target.x, _plan_target.z) if Terrain.active else 0.0
	var t := (base_y - orig.y) / dir.y
	if t < 0.0:
		return null
	var hit := orig + dir * t
	return Vector2(hit.x, hit.z)


func _update_build_hover_preview(screen_pos: Vector2) -> void:
	var hit = _screen_to_ground_xz(screen_pos)
	if hit == null:
		_preview_mi.mesh = null
		return
	var xz := hit as Vector2
	var nearest := _graph.find_nearest_edge(xz, 36.0)
	if nearest.is_empty():
		_preview_mi.mesh = null
		return
	var eid := int(nearest["edge_id"])
	var t := float(nearest["t"])
	var samp := _graph.sample_edge(eid, t)
	var bm := BoxMesh.new()
	if _build_tool == BuildTool.BUS_STOP:
		bm.size = Vector3(3.0, 1.4, 18.0)
		var col := Color(0.88, 0.22, 0.22, 0.55) if _build_stop_style == BusStopBuilder.StopStyle.RAPIDRIDE_BRT else Color(0.16, 0.64, 0.92, 0.55)
		bm.material = _translucent_mat(col)
		_preview_mi.mesh = bm
		var fwd: Vector3 = samp["fwd"]
		var rt := fwd.cross(Vector3.UP).normalized()
		var road_hw := float((_graph.edges[eid] as Dictionary).get("width", 12.0)) * 0.5
		_preview_mi.global_transform = Transform3D(Basis(rt, Vector3.UP, -fwd), (samp["pos"] as Vector3) + rt * (float(_build_stop_side) * (road_hw + 1.4)) + Vector3(0, 0.8, 0))
	else:
		_set_ribbon_preview(_preview_mi, [eid], Color(0.92, 0.24, 0.22, 0.65), 4.2)


func _handle_map_left_click(screen_pos: Vector2) -> void:
	var hit = _screen_to_ground_xz(screen_pos)
	if hit == null:
		return
	var xz := hit as Vector2

	if _game_mode == GameMode.BUILD:
		if _build_tool == BuildTool.BUS_STOP:
			var near := _graph.find_nearest_edge(xz, 36.0)
			if not near.is_empty():
				var sid := _graph.add_bus_stop(int(near["edge_id"]), float(near["t"]), _build_stop_side, _build_stop_style)
				if sid > 0:
					_rebuild_infra_and_operations(true)
					_show_toast(L10n.t("已建造公交站：", "Built Bus Stop: ") + str(_graph.stations[sid]["name"]))
		elif _build_tool == BuildTool.LANE_SINGLE:
			var near := _graph.find_nearest_edge(xz, 36.0)
			if not near.is_empty():
				_graph.set_bus_lane(int(near["edge_id"]), _build_lane_style)
				_rebuild_infra_and_operations(false)
				_show_toast(L10n.t("已铺设 ", "Built ") + BusLaneBuilder.style_name(_build_lane_style))
		elif _build_tool == BuildTool.LANE_PATH:
			var nid := _graph.find_nearest_node(xz, 42.0)
			if nid >= 0:
				if _path_start_node < 0:
					_path_start_node = nid
					_show_toast(L10n.t("已选起点路口，请再点击终点路口自动铺设公交道", "Start junction selected; click destination junction"))
				else:
					var epath := _graph.find_edge_path_between_nodes(_path_start_node, nid)
					for eid: int in epath:
						_graph.set_bus_lane(eid, _build_lane_style)
					_path_start_node = -1
					_rebuild_infra_and_operations(false)
					_show_toast(L10n.t("已沿最短路径铺设 %d 段公交道", "Built %d bus lane segments") % epath.size())
		elif _build_tool == BuildTool.DEMOLISH:
			var sid := _graph.find_nearest_station(xz, 28.0)
			if sid > 0:
				_graph.remove_bus_stop(sid)
				_rebuild_infra_and_operations(false)
				_show_toast(L10n.t("已拆除公交站", "Removed bus stop"))
			else:
				var near := _graph.find_nearest_edge(xz, 28.0)
				if not near.is_empty() and _graph.remove_bus_lane(int(near["edge_id"])):
					_rebuild_infra_and_operations(false)
					_show_toast(L10n.t("已拆除公交专用道", "Removed bus lane"))
	elif _game_mode == GameMode.PLAN:
		var sid := _graph.find_nearest_station(xz, 36.0)
		if sid > 0:
			_draft_station_ids.append(sid)
			_update_draft_route_preview()
			_refresh_plan_ui()


func _update_draft_route_preview() -> void:
	if _draft_station_ids.size() < 2:
		_route_preview_mi.mesh = null
		return
	var eids: Array[int] = []
	for i in range(_draft_station_ids.size() - 1):
		eids.append_array(_graph.find_edge_path_between_stops(_draft_station_ids[i], _draft_station_ids[i + 1]))
	_set_ribbon_preview(_route_preview_mi, eids, Color(0.18, 0.78, 0.96, 0.75), 5.0)


func _set_ribbon_preview(mi: MeshInstance3D, edge_ids: Array[int], col: Color, width: float) -> void:
	if edge_ids.is_empty():
		mi.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	for eid: int in edge_ids:
		if not _graph.edges.has(eid):
			continue
		var pts: Array = _graph.edges[eid]["pts"]
		for i in range(pts.size() - 1):
			var a2: Vector2 = pts[i]
			var b2: Vector2 = pts[i + 1]
			var d := (b2 - a2).normalized()
			var rt := Vector2(-d.y, d.x) * hw
			var ya := (Terrain.surface(a2.x, a2.y) if Terrain.active else 0.0) + 0.35
			var yb := (Terrain.surface(b2.x, b2.y) if Terrain.active else 0.0) + 0.35
			var v0 := Vector3(a2.x - rt.x, ya, a2.y - rt.y)
			var v1 := Vector3(a2.x + rt.x, ya, a2.y + rt.y)
			var v2 := Vector3(b2.x + rt.x, yb, b2.y + rt.y)
			var v3 := Vector3(b2.x - rt.x, yb, b2.y - rt.y)
			for v: Vector3 in [v0, v1, v2, v0, v2, v3]:
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
	mi.global_transform = Transform3D.IDENTITY
	mi.mesh = st.commit()
	mi.material_override = _translucent_mat(col)


static func _translucent_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = Color(col.r, col.g, col.b)
	m.emission_energy_multiplier = 0.8
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# =========================================================================
# SAVE / LOAD & LOCALIZATION HELPERS
# =========================================================================

func _build_current_save_payload(slot_name: String) -> Dictionary:
	return SaveManager.build_payload(
		_current_map_key, slot_name, _graph, _pax_sim.spawn_level,
		_time_hours, _pax_sim.total_delivered, _weather_mode, _bus_sim.export_run_state()
	)


func _save_current_progress(show_msg: bool = false) -> void:
	var ok := SaveManager.save_current(_current_map_key, _build_current_save_payload("Quick Save"))
	if show_msg:
		_show_toast(L10n.t("已保存西雅图公交线网与运营进度 (F5)", "Saved Seattle bus network & run state (F5)") if ok else L10n.t("保存失败", "Save failed"))


func _load_saved_progress() -> void:
	var d := SaveManager.load_current(_current_map_key)
	if d.is_empty():
		_show_toast(L10n.t("暂无可读取的存档", "No save found"))
		return
	_apply_loaded_save_state(d)
	_show_toast(L10n.t("已读取存档 (F9)", "Loaded save (F9)"))


func _apply_loaded_save_state(save_data: Dictionary) -> void:
	_graph.import_state(save_data.get("network", {}))
	_pax_sim.spawn_level = clampi(int(save_data.get("pax_spawn_level", 3)), 1, 5)
	_set_time_hours(float(save_data.get("time_hours", 13.5)))
	_set_weather_mode(int(save_data.get("weather", 0)), false)
	_rebuild_infra_and_operations(true)
	var rs: Dictionary = save_data.get("run_state", {})
	if not rs.is_empty():
		_bus_sim.import_run_state(rs)


func _on_set_language(pref: String) -> void:
	L10n.set_language(pref)
	_refresh_all_labels()


func _cycle_language() -> void:
	var nxt := "en" if L10n.lang == "zh" else "zh"
	_on_set_language(nxt)


func _cycle_pax_rate() -> void:
	_pax_sim.spawn_level = (_pax_sim.spawn_level % 5) + 1
	_btn_pax_rate.text = PassengerSim.spawn_level_name(_pax_sim.spawn_level)
	_show_toast(L10n.t("客流强度：", "Passenger Flow: ") + PassengerSim.spawn_level_name(_pax_sim.spawn_level))


func _on_set_line_ai_style(lid: int, style: int) -> void:
	_bus_sim.set_line_ai_style(lid, style)
	_update_run_hud()


# =========================================================================
# PLANNER MODEL FILTERING & LINE CREATION
# =========================================================================

func _filtered_models() -> Array:
	var out: Array = []
	for m in _bus_models:
		var cat := str((m as Dictionary).get("category", "standard"))
		if _plan_cat_filter == "all" or cat == _plan_cat_filter:
			out.append(m)
	return out if not out.is_empty() else _bus_models


func _current_plan_model() -> Dictionary:
	var arr := _filtered_models()
	if arr.is_empty():
		return {}
	_plan_model_idx = posmod(_plan_model_idx, arr.size())
	return arr[_plan_model_idx] as Dictionary


func _commit_draft_line() -> void:
	if _draft_station_ids.size() < 2:
		_show_toast(L10n.t("请至少在地图上依次点击 2 个公交站", "Click at least 2 bus stops on the map"))
		return
	var spec := _current_plan_model()
	var mkey := str(spec.get("key", "new-flyer-xd40"))
	var lid_num := _graph.next_line_id
	var badge := "R%d" % lid_num if _plan_express else str(lid_num)
	var nm := L10n.t("%s路 · %s", "Route %s · %s") % [badge, str(spec.get("name_en", "Bus")).split(" ")[0]]
	_graph.add_line(nm, badge, mkey, _plan_fleet_count, _draft_station_ids, _plan_express, _plan_tsp)
	_draft_station_ids.clear()
	_route_preview_mi.mesh = null
	_rebuild_infra_and_operations(true)
	_show_toast(L10n.t("已开通公交线路：", "Created Bus Line: ") + nm)


# =========================================================================
# UI CONSTRUCTION (MATCHING 3D-TRAIN-MODE CLEAN DARK GLASS HUD)
# =========================================================================

func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	add_child(_ui_layer)

	var root_c := Control.new()
	root_c.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root_c)

	if _cjk_font != null:
		var th := Theme.new()
		th.default_font = _cjk_font
		th.default_font_size = 14
		root_c.theme = th

	_build_top_bar(root_c)
	_build_build_panel(root_c)
	_build_plan_panel(root_c)
	_build_run_hud(root_c)
	_build_nav_hud(root_c)
	_build_stats_modal(root_c)
	_build_home_overlay(root_c)
	_build_loading_overlay(root_c)

	_toast_panel = _make_panel(Color(0.06, 0.11, 0.18, 0.92))
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_panel.offset_top = 64
	_toast_panel.offset_left = -280
	_toast_panel.offset_right = 280
	_toast_panel.visible = false
	_toast_lbl = Label.new()
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_lbl)
	root_c.add_child(_toast_panel)

	_refresh_all_labels()


func _build_top_bar(parent: Control) -> void:
	_top_bar = _make_panel(Color(0.05, 0.08, 0.13, 0.88))
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_left = 12; _top_bar.offset_right = -12; _top_bar.offset_top = 10; _top_bar.offset_bottom = 54
	_top_bar.visible = false
	parent.add_child(_top_bar)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	_top_bar.add_child(hb)

	_btn_mode_build = _make_btn("[1] 建设站台与公交道", func(): _set_game_mode(GameMode.BUILD))
	_btn_mode_plan = _make_btn("[2] 规划公交线路", func(): _set_game_mode(GameMode.PLAN))
	_btn_mode_run = _make_btn("[3] 运行与驾驶", func(): _set_game_mode(GameMode.RUN))
	hb.add_child(_btn_mode_build)
	hb.add_child(_btn_mode_plan)
	hb.add_child(_btn_mode_run)

	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hb.add_child(sp)

	_btn_weather = _make_btn("晴朗", func(): _set_weather_mode((_weather_mode + 1) % 3, true))
	hb.add_child(_btn_weather)

	_time_slider = HSlider.new()
	_time_slider.min_value = 0.0; _time_slider.max_value = 23.95; _time_slider.step = 0.25; _time_slider.value = _time_hours
	_time_slider.custom_minimum_size = Vector2(110, 24)
	_time_slider.value_changed.connect(func(v: float): if not _updating_slider: _set_time_hours(v))
	hb.add_child(_time_slider)
	_lbl_time = Label.new(); _lbl_time.text = "13:30"; hb.add_child(_lbl_time)

	_btn_pax_rate = _make_btn("3档 标准", func(): _cycle_pax_rate())
	hb.add_child(_btn_pax_rate)
	hb.add_child(_make_btn("F5 保存", func(): _save_current_progress(true)))
	hb.add_child(_make_btn("统计", func(): _stats_modal.visible = not _stats_modal.visible; _refresh_stats_modal()))
	_btn_lang = _make_btn("中文/EN", func(): _cycle_language())
	hb.add_child(_btn_lang)
	hb.add_child(_make_btn("主页", func(): _enter_home_screen()))

	_lbl_fps = Label.new(); _lbl_fps.text = "60 FPS"; hb.add_child(_lbl_fps)


func _build_build_panel(parent: Control) -> void:
	_build_panel = _make_panel(Color(0.05, 0.09, 0.14, 0.90))
	_build_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_build_panel.offset_left = 14; _build_panel.offset_top = 64; _build_panel.offset_right = 310; _build_panel.offset_bottom = 520
	_build_panel.visible = false
	parent.add_child(_build_panel)

	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 8); _build_panel.add_child(vb)
	var title := Label.new(); title.text = "公交设施建设 (任意街道皆可通行)"; vb.add_child(title)

	var tools := [
		["建造公交站台", BuildTool.BUS_STOP],
		["单段公交专用道", BuildTool.LANE_SINGLE],
		["最短路铺设公交道", BuildTool.LANE_PATH],
		["拆除站台 / 专用道", BuildTool.DEMOLISH],
	]
	for td in tools:
		var bt := _make_btn(td[0], func(): _build_tool = int(td[1]); _refresh_build_buttons())
		_build_tool_btns.append(bt); vb.add_child(bt)

	vb.add_child(HSeparator.new())
	var st_lbl := Label.new(); st_lbl.text = "站台类型 (R 键翻转路侧):"; vb.add_child(st_lbl)
	for si in range(3):
		var sb := _make_btn(BusStopBuilder.style_name(si), func(): _build_stop_style = si; _refresh_build_buttons())
		_stop_style_btns.append(sb); vb.add_child(sb)

	vb.add_child(HSeparator.new())
	var ln_lbl := Label.new(); ln_lbl.text = "专用道 / 电车架空网样式:"; vb.add_child(ln_lbl)
	for li in range(4):
		var lb := _make_btn(BusLaneBuilder.style_name(li), func(): _build_lane_style = li; _refresh_build_buttons())
		_lane_style_btns.append(lb); vb.add_child(lb)


func _build_plan_panel(parent: Control) -> void:
	_plan_panel = _make_panel(Color(0.05, 0.09, 0.14, 0.90))
	_plan_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_plan_panel.offset_left = 14; _plan_panel.offset_top = 64; _plan_panel.offset_right = 365; _plan_panel.offset_bottom = 690
	_plan_panel.visible = false
	parent.add_child(_plan_panel)

	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 7); _plan_panel.add_child(vb)
	var t := Label.new(); t.text = "规划公交线路 (在地图依次点击公交站)"; vb.add_child(t)

	var cats_hb := HBoxContainer.new(); cats_hb.add_theme_constant_override("separation", 4); vb.add_child(cats_hb)
	for cd in [["全部", "all"], ["标准", "standard"], ["铰接", "articulated"], ["双层", "double_decker"], ["无轨", "trolley"], ["复古", "vintage"]]:
		var cb := _make_btn(cd[0], func(): _plan_cat_filter = cd[1]; _plan_model_idx = 0; _refresh_plan_ui())
		_plan_cat_btns.append(cb); cats_hb.add_child(cb)

	var m_hb := HBoxContainer.new(); vb.add_child(m_hb)
	m_hb.add_child(_make_btn("◀", func(): _plan_model_idx -= 1; _refresh_plan_ui()))
	_lbl_plan_model = Label.new(); _lbl_plan_model.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _lbl_plan_model.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	m_hb.add_child(_lbl_plan_model)
	m_hb.add_child(_make_btn("▶", func(): _plan_model_idx += 1; _refresh_plan_ui()))

	_lbl_plan_spec = Label.new(); _lbl_plan_spec.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; vb.add_child(_lbl_plan_spec)

	var f_hb := HBoxContainer.new(); vb.add_child(f_hb)
	f_hb.add_child(_make_btn("-", func(): _plan_fleet_count = maxi(1, _plan_fleet_count - 1); _refresh_plan_ui()))
	_lbl_plan_fleet = Label.new(); _lbl_plan_fleet.size_flags_horizontal = Control.SIZE_EXPAND_FILL; _lbl_plan_fleet.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	f_hb.add_child(_lbl_plan_fleet)
	f_hb.add_child(_make_btn("+", func(): _plan_fleet_count = mini(12, _plan_fleet_count + 1); _refresh_plan_ui()))

	var opt_hb := HBoxContainer.new(); vb.add_child(opt_hb)
	_btn_plan_express = _make_btn("RapidRide 快线: 关", func(): _plan_express = not _plan_express; _refresh_plan_ui())
	_btn_plan_tsp = _make_btn("信号优先 TSP: 开", func(): _plan_tsp = not _plan_tsp; _refresh_plan_ui())
	opt_hb.add_child(_btn_plan_express); opt_hb.add_child(_btn_plan_tsp)

	_draft_lbl = Label.new(); _draft_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; vb.add_child(_draft_lbl)
	var act_hb := HBoxContainer.new(); vb.add_child(act_hb)
	_btn_commit_line = _make_btn("开通线路", func(): _commit_draft_line())
	act_hb.add_child(_btn_commit_line)
	act_hb.add_child(_make_btn("清空草稿", func(): _draft_station_ids.clear(); _route_preview_mi.mesh = null; _refresh_plan_ui()))

	vb.add_child(HSeparator.new())
	var l_title := Label.new(); l_title.text = "已开通公交线路:"; vb.add_child(l_title)
	var sc := ScrollContainer.new(); sc.size_flags_vertical = Control.SIZE_EXPAND_FILL; vb.add_child(sc)
	_lines_list_vbox = VBoxContainer.new(); _lines_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL; sc.add_child(_lines_list_vbox)


func _build_run_hud(parent: Control) -> void:
	_run_hud = _make_panel(Color(0.05, 0.08, 0.13, 0.86))
	_run_hud.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_run_hud.offset_left = 14; _run_hud.offset_right = -14; _run_hud.offset_top = -108; _run_hud.offset_bottom = -10
	_run_hud.visible = false
	parent.add_child(_run_hud)

	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 3); _run_hud.add_child(vb)

	var row1 := HBoxContainer.new(); row1.add_theme_constant_override("separation", 12); vb.add_child(row1)
	_lbl_bus_title = Label.new(); _lbl_bus_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row1.add_child(_lbl_bus_title)
	_lbl_bus_stats = Label.new(); row1.add_child(_lbl_bus_stats)
	_lbl_bus_route = Label.new(); row1.add_child(_lbl_bus_route)

	var row2 := HBoxContainer.new(); row2.add_theme_constant_override("separation", 6); vb.add_child(row2)
	var cam_names := ["[1] 驾驶室", "[2] 外景追尾", "[3] 车厢/上层", "[4] 车门特写", "[5] 鸟瞰"]
	for ci in range(cam_names.size()):
		var cb := _make_btn(cam_names[ci], func(): _set_cam_mode(ci))
		_cam_btns.append(cb); row2.add_child(cb)
	row2.add_child(_make_btn("换车 [F]", func(): _bus_sim.cycle_active_bus(1)))
	_btn_drive_mode = _make_btn("AI 自动 [Q]", func(): _bus_sim.toggle_manual_drive(); _update_run_hud())
	row2.add_child(_btn_drive_mode)
	_btn_gear = _make_btn("挡位 D [X]", func(): _bus_sim.toggle_gear_drive_reverse(); _sound.play_notch_click(); _update_run_hud())
	row2.add_child(_btn_gear)
	_btn_doors = _make_btn("开关门 [E]", func(): _bus_sim.toggle_manual_doors(_sound))
	row2.add_child(_btn_doors)
	row2.add_child(_make_btn("鸣笛 [H]", func(): _sound.play_horn()))
	row2.add_child(_make_btn("回正 [C]", func(): _cab_yaw = 0.0; _cab_pitch = deg_to_rad(-8.5)))
	_btn_wipers = _make_btn("雨刷", func(): _bus_sim.wipers_on = not _bus_sim.wipers_on)
	row2.add_child(_btn_wipers)
	_btn_tsp_line = _make_btn("TSP 优先", func():
		var ab := _bus_sim.get_active_bus()
		if not ab.is_empty():
			var lid := int(ab["line_id"])
			_graph.set_line_signal_priority(lid, not _graph.is_line_signal_priority(lid))
			_update_run_hud()
	)
	row2.add_child(_btn_tsp_line)

	var row3 := HBoxContainer.new(); row3.add_theme_constant_override("separation", 6); vb.add_child(row3)
	var l_ai_lbl := Label.new(); l_ai_lbl.text = "线路 AI:"; row3.add_child(l_ai_lbl)
	for pair in [["无默认", BusSim.LINE_AI_NONE], ["缓慢", BusSim.AIStyle.SLOW], ["正常", BusSim.AIStyle.NORMAL], ["狂暴", BusSim.AIStyle.FURIOUS]]:
		var b := _make_btn(pair[0], func():
			var ab := _bus_sim.get_active_bus()
			if not ab.is_empty(): _on_set_line_ai_style(int(ab["line_id"]), int(pair[1]))
		)
		_line_ai_style_btns.append(b); row3.add_child(b)
	var b_ai_lbl := Label.new(); b_ai_lbl.text = "  本车:"; row3.add_child(b_ai_lbl)
	for st_i in range(3):
		var b := _make_btn(BusSim.ai_style_name(st_i), func():
			_bus_sim.set_bus_ai_style(_bus_sim.active_bus_idx, st_i); _update_run_hud()
		)
		_bus_ai_style_btns.append(b); row3.add_child(b)
	row3.add_child(_make_btn("-5", func(): _adjust_bus_ai_max(-5)))
	_lbl_ai_max = Label.new(); _lbl_ai_max.text = "70 km/h"; row3.add_child(_lbl_ai_max)
	row3.add_child(_make_btn("+5", func(): _adjust_bus_ai_max(5)))


func _build_nav_hud(parent: Control) -> void:
	# Sleek Top-Right GPS Navigation, Speed Limit, Stop Docking & Live Rear-Door CCTV Box!
	_nav_hud = _make_panel(Color(0.045, 0.075, 0.125, 0.90))
	_nav_hud.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_nav_hud.offset_right = -14
	_nav_hud.offset_left = -336
	_nav_hud.offset_top = 62
	_nav_hud.offset_bottom = 352
	_nav_hud.visible = false
	parent.add_child(_nav_hud)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	_nav_hud.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	vb.add_child(hdr)
	_nav_hud_title = Label.new()
	_nav_hud_title.text = "导航 · Route E"
	_nav_hud_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_nav_hud_title)
	_nav_hud_limit = Label.new()
	_nav_hud_limit.text = "限速 40"
	_nav_hud_limit.modulate = Color(0.98, 0.84, 0.30)
	hdr.add_child(_nav_hud_limit)
	hdr.add_child(_make_btn("后门", func(): _force_door_cam = not _force_door_cam; _update_run_hud()))

	_nav_map_rect = TextureRect.new()
	_nav_map_rect.texture = _nav_display.nav_tex
	_nav_map_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_nav_map_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_nav_map_rect.custom_minimum_size = Vector2(300, 186)
	vb.add_child(_nav_map_rect)

	_nav_dock_lbl = Label.new()
	_nav_dock_lbl.text = "下一站：Westlake Center (120m)"
	_nav_dock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_nav_dock_lbl)

	# Auto-expanding Live 3D Rear-Door Boarding/Alighting CCTV Monitor!
	_door_cam_box = VBoxContainer.new()
	_door_cam_box.add_theme_constant_override("separation", 4)
	_door_cam_box.visible = false
	vb.add_child(_door_cam_box)
	_door_cam_box.add_child(HSeparator.new())
	_door_cam_status = Label.new()
	_door_cam_status.text = "后车门实时监控 · 上下客中"
	_door_cam_status.modulate = Color(0.42, 0.96, 0.68)
	_door_cam_box.add_child(_door_cam_status)
	_door_cam_rect = TextureRect.new()
	_door_cam_rect.texture = _nav_display.door_tex
	_door_cam_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_door_cam_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_door_cam_rect.custom_minimum_size = Vector2(300, 152)
	_door_cam_box.add_child(_door_cam_rect)


func _build_stats_modal(parent: Control) -> void:
	_stats_modal = _make_panel(Color(0.05, 0.08, 0.13, 0.94))
	_stats_modal.set_anchors_preset(Control.PRESET_CENTER)
	_stats_modal.offset_left = -340; _stats_modal.offset_right = 340; _stats_modal.offset_top = -220; _stats_modal.offset_bottom = 220
	_stats_modal.visible = false
	parent.add_child(_stats_modal)
	var vb := VBoxContainer.new(); _stats_modal.add_child(vb)
	var hb := HBoxContainer.new(); vb.add_child(hb)
	var title := Label.new(); title.text = "西雅图公交运营统计"; title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; hb.add_child(title)
	hb.add_child(_make_btn("关闭", func(): _stats_modal.visible = false))
	_stats_body = VBoxContainer.new(); vb.add_child(_stats_body)


func _build_home_overlay(parent: Control) -> void:
	_home_overlay = Control.new()
	_home_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(_home_overlay)

	var card := _make_panel(Color(0.05, 0.08, 0.14, 0.88))
	card.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	card.offset_left = 56; card.offset_right = 560; card.offset_top = -230; card.offset_bottom = 230
	_home_overlay.add_child(card)

	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 12); card.add_child(vb)
	var h1 := Label.new(); h1.text = "3D Bus Game · 西雅图公交规划与驾驶"; h1.add_theme_font_size_override("font_size", 24); vb.add_child(h1)
	var sub := Label.new(); sub.text = MAP_PRESETS["seattle"]["subtitle"]; sub.modulate = Color(0.56, 0.84, 0.98); vb.add_child(sub)
	var desc := Label.new(); desc.text = MAP_PRESETS["seattle"]["desc"]; desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; vb.add_child(desc)
	vb.add_child(HSeparator.new())
	var fleet_desc := Label.new()
	fleet_desc.text = "12 款精细 3D 公交车库：New Flyer XD40/XD60 RapidRide 铰接、XT40/XT60 西雅图无轨电车、ADL Enviro500 双层巴士、比亚迪 K9M、宇通 E12、奔驰 Citaro G、伦敦双层巴士及 1956/1959 经典复古巴士。"
	fleet_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(fleet_desc)
	vb.add_child(HSeparator.new())

	var btn_demo := _make_btn("进入西雅图 3 线示范公交网（RapidRide + 双层 + 无轨电车）", func(): _start_map_demo_network())
	btn_demo.custom_minimum_size = Vector2(0, 44)
	vb.add_child(btn_demo)

	var btn_free := _make_btn("自由建造 / 继续我的西雅图公交存档", func(): _start_map_continue_or_new())
	btn_free.custom_minimum_size = Vector2(0, 40)
	vb.add_child(btn_free)

	var row_b := HBoxContainer.new(); row_b.add_theme_constant_override("separation", 8); vb.add_child(row_b)
	row_b.add_child(_make_btn("重置西雅图存档", func(): _reset_current_save()))
	row_b.add_child(_make_btn("切换语言 (中文 / EN)", func(): _cycle_language()))


func _build_loading_overlay(parent: Control) -> void:
	_loading_overlay = PanelContainer.new()
	_loading_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.04, 0.06, 0.10, 0.96)
	_loading_overlay.add_theme_stylebox_override("panel", sb)
	parent.add_child(_loading_overlay)

	var center := CenterContainer.new(); _loading_overlay.add_child(center)
	var vb := VBoxContainer.new(); vb.custom_minimum_size = Vector2(420, 120); center.add_child(vb)
	var t := Label.new(); t.text = "3D Bus Game · Seattle"; t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; t.add_theme_font_size_override("font_size", 24); vb.add_child(t)
	_loading_lbl = Label.new(); _loading_lbl.text = "Loading..."; _loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; vb.add_child(_loading_lbl)
	_loading_bar = ProgressBar.new(); _loading_bar.min_value = 0; _loading_bar.max_value = 100; _loading_bar.value = 15; vb.add_child(_loading_bar)


func _set_loading(vis: bool, pct: float, msg: String) -> void:
	if _loading_overlay != null:
		_loading_overlay.visible = vis
	if _loading_bar != null:
		_loading_bar.value = pct
	if _loading_lbl != null and not msg.is_empty():
		_loading_lbl.text = msg


func _refresh_all_labels() -> void:
	_btn_mode_build.text = L10n.t("[1] 建设站台与公交道", "[1] Build Stops & Lanes")
	_btn_mode_plan.text = L10n.t("[2] 规划公交线路", "[2] Plan Bus Routes")
	_btn_mode_run.text = L10n.t("[3] 运行与驾驶", "[3] Run & Drive")
	_btn_weather.text = WeatherSystem.weather_name(_weather_mode)
	_btn_pax_rate.text = PassengerSim.spawn_level_name(_pax_sim.spawn_level)
	_refresh_build_buttons()
	_refresh_plan_ui()
	_update_run_hud()


func _refresh_build_buttons() -> void:
	for i in range(_build_tool_btns.size()):
		_highlight_btn(_build_tool_btns[i], i == _build_tool)
	for i in range(_stop_style_btns.size()):
		_stop_style_btns[i].text = BusStopBuilder.style_name(i)
		_highlight_btn(_stop_style_btns[i], i == _build_stop_style)
	for i in range(_lane_style_btns.size()):
		_lane_style_btns[i].text = BusLaneBuilder.style_name(i)
		_highlight_btn(_lane_style_btns[i], i == _build_lane_style)


func _refresh_plan_ui() -> void:
	var spec := _current_plan_model()
	if not spec.is_empty():
		_lbl_plan_model.text = L10n.model_name(spec)
		var kind_tag := "双层" if bool(spec.get("double_decker", false)) else ("铰接18m" if int(spec.get("sections", 1)) == 2 else ("无轨电车" if bool(spec.get("trolley", false)) else "标准12m"))
		_lbl_plan_spec.text = "%s | %s | 载客 %d | 最高 %d km/h" % [
			kind_tag, str(spec.get("origin", "")), int(spec.get("capacity", 60)), int(spec.get("max_speed_kmh", 70))
		]
	_lbl_plan_fleet.text = L10n.t("配车数：%d 辆", "Fleet: %d buses") % _plan_fleet_count
	_btn_plan_express.text = L10n.t("RapidRide 快线: 开" if _plan_express else "RapidRide 快线: 关", "RapidRide: ON" if _plan_express else "RapidRide: OFF")
	_btn_plan_tsp.text = L10n.t("信号优先 TSP: 开" if _plan_tsp else "信号优先 TSP: 关", "TSP Priority: ON" if _plan_tsp else "TSP Priority: OFF")
	if _draft_station_ids.is_empty():
		_draft_lbl.text = L10n.t("草稿：尚未选站（在地图点击公交站串联）", "Draft: Click bus stops on the map to build route")
	else:
		var nms: Array[String] = []
		for sid in _draft_station_ids:
			if _graph.stations.has(sid):
				nms.append(str(_graph.stations[sid]["name"]).split("·")[0].strip_edges())
		_draft_lbl.text = " -> ".join(nms)


func _refresh_lines_list_ui() -> void:
	if _lines_list_vbox == null:
		return
	for c in _lines_list_vbox.get_children():
		c.queue_free()
	for lid: int in _graph.lines.keys():
		var ln: Dictionary = _graph.lines[lid]
		var hb := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = "%s (%d辆)" % [str(ln["name"]), int(ln["buses_count"])]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.add_child(lbl)
		hb.add_child(_make_btn("删除", func(): _graph.remove_line(lid); _rebuild_infra_and_operations(false)))
		_lines_list_vbox.add_child(hb)


func _update_run_hud() -> void:
	var b := _bus_sim.get_active_bus()
	if b.is_empty():
		_lbl_bus_title.text = L10n.t("当前尚无运行中的公交车（请先在 [2] 规划线路）", "No active buses (Plan a route in [2])")
		return
	var spec: Dictionary = b["spec"]
	var kmh := absf(float(b["speed_mps"])) * 3.6
	var lim := int(b.get("speed_limit_kmh", 45))
	var onboard := (b["pax_dests"] as Array).size()
	var cap := int(b["capacity"])
	var gear_s := BusSim.gear_label(int(b.get("gear", 1)))
	var mode_tag := L10n.t("手动(WASD)", "Manual(WASD)") if _bus_sim.manual_drive else L10n.t("AI自动", "AI")
	_lbl_bus_title.text = "[%s] %s  |  %s" % [str(b["badge"]), str(b["line_name"]), L10n.model_name(spec)]
	_lbl_bus_stats.text = "%.1f/%d km/h  |  %s · %s  |  乘客 %d/%d  |  信号 %s" % [
		kmh, lim, mode_tag, gear_s, onboard, cap, str(b["signal_state"])
	]
	_lbl_bus_route.text = L10n.t("下一站：%s (%.0fm) | 方向键转视角", "Next: %s (%.0fm) | Arrows Look") % [str(b["next_stop_name"]), float(b["next_stop_dist"])]
	_btn_drive_mode.text = L10n.t("手动驾驶 [Q]", "Manual [Q]") if _bus_sim.manual_drive else L10n.t("AI 自动 [Q]", "AI Auto [Q]")
	if _btn_gear != null:
		_btn_gear.text = L10n.t("挡位 %s [X]", "Gear %s [X]") % gear_s
	_btn_tsp_line.text = "TSP: ON" if _graph.is_line_signal_priority(int(b["line_id"])) else "TSP: OFF"
	_lbl_ai_max.text = "%d km/h" % int(b.get("ai_max_kmh", 70))

	# Update Top-Right Navigation & Rear-Door Boarding Monitor HUD Box!
	if _nav_hud != null:
		var style_tag := str((b["bus_info"] as Dictionary).get("cab_style", "xcelsior")).to_upper()
		var is_rr := bool(b.get("gps_rerouting", false))
		_nav_hud_title.text = (
			L10n.t("重新导航 [%s] · %s", "REROUTE [%s] · %s") if is_rr else L10n.t("导航 [%s] · %s", "NAV [%s] · %s")
		) % [str(b["badge"]), style_tag]
		_nav_hud_title.modulate = Color(1.0, 0.80, 0.28) if is_rr else Color(1.0, 1.0, 1.0)
		_nav_hud_limit.text = L10n.t("限速 %d", "LIM %d") % lim
		_nav_hud_limit.modulate = Color(1.0, 0.30, 0.24) if kmh > float(lim + 3) else Color(0.98, 0.86, 0.34)
		var dock_st := str(b.get("dock_status", ""))
		var next_nm := str(b.get("next_stop_name", "")).split("·")[0].strip_edges()
		var next_d := int(round(float(b.get("next_stop_dist", 0.0))))
		var turn_h := int(b.get("turn_hint", 0))
		var turn_d := int(round(float(b.get("turn_hint_dist", 0.0))))
		var turn_txt := ""
		if turn_h == 2:
			turn_txt = L10n.t("↺ 前方调头返回下一站", "↺ Make U-Turn")
		elif turn_h < 0:
			turn_txt = (L10n.t("↰ %dm 后左转", "↰ Left in %dm") % turn_d) if turn_d > 0 else L10n.t("↰ 前方左转", "↰ Left Ahead")
		elif turn_h > 0:
			turn_txt = (L10n.t("↱ %dm 后右转", "↱ Right in %dm") % turn_d) if turn_d > 0 else L10n.t("↱ 前方右转", "↱ Right Ahead")
		else:
			turn_txt = L10n.t("↑ 沿重算路线直行", "↑ Follow Reroute") if is_rr else L10n.t("↑ 沿线路直行", "↑ Straight")
		if dock_st == "docked":
			_nav_dock_lbl.text = L10n.t("✓ 已靠站：%s · 车门已开 (按E关门发车)", "✓ Docked: %s · Doors Open (E to close)") % next_nm
			_nav_dock_lbl.modulate = Color(0.36, 0.96, 0.62)
		elif dock_st == "aligned":
			_nav_dock_lbl.text = L10n.t("✓ 已对准站台：%s (%dm) · 请按 [E] 开门上下客", "✓ Aligned: %s (%dm) · Press [E] Doors") % [next_nm, next_d]
			_nav_dock_lbl.modulate = Color(0.98, 0.84, 0.28)
		elif dock_st == "approach":
			_nav_dock_lbl.text = L10n.t("即将进站：%s (%dm) · 请靠右减速", "Approaching: %s (%dm) · Pull right") % [next_nm, next_d]
			_nav_dock_lbl.modulate = Color(0.56, 0.88, 1.0)
		elif is_rr:
			_nav_dock_lbl.text = L10n.t("已偏航 · %s  |  %s (%dm)", "Rerouting · %s  |  %s (%dm)") % [turn_txt, next_nm, next_d]
			_nav_dock_lbl.modulate = Color(1.0, 0.84, 0.34)
		else:
			_nav_dock_lbl.text = "%s  |  %s (%dm)" % [turn_txt, next_nm, next_d]
			_nav_dock_lbl.modulate = Color(0.88, 0.94, 1.0)

		var show_door_cam := (
			_force_door_cam
			or bool(b.get("doors_target_open", false))
			or float(b.get("door_ratio", 0.0)) > 0.05
			or dock_st in ["aligned", "docked"]
		)
		_door_cam_box.visible = show_door_cam
		_nav_hud.offset_bottom = 532 if show_door_cam else 332
		if show_door_cam:
			var r_st := str(b.get("rear_door_state", "closed"))
			var al_c := int(b.get("stop_alighted_cnt", 0))
			var bd_c := int(b.get("stop_boarded_cnt", 0))
			var wt_c := int(b.get("stop_waiting_cnt", 0))
			var st_txt := L10n.t("乘客下车中 ↓", "Alighting ↓") if r_st == "alighting" else (
				L10n.t("乘客上车中 ↑", "Boarding ↑") if r_st == "boarding" else (
					L10n.t("上下客完成 · 可发车 ✓", "Clear · Ready ✓") if r_st == "ready" else L10n.t("车门关闭", "Doors Closed")
				)
			)
			_door_cam_status.text = L10n.t("后门监控 | %s  ↓%d ↑%d 候%d", "REAR DOOR | %s  ↓%d ↑%d W:%d") % [st_txt, al_c, bd_c, wt_c]
			if _nav_display.door_tex != null and _door_cam_rect.texture != _nav_display.door_tex:
				_door_cam_rect.texture = _nav_display.door_tex

	var col_hit := str(b.get("collision_hit", ""))
	if not col_hit.is_empty():
		var col_msg := L10n.t("发生碰撞：注意避让周边建筑", "Collision: Watch out for buildings")
		if col_hit == "bus_stop":
			col_msg = L10n.t("发生碰撞：注意避让公交站台设施", "Collision: Watch out for bus stop shelter")
		elif col_hit == "pole":
			col_msg = L10n.t("发生碰撞：注意避让路边路灯/电线杆", "Collision: Watch out for streetlamp/utility pole")
		elif col_hit == "vehicle":
			col_msg = L10n.t("发生碰撞：注意避让社会车辆/公交车", "Collision: Watch out for nearby vehicle")
		_show_toast(col_msg)
		b["collision_hit"] = ""

	var lid := int(b["line_id"])
	var l_style := _bus_sim.get_line_ai_style(lid)
	var b_style := int(b.get("ai_style", BusSim.AIStyle.NORMAL))
	var map_l := [BusSim.LINE_AI_NONE, BusSim.AIStyle.SLOW, BusSim.AIStyle.NORMAL, BusSim.AIStyle.FURIOUS]
	for i in range(_line_ai_style_btns.size()):
		_highlight_btn(_line_ai_style_btns[i], map_l[i] == l_style)
	for i in range(_bus_ai_style_btns.size()):
		_highlight_btn(_bus_ai_style_btns[i], i == b_style)


func _adjust_bus_ai_max(delta_kmh: int) -> void:
	var b := _bus_sim.get_active_bus()
	if b.is_empty():
		return
	var top := _bus_sim.bus_spec_max_kmh(b)
	b["ai_max_kmh"] = clampi(int(b.get("ai_max_kmh", top)) + delta_kmh, BusSim.AI_MIN_MAX_KMH, top)
	b["ai_max_custom"] = true
	_update_run_hud()


func _refresh_stats_modal() -> void:
	for c in _stats_body.get_children():
		c.queue_free()
	var s1 := Label.new()
	s1.text = "总公交车数：%d  |  站台数：%d  |  公交道段数：%d  |  在站候车：%d  |  累计运送：%d 人" % [
		_bus_sim.buses.size(), _graph.stations.size(), _graph.built_bus_lanes.size(), _pax_sim.total_waiting(), _pax_sim.total_delivered
	]
	_stats_body.add_child(s1)
	_stats_body.add_child(HSeparator.new())
	for lid: int in _graph.lines.keys():
		var ln: Dictionary = _graph.lines[lid]
		var row := Label.new()
		row.text = "• %s — 配车 %d | 里程 %.2f km | 登车 %d | 到达 %d" % [
			str(ln["name"]), int(ln["buses_count"]), float(_bus_sim.line_dist_m.get(lid, 0.0)) / 1000.0,
			int(_pax_sim.line_boarded.get(lid, 0)), int(_pax_sim.line_delivered.get(lid, 0))
		]
		_stats_body.add_child(row)


func _show_toast(msg: String) -> void:
	_toast_lbl.text = msg
	_toast_panel.visible = true
	_toast_timer = 3.2


# =========================================================================
# AUTOMATED SCREENSHOT TOUR (--shot-dir <dir>) FOR VISUAL VERIFICATION
# =========================================================================

func _process_shot_tour() -> void:
	if _shot_wait > 0:
		_shot_wait -= 1
		return
	DirAccess.make_dir_recursive_absolute(_cli_shot_dir)
	match _shot_stage:
		0:
			# Shot 1: Roll RapidRide E smoothly into a real 90-deg downtown turn and inspect smooth Ackermann + no-whip trailer!
			_bus_sim.active_bus_idx = 0
			_bus_sim.set_manual_drive(false)
			var b0 := _bus_sim.get_active_bus()
			var rlen := float(b0["route_len"])
			var s_start := float(b0["s"])
			var best_s := s_start
			var best_fold := 0.0
			b0.erase("ai_trailer_heading")
			b0.erase("ai_prev_f_pos")
			for k in range(0, 1200):
				var cs := fposmod(s_start + float(k) * 0.5, rlen)
				b0["s"] = cs
				_bus_sim._position_bus_3d_curve(b0, 0.05)
				var secs: Array = b0["bus_info"]["sections"]
				var f0 := -((secs[0] as Node3D).transform.basis.z).normalized()
				var f1 := -((secs[1] as Node3D).transform.basis.z).normalized()
				var ang := acos(clampf(f0.dot(f1), -1.0, 1.0))
				if ang > best_fold:
					best_fold = ang
					best_s = cs
			b0["s"] = best_s
			b0.erase("ai_trailer_heading")
			b0.erase("ai_prev_f_pos")
			_bus_sim._position_bus_3d_curve(b0, 0.05)
			BusBuilder.update_wheels_and_steering(b0["bus_info"], 5.0, float(b0.get("ai_steer_vis", 0.0)), 0.05)
			_run_paused = true
			_set_cam_mode(CamMode.CHASE)
			_orbit_yaw = deg_to_rad(-142.0)
			_orbit_pitch = deg_to_rad(28.0)
			_orbit_dist = 18.5
			_shot_stage = 1; _shot_wait = 10
		1:
			_save_viewport_png(_cli_shot_dir + "/01_artic_smooth_fillet_turn.png")
			# Shot 2: Advance 14m out of the turn to verify smooth natural trailer straightening (zero overshoot/whip!)
			var b0b := _bus_sim.get_active_bus()
			var rlen2 := float(b0b["route_len"])
			for k2 in range(1, 29):
				b0b["s"] = fposmod(float(b0b["s"]) + 0.5, rlen2)
				_bus_sim._position_bus_3d_curve(b0b, 0.05)
			BusBuilder.update_wheels_and_steering(b0b["bus_info"], 5.0, float(b0b.get("ai_steer_vis", 0.0)), 0.05)
			_orbit_yaw = deg_to_rad(152.0)
			_orbit_pitch = deg_to_rad(24.0)
			_orbit_dist = 18.0
			_shot_stage = 2; _shot_wait = 10
		2:
			_save_viewport_png(_cli_shot_dir + "/02_artic_smooth_exit_straighten.png")
			# Shot 3: RapidRide E traveling along its Westlake -> Amazon Spheres segment (verify clear avenue, ZERO building pass-through!)
			var b0c := _bus_sim.get_active_bus()
			var rlen3 := float(b0c["route_len"])
			var st0_off := float((b0c["stops"][0] as Dictionary)["offset"])
			b0c["s"] = fposmod(st0_off + 115.0, rlen3)
			b0c.erase("ai_trailer_heading")
			b0c.erase("ai_prev_f_pos")
			_bus_sim._position_bus_3d_curve(b0c, 0.05)
			_orbit_yaw = deg_to_rad(180.0)
			_orbit_pitch = deg_to_rad(18.0)
			_orbit_dist = 16.5
			_shot_stage = 3; _shot_wait = 10
		3:
			_save_viewport_png(_cli_shot_dir + "/03_demo_route_no_building_clip.png")
			_shot_stage = -1
			get_tree().quit(0)


func _save_viewport_png(path: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img != null:
		img.save_png(path)
		print("Saved screenshot: ", path)


func _make_panel(bg: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = 8; sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8; sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 10; sb.content_margin_right = 10
	sb.content_margin_top = 8; sb.content_margin_bottom = 8
	sb.border_width_left = 1; sb.border_width_right = 1; sb.border_width_top = 1; sb.border_width_bottom = 1
	sb.border_color = Color(0.24, 0.34, 0.46, 0.65)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _make_btn(txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.pressed.connect(cb)
	return b


static func _highlight_btn(btn: Button, active: bool) -> void:
	if btn == null:
		return
	btn.modulate = Color(0.46, 0.92, 1.0) if active else Color(0.92, 0.94, 0.96)


static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	return parsed as Dictionary if typeof(parsed) == TYPE_DICTIONARY else {}
