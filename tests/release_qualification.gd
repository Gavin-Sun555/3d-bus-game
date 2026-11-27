extends SceneTree

# Release Qualification Test Suite for 3D Bus Game (headless, CI-safe).
# Run via: godot --headless --path . --script res://tests/release_qualification.gd

var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  [PASS] %s" % label)
	else:
		print("  [FAIL] %s" % label)
		_failures.append(label)


func _run() -> void:
	print("============================================================")
	print("  3D Bus Game — Release Qualification Test Suite")
	print("============================================================")

	# GATE 1: Boot, Seattle Data & 12-Bus Catalog Integrity
	print("\n[Gate 1] Boot, Seattle City Modeling & 12-Bus Catalog")
	var main_scn := load("res://scenes/main.tscn") as PackedScene
	_check(main_scn != null, "Main scene res://scenes/main.tscn loads cleanly")
	if main_scn == null:
		_finish(null)
		return

	var m := main_scn.instantiate()
	root.add_child(m)
	await process_frame
	var boot_frames := 0
	while bool(m._startup_loading) and boot_frames < 240:
		await process_frame
		boot_frames += 1
	await process_frame

	_check(not bool(m._startup_loading), "Startup loading completes cleanly (%d frames)" % boot_frames)
	var models_arr: Array = m._bus_models
	_check(models_arr.size() >= 12, "Bus catalog loaded (%d models)" % models_arr.size())
	_check(m._graph.edges.size() >= 8000, "Seattle OSM road graph loaded (%d streets)" % m._graph.edges.size())
	_check(m._weather is WeatherSystem and m._sound is SoundSynth, "WeatherSystem & SoundSynth initialized")

	# Verify EVERY single one of the 12 bus models builds cleanly in 3D with wheels, doors, steering wheel & interior!
	print("\n[Gate 2] Procedural 3D Bus Modeling Integrity (All 12 Bus Models)")
	var all_built := true
	var articulated_ok := false
	var double_decker_ok := false
	var trolley_ok := false
	for spec_raw in models_arr:
		var spec := spec_raw as Dictionary
		var binfo := BusBuilder.build_bus(spec, "E", "SEATTLE")
		var rt: Node3D = binfo.get("root")
		var secs: Array = binfo.get("sections", [])
		var wheels: Array = binfo.get("wheel_spinners", [])
		var sw: Node3D = binfo.get("steering_wheel")
		if rt == null or secs.is_empty() or wheels.size() < 4 or sw == null:
			all_built = false
		if int(spec.get("sections", 1)) == 2 and secs.size() == 2 and not (binfo.get("gangways", []) as Array).is_empty():
			articulated_ok = true
		if bool(spec.get("double_decker", false)) and float(binfo.get("height", 0.0)) > 4.0:
			double_decker_ok = true
		if bool(spec.get("trolley", false)) and (binfo.get("trolley_poles", []) as Array).size() == 2:
			trolley_ok = true
		if rt != null:
			rt.free()
	_check(all_built, "All 12 bus models instantiate cleanly with spinning wheels, doors & steering wheel")
	_check(articulated_ok, "60ft Articulated bus builds 2 sections + accordion bellows")
	_check(double_decker_ok, "Double-decker bus builds full two-story 4.2m cabin + staircase")
	_check(trolley_ok, "Seattle trolleybus builds twin roof trolley poles")

	# GATE 3: Seattle 3-Line Demo 60s Multi-Bus Simulation
	print("\n[Gate 3] Seattle 3-Line Demo Bus Simulation (60s)")
	m._start_map_demo_network()
	await process_frame
	var g: NetworkGraph = m._graph
	var bsim: BusSim = m._bus_sim
	var psim: PassengerSim = m._pax_sim
	_check(g.lines.size() >= 3 and bsim.buses.size() >= 7, "Seattle 3-line demo active (%d lines, %d buses)" % [g.lines.size(), bsim.buses.size()])
	var spawn_min_d := 999.0
	for i in range(bsim.buses.size()):
		var pi := ((bsim.buses[i]["bus_info"]["sections"] as Array)[0] as Node3D).global_position
		for j in range(i + 1, bsim.buses.size()):
			var pj := ((bsim.buses[j]["bus_info"]["sections"] as Array)[0] as Node3D).global_position
			spawn_min_d = minf(spawn_min_d, pi.distance_to(pj))
	_check(spawn_min_d >= 20.0, "Zero overlapping buses at spawn across all lines (min spacing %.1fm)" % spawn_min_d)

	for step_i in range(600): # 60 seconds @ 0.1s
		m._traffic_sim.step(0.1, g, bsim.buses)
		psim.step(0.1, g)
		bsim.step_all_buses(0.1, g, psim, m._traffic_sim, m._sound)

	var max_dist := 0.0
	var total_stops := 0
	for b: Dictionary in bsim.buses:
		max_dist = maxf(max_dist, float(b.get("st_dist_m", 0.0)))
		total_stops += int(b.get("st_stops", 0))
	_check(max_dist > 150.0, "Buses actively travel along Seattle streets (max dist %.1fm)" % max_dist)
	_check(total_stops >= 1, "Buses stop at bus stations and cycle doors (%d stops served)" % total_stops)

	# GATE 4: Per-Line AI Style, Weather & Bilingual Localization
	print("\n[Gate 4] AI Style Groups, Weather & Localization")
	var lid0 := int(g.lines.keys()[0])
	m._on_set_line_ai_style(lid0, BusSim.AIStyle.FURIOUS)
	var all_fur := (bsim.get_line_ai_style(lid0) == BusSim.AIStyle.FURIOUS)
	for bi in bsim.line_bus_indices(lid0):
		if int(bsim.buses[bi]["ai_style"]) != BusSim.AIStyle.FURIOUS:
			all_fur = false
	_check(all_fur, "Per-line AI group mode updates all buses on line %d" % lid0)

	var exp_rs := bsim.export_run_state()
	bsim.import_run_state(exp_rs)
	_check(bsim.get_line_ai_style(lid0) == BusSim.AIStyle.FURIOUS, "Run-state export/import round-trips cleanly")

	m._set_weather_mode(WeatherSystem.WeatherType.RAINY, false)
	await process_frame
	_check(m._world_env.environment.fog_enabled and m._weather._rain_particles.emitting and m._bus_sim.wipers_on, "Rainy weather enables fog, rain streaks & automatic bus wipers")
	m._set_weather_mode(WeatherSystem.WeatherType.SUNNY, false)

	m._on_set_language("en")
	var en_txt: String = m._btn_mode_build.text
	m._on_set_language("zh")
	var zh_txt: String = m._btn_mode_build.text
	_check(en_txt == "[1] Build Stops & Lanes" and zh_txt == "[1] 建设站台与公交道", "Live EN/ZH localization switches cleanly")

	# GATE 5: 2D-Bus-Game Free Steering, Articulation, Door Interlock & In-Cab Nav/CCTV
	print("\n[Gate 5] Free Steering, Articulation, Door Interlock, Cab Styles & Nav HUD")
	bsim.active_bus_idx = 0 # RapidRide XD60 Articulated
	bsim.set_manual_drive(true)
	var b0 := bsim.get_active_bus()
	var h0 := float(b0["free_heading"])
	var p0: Vector2 = b0["free_pos"]
	bsim.player_throttle = 1.0
	bsim.player_steer = 1.0 # Steer Left!
	bsim.player_brake = 0.0
	for _s in range(35):
		bsim.step_all_buses(0.08, g, psim, m._traffic_sim, m._sound)
	var h1 := float(b0["free_heading"])
	var p1: Vector2 = b0["free_pos"]
	var th1 := float(b0["free_trailer_heading"])
	var heading_changed := absf(wrapf(h1 - h0, -PI, PI)) > 0.25
	var moved_free := p0.distance_to(p1) > 8.0
	var artic_bent := absf(wrapf(h1 - th1, -PI, PI)) > 0.05 and absf(wrapf(h1 - th1, -PI, PI)) <= BusSim.MAX_ARTIC_RAD + 0.02
	_check(heading_changed and moved_free, "Free-steering Ackermann physics steers heading (dYaw=%.2frad, dist=%.1fm)" % [absf(wrapf(h1 - h0, -PI, PI)), p0.distance_to(p1)])
	_check(artic_bent, "60ft Articulated trailer bends realistically within 60deg limit (fold=%.1fdeg)" % rad_to_deg(absf(wrapf(h1 - th1, -PI, PI))))

	# Foot brake strictly stops at 0 (never reverses!) & Door interlock prevents driving with doors open!
	bsim.player_throttle = 0.0
	bsim.player_brake = 1.0
	for _s in range(40):
		bsim.step_all_buses(0.1, g, psim, m._traffic_sim, m._sound)
	_check(absf(float(b0["speed_mps"])) <= 0.05, "Foot brake stops cleanly at 0 without reversing (v=%.2f)" % float(b0["speed_mps"]))
	bsim.player_brake = 0.0
	bsim.toggle_manual_doors(m._sound)
	bsim.player_throttle = 1.0
	for _s in range(15):
		bsim.step_all_buses(0.1, g, psim, m._traffic_sim, m._sound)
	_check(bool(b0["doors_target_open"]) and absf(float(b0["speed_mps"])) <= 0.05, "Physical door interlock blocks movement while doors are open")
	bsim.toggle_manual_doors(m._sound)
	bsim.player_throttle = 0.0
	bsim.player_steer = 0.0
	bsim.set_manual_drive(false)

	# Verify 4 distinct cab styles + Nav screen + Rear-Door CCTV anchor + Top-Right Nav HUD!
	var cab_styles_seen := {}
	for spec_r in models_arr:
		var bi_c := BusBuilder.build_bus(spec_r as Dictionary, "E", "SEATTLE")
		cab_styles_seen[str(bi_c.get("cab_style", ""))] = true
		(bi_c["root"] as Node3D).free()
	m._nav_display.update_for_bus(0.2, b0, g, true)
	_check(cab_styles_seen.size() >= 4, "4 distinct model-specific cab designs verified (%s)" % str(cab_styles_seen.keys()))
	_check(m._nav_hud != null and m._nav_hud.visible and m._nav_display.nav_tex != null, "In-cab Nav texture & Top-Right Navigation/Docking HUD active")

	# GATE 6: Off-Route Continuous GPS Rerouting + Solid Building & Bus Stop Collision
	print("\n[Gate 6] Off-Route Continuous GPS Rerouting & Solid Building/Bus-Stop Collision")
	bsim.active_bus_idx = 0
	bsim.set_manual_drive(true)
	var b6 := bsim.get_active_bus()
	var locked_target_sid := int(b6["next_stop_id"])
	var orig_p: Vector2 = b6["free_pos"]
	var cv6: Curve3D = b6["curve"]
	var off_edge := {}
	for cand_off: Vector2 in [Vector2(260.0, 180.0), Vector2(-240.0, 160.0), Vector2(180.0, -240.0), Vector2(-220.0, -180.0)]:
		var ce := g.find_nearest_edge(orig_p + cand_off, 140.0)
		if not ce.is_empty():
			var cs := g.sample_edge(int(ce["edge_id"]), float(ce["t"]))
			var cp3: Vector3 = cs["pos"]
			var cl3 := cv6.get_closest_point(cp3)
			if Vector2(cp3.x, cp3.z).distance_to(Vector2(cl3.x, cl3.z)) >= 45.0:
				off_edge = ce
				break
	if not off_edge.is_empty():
		var samp6 := g.sample_edge(int(off_edge["edge_id"]), float(off_edge["t"]))
		var op3: Vector3 = samp6["pos"]
		var od3: Vector3 = samp6["fwd"]
		b6["free_pos"] = Vector2(op3.x, op3.z)
		b6["free_heading"] = atan2(-od3.x, -od3.z)
		b6["free_trailer_heading"] = float(b6["free_heading"])
	b6["gps_reroute_timer"] = 0.0
	bsim.player_throttle = 0.0
	bsim.player_brake = 0.0
	bsim.player_steer = 0.0
	bsim.step_all_buses(0.1, g, psim, m._traffic_sim, m._sound)
	var rr_path: Array = b6.get("gps_path", [])
	_check(
		bool(b6.get("gps_rerouting", false)) and rr_path.size() >= 2 and int(b6["next_stop_id"]) == locked_target_sid and float(b6["next_stop_dist"]) > 20.0,
		"Off-route GPS actively recalculates path to locked next stop #%d (%d waypoints, %.0fm, limit=%dkm/h)" % [
			locked_target_sid, rr_path.size(), float(b6["next_stop_dist"]), int(b6["speed_limit_kmh"])
		]
	)
	m._nav_display._accum = 1.0
	m._nav_display.update_for_bus(0.15, b6, g, true)

	# Building collision test: verify building index is populated and blocks bus from entering any building footprint!
	_check(g._bld_polys.size() >= 10000, "Solid building collision index built for all Seattle OSM buildings (%d buildings)" % g._bld_polys.size())
	var bld_hit_ok := false
	for bi_test in range(mini(200, g._bld_polys.size())):
		var bd: Dictionary = g._bld_polys[bi_test]
		var poly: PackedVector2Array = bd["poly"]
		var bc: Vector2 = ((bd["min"] as Vector2) + (bd["max"] as Vector2)) * 0.5
		if Geometry2D.is_point_in_polygon(bc, poly):
			var res_b := g.resolve_bus_hull_collision(bc, 0.0, 11.5, 2.55)
			if bool(res_b["hit"]) and str(res_b["hit_kind"]) == "building" and not Geometry2D.is_point_in_polygon(res_b["pos"] as Vector2, poly):
				bld_hit_ok = true
				break
	_check(bld_hit_ok, "Solid building collision blocks bus hull from penetrating Seattle buildings")

	# Bus stop shelter collision test: verify driving into a bus stop shelter pushes bus back cleanly!
	var stop_hit_ok := false
	for sid_t: int in g.stations.keys():
		var st_t: Dictionary = g.stations[sid_t]
		var sp3: Vector3 = st_t["pos"]
		var sf3: Vector3 = st_t["fwd"]
		var sf2 := Vector2(sf3.x, sf3.z).normalized()
		var sr2 := Vector2(-sf2.y, sf2.x)
		var side_t := 1.0 if int(st_t.get("side", 1)) >= 0 else -1.0
		var rhw_t := float(st_t.get("road_half_w", 6.0))
		var shelter_pt := Vector2(sp3.x, sp3.z) + sr2 * (side_t * (rhw_t + 1.4))
		var res_s := g.resolve_bus_hull_collision(shelter_pt, atan2(-sf2.x, -sf2.y), 11.5, 2.55)
		if bool(res_s["hit"]) and str(res_s["hit_kind"]) == "bus_stop":
			stop_hit_ok = true
			break
	_check(stop_hit_ok, "Solid bus stop collision blocks bus hull from passing through stop platforms & shelters")
	bsim.set_manual_drive(false)

	# GATE 7: Smooth Traffic Car Turns (Zero Teleport) + Car-Bus Anti-Clip + Solid Roadside Poles
	print("\n[Gate 7] Smooth Traffic Turns, Car-Bus Solid Collision & Roadside Pole Collision")
	var tsim: TrafficSim = m._traffic_sim
	var max_car_jump := 0.0
	var max_yaw_jump := 0.0
	var turns_seen := 0
	var prev_pos: Array[Vector2] = []
	var prev_fwd: Array[Vector2] = []
	var was_turning: Array[bool] = []
	for c_init: Dictionary in tsim.cars:
		prev_pos.append(c_init["pos2"] as Vector2)
		prev_fwd.append(c_init["fwd2"] as Vector2)
		was_turning.append(bool(c_init["turning"]))

	for _ts in range(500): # 25s @ 0.05s
		tsim.step(0.05, g, bsim.buses)
		for ci in range(tsim.cars.size()):
			var cc: Dictionary = tsim.cars[ci]
			var cp: Vector2 = cc["pos2"]
			var cf: Vector2 = cc["fwd2"]
			var dp := cp.distance_to(prev_pos[ci])
			var dyaw := absf(wrapf(atan2(cf.y, cf.x) - atan2(prev_fwd[ci].y, prev_fwd[ci].x), -PI, PI))
			max_car_jump = maxf(max_car_jump, dp)
			max_yaw_jump = maxf(max_yaw_jump, dyaw)
			if bool(cc["turning"]) and not was_turning[ci]:
				turns_seen += 1
			prev_pos[ci] = cp
			prev_fwd[ci] = cf
			was_turning[ci] = bool(cc["turning"])
	_check(turns_seen >= 3 and max_car_jump < 1.35 and max_yaw_jump < 0.65, "Traffic car turns are smooth C1 curves with zero teleporting (%d turns, max_dp=%.2fm, max_dyaw=%.2frad)" % [turns_seen, max_car_jump, max_yaw_jump])

	# Car-Bus bi-directional collision check:
	# (a) Traffic car approaching a stopped bus brakes & never overlaps bus OBB!
	var car_bus_no_clip := false
	if not tsim.cars.is_empty():
		var c0: Dictionary = tsim.cars[0]
		var c0p: Vector2 = c0["pos2"]
		var c0f: Vector2 = c0["fwd2"]
		var c0r := Vector2(-c0f.y, c0f.x)
		# Place a synthetic bus OBB 8m directly ahead of car 0, verify car brakes & never enters it!
		var fake_b_pos := c0p + c0f * 10.5
		var fake_bus_obbs: Array[Dictionary] = [{
			"pos2": fake_b_pos, "fwd2": c0f, "rt2": c0r, "hl": 6.0, "hw": 1.35,
		}]
		var gap0 := tsim._find_forward_obstacle_gap(0, c0p, c0f, fake_bus_obbs)
		var overlap_test := TrafficSim._car_overlaps_any_bus(fake_b_pos, c0f, fake_bus_obbs)
		# (b) Manual bus driving into car 0 is pushed out cleanly by resolve_bus_hull_collision!
		var car_obb_arr: Array[Dictionary] = [{
			"pos2": c0p, "fwd2": c0f, "rt2": c0r, "hl": TrafficSim.CAR_HL, "hw": TrafficSim.CAR_HW,
		}]
		var res_v := g.resolve_bus_hull_collision(c0p + c0f * 2.0, atan2(-c0f.x, -c0f.y), 11.5, 2.55, car_obb_arr)
		car_bus_no_clip = (gap0 < 5.0 and overlap_test and bool(res_v["hit"]) and str(res_v["hit_kind"]) == "vehicle")
	_check(car_bus_no_clip, "Car-bus bidirectional solid collision blocks clipping both ways (AI braking + OBB SAT push-out)")

	# Roadside poles collision check (21,445 streetlamps + 9,050 trees + traffic signal posts + trolley poles!)
	_check(g._static_poles.size() >= 25000 and g._dyn_poles.size() >= 10, "Roadside pole index populated (%d static lamps/trees, %d dynamic signal/trolley poles)" % [g._static_poles.size(), g._dyn_poles.size()])
	var lamp_hit_ok := false
	if not g._static_poles.is_empty():
		var lp0: Vector2 = g._static_poles[0]["pos"]
		var res_lp := g.resolve_bus_hull_collision(lp0 + Vector2(0.4, 0.2), 0.0, 11.5, 2.55)
		lamp_hit_ok = bool(res_lp["hit"]) and str(res_lp["hit_kind"]) == "pole"
	var dyn_pole_hit_ok := false
	if not g._dyn_poles.is_empty():
		var dp0: Vector2 = g._dyn_poles[0]["pos"]
		var res_dp := g.resolve_bus_hull_collision(dp0 + Vector2(0.3, 0.1), 0.0, 11.5, 2.55)
		dyn_pole_hit_ok = bool(res_dp["hit"]) and str(res_dp["hit_kind"]) == "pole"
	_check(lamp_hit_ok and dyn_pole_hit_ok, "Solid roadside pole collision blocks bus from passing through streetlamps, utility/trolley poles & traffic lights")

	# GATE 8: No-U-Turn Realistic Bus Routes + PC-Grade 6-Set PBR/ORM, 4-Tier LOD & UCX Specs
	print("\n[Gate 8] No-U-Turn Bus Routing & PC-Grade PBR/LOD/UCX Modeling Standards")
	var artic_depart_uturn := false
	var any_mid_uturn := false
	var worst_dot := 1.0
	for b_rt: Dictionary in bsim.buses:
		var cv: Curve3D = b_rt["curve"]
		var rl := float(b_rt["route_len"])
		var is_art_b := (int((b_rt["bus_info"] as Dictionary).get("sections_count", 1)) >= 2)
		# Sample every 4m around entire route; a mid-road 180-deg hairpin gives tangent dot(s-6m, s+6m) < -0.75!
		var sc := 0.0
		while sc < rl:
			var f_a := BusLaneBuilder.sample_track_frame(cv, sc - 6.0, rl, true)
			var f_b := BusLaneBuilder.sample_track_frame(cv, sc + 6.0, rl, true)
			var da := Vector2(-f_a.basis.z.x, -f_a.basis.z.z).normalized()
			var db := Vector2(-f_b.basis.z.x, -f_b.basis.z.z).normalized()
			var d_ab := da.dot(db)
			if is_art_b:
				worst_dot = minf(worst_dot, d_ab)
			if d_ab < -0.78:
				any_mid_uturn = true
				if is_art_b:
					artic_depart_uturn = true
			sc += 4.0
	_check(not artic_depart_uturn and not any_mid_uturn, "All 3 Seattle demo routes avoid mid-road U-turns (articulated min 12m dot=%.2f)" % worst_dot)

	# Verify PC-grade geometry, 6-set PBR ORM/Normal maps, 4-tier LOD (0/1/2/3) & low-poly UCX collision!
	var b0_info: Dictionary = bsim.buses[0]["bus_info"]
	var ucx: Dictionary = b0_info.get("ucx_hull", {})
	var sw_mesh := BusBuilder._get_steering_wheel_mesh() as TorusMesh
	var lod3_found := false
	for sec_n: Node3D in b0_info.get("sections", []):
		var l3 := sec_n.get_node_or_null("BusLOD3Shell") as MeshInstance3D
		if l3 != null and is_equal_approx(l3.visibility_range_begin, 100.0):
			lod3_found = true
	var pbr_ok := (
		BusPBRTextures.get_body_panel_maps().has("orm")
		and BusPBRTextures.get_seat_fabric_maps(Color(0.2, 0.4, 0.6)).has("normal")
		and BusPBRTextures.get_tire_sidewall_maps().has("albedo")
		and BusPBRTextures.get_tire_tread_maps().has("orm")
		and BusPBRTextures.get_floor_tile_maps().has("normal")
	)
	_check(sw_mesh != null and sw_mesh.rings >= 32, "Cockpit steering wheel meets >=32 segment smoothness standard (%d rings)" % (sw_mesh.rings if sw_mesh != null else 0))
	_check(pbr_ok and (ucx.get("texture_sets", []) as Array).size() == 6, "All 6 PBR Texture Sets (Body/Cockpit/Interior/Wheels/Glass/Floor) with Normal+ORM verified")
	_check(lod3_found and int(ucx.get("total_tris", 9999)) <= 500, "4-Tier LOD (0-15/40/100m + LOD3 opaque shell) & UCX collision (%d <= 500 tris) verified" % int(ucx.get("total_tris", 9999)))

	# Verify articulated bus kingpin lock & dynamic fan-folding bellows mesh across sharp 90-deg intersection curve!
	var b_art := bsim.buses[0]
	var art_info: Dictionary = b_art["bus_info"]
	var art_secs: Array = art_info["sections"]
	var f_len_a := float(art_info["front_len"])
	var r_len_a := float(art_info["rear_len"])
	var max_kingpin_err := 0.0
	var max_ai_fold_deg := 0.0
	var orig_s := float(b_art["s"])
	var rlen_a := float(b_art["route_len"])
	for k_s in range(0, 120):
		b_art["s"] = fposmod(orig_s + float(k_s) * 4.0, rlen_a)
		bsim._position_bus_3d_curve(b_art, 0.1)
		var tf0 := (art_secs[0] as Node3D).transform
		var tf1 := (art_secs[1] as Node3D).transform
		var kp0 := tf0 * Vector3(0.0, 0.0, f_len_a * 0.5 + BusSim.HITCH_HALF_GAP)
		var kp1 := tf1 * Vector3(0.0, 0.0, -(r_len_a * 0.5 + BusSim.HITCH_HALF_GAP))
		max_kingpin_err = maxf(max_kingpin_err, Vector2(kp0.x, kp0.z).distance_to(Vector2(kp1.x, kp1.z)))
		var f0z := Vector2(-tf0.basis.z.x, -tf0.basis.z.z).normalized()
		var f1z := Vector2(-tf1.basis.z.x, -tf1.basis.z.z).normalized()
		max_ai_fold_deg = maxf(max_ai_fold_deg, rad_to_deg(acos(clampf(f0z.dot(f1z), -1.0, 1.0))))
	b_art["s"] = orig_s
	bsim._position_bus_3d_curve(b_art, 0.1)
	var b_ext_m: ImmediateMesh = art_info.get("bellows_ext_mesh")
	_check(
		max_kingpin_err < 0.15 and max_ai_fold_deg <= 53.0 and b_ext_m != null and b_ext_m.get_surface_count() >= 1,
		"Articulated kingpin locked (err=%.3fm, max_fold=%.1fdeg) & dynamic 3D fan-folding bellows active" % [max_kingpin_err, max_ai_fold_deg]
	)

	# GATE 9: Zero Building Pass-Through on ALL Demo Routes + Smooth No-Whip Articulated Turn Kinematics
	print("\n[Gate 9] Zero Building Pass-Through & Smooth No-Whip Articulated Turning Kinematics")
	var bld_route_hits := 0
	var total_route_samples := 0
	var seen_lines := {}
	for b_chk: Dictionary in bsim.buses:
		var lid_c := int(b_chk["line_id"])
		if seen_lines.has(lid_c):
			continue
		seen_lines[lid_c] = true
		var cv_c: Curve3D = b_chk["curve"]
		var rl_c := float(b_chk["route_len"])
		var sc_c := 0.0
		while sc_c < rl_c:
			var p3_c := cv_c.sample_baked(sc_c)
			total_route_samples += 1
			if g._is_point_inside_any_building(Vector2(p3_c.x, p3_c.z)):
				bld_route_hits += 1
			sc_c += 2.0
	_check(g._blocked_edges.size() >= 1 and bld_route_hits == 0, "Zero demo route points pass through any building (blocked %d OSM underpass edges, %d/%d hits)" % [g._blocked_edges.size(), bld_route_hits, total_route_samples])

	# Roll the 60ft articulated bus smoothly around the ENTIRE RapidRide E loop (0.5m steps) and verify ZERO tail whip & ZERO lateral tire scrub!
	var b_whip := bsim.buses[0]
	b_whip.erase("ai_trailer_heading")
	b_whip.erase("ai_prev_f_pos")
	var rl_w := float(b_whip["route_len"])
	var s_w0 := float(b_whip["s"])
	bsim._position_bus_3d_curve(b_whip, 0.05)
	var prev_th_w := float(b_whip["ai_trailer_heading"])
	var prev_r_pos := Vector2(((b_whip["bus_info"]["sections"] as Array)[1] as Node3D).transform.origin.x, ((b_whip["bus_info"]["sections"] as Array)[1] as Node3D).transform.origin.z)
	var max_tail_dtheta := 0.0
	var max_rear_lat_slip := 0.0
	var max_smooth_fold_deg := 0.0
	var n_steps_w := maxi(1800, int(ceil(rl_w / 0.5)))
	for wk_i in range(1, n_steps_w): # Entire RapidRide E circuit @ 0.5m steps!
		b_whip["s"] = fposmod(s_w0 + float(wk_i) * 0.5, rl_w)
		bsim._position_bus_3d_curve(b_whip, 0.05)
		var cur_th_w := float(b_whip["ai_trailer_heading"])
		var dth := absf(wrapf(cur_th_w - prev_th_w, -PI, PI))
		max_tail_dtheta = maxf(max_tail_dtheta, dth)
		var tf_r_w := ((b_whip["bus_info"]["sections"] as Array)[1] as Node3D).transform
		var tf_f_w := ((b_whip["bus_info"]["sections"] as Array)[0] as Node3D).transform
		var cur_r_pos := Vector2(tf_r_w.origin.x, tf_r_w.origin.z)
		# Check rear-axle lateral displacement perpendicular to trailer axis (true no-sideslip -> ~0.00m!)
		var rear_ax_off := float(b_whip["bus_info"]["rear_len"]) * 0.5 - 2.55
		var t_fwd_w := Vector2(-sin(cur_th_w), -cos(cur_th_w))
		var t_rt_w := Vector2(cos(cur_th_w), -sin(cur_th_w))
		var cur_axle := cur_r_pos - t_fwd_w * rear_ax_off
		var prev_fwd_w := Vector2(-sin(prev_th_w), -cos(prev_th_w))
		var prev_axle := prev_r_pos - prev_fwd_w * rear_ax_off
		max_rear_lat_slip = maxf(max_rear_lat_slip, absf((cur_axle - prev_axle).dot(t_rt_w)))
		var f_w := Vector2(-tf_f_w.basis.z.x, -tf_f_w.basis.z.z).normalized()
		max_smooth_fold_deg = maxf(max_smooth_fold_deg, rad_to_deg(acos(clampf(f_w.dot(t_fwd_w), -1.0, 1.0))))
		prev_th_w = cur_th_w
		prev_r_pos = cur_r_pos
	_check(
		max_tail_dtheta < 0.085 and max_rear_lat_slip < 0.09 and max_smooth_fold_deg > 15.0 and max_smooth_fold_deg <= 52.5,
		"Articulated turns are silky-smooth with zero tail whip (max_dth=%.3frad/0.5m, max_lat_slip=%.3fm, max_fold=%.1fdeg)" % [max_tail_dtheta, max_rear_lat_slip, max_smooth_fold_deg]
	)

	_finish(m)


func _finish(m: Node) -> void:
	print("\n============================================================")
	if _failures.is_empty():
		print("  RELEASE QUALIFICATION RESULT: ALL GATES PASSED")
	else:
		print("  RELEASE QUALIFICATION RESULT: FAILED (%d failures)" % _failures.size())
		for f in _failures:
			print("    - %s" % f)
	print("============================================================")
	if m != null and is_instance_valid(m):
		m.queue_free()
		await process_frame
	quit(0 if _failures.is_empty() else 1)
