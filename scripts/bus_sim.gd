class_name BusSim
extends Node3D

const NOTCH_LABELS := ["EB", "B4", "B3", "B2", "B1", "N", "P1", "P2", "P3", "P4"]
const NOTCH_NEUTRAL := 5
const MAX_ARTIC_RAD := deg_to_rad(52.0) # Authentic 52-deg articulated bus turntable fold limit!
const HITCH_HALF_GAP := 0.66 # 1.32m accordion bellows bay (zero inner-corner self-clip up to 52 deg!)

enum AIStyle {
	SLOW = 0,
	NORMAL = 1,
	FURIOUS = 2,
}
const AI_STYLE_NAMES := ["缓慢", "正常", "狂暴"]
const AI_STYLE_NAMES_EN := ["Slow", "Normal", "Furious"]
const LINE_AI_NONE := -1
const AI_MIN_MAX_KMH := 15
const AI_SPEED_STEP_KMH := 5

var buses: Array[Dictionary] = []
var _bus_ai_prefs: Dictionary = {}
var line_ai_styles: Dictionary = {}
var active_bus_idx := 0
var manual_drive := false
var _anim_time := 0.0
var _step_frame := 0
var operating_seconds := 0.0
var line_dist_m: Dictionary = {}
var _last_bus_of_line: Dictionary = {}
var wipers_on := false

# Live player driving inputs (2D-bus-game style: W=throttle, S=foot brake, A/D=steer, Space=handbrake)
var player_throttle := 0.0
var player_brake := 0.0
var player_steer := 0.0 # +1 = Left, -1 = Right
var player_handbrake := false


static func ai_style_name(st: int) -> String:
	var i := clampi(st, 0, AI_STYLE_NAMES.size() - 1)
	return AI_STYLE_NAMES_EN[i] if L10n.is_en() else AI_STYLE_NAMES[i]


static func gear_label(g: int) -> String:
	if g < 0: return "R"
	if g == 0: return "N"
	return "D"


func get_line_ai_style(lid: int) -> int:
	return int(line_ai_styles.get(lid, LINE_AI_NONE))


func set_line_ai_style(lid: int, style: int) -> void:
	if style < 0 or style > 2:
		line_ai_styles.erase(lid)
		return
	line_ai_styles[lid] = style
	for b: Dictionary in buses:
		if int(b["line_id"]) == lid:
			b["ai_style"] = style


func set_bus_ai_style(bus_idx: int, style: int) -> void:
	if bus_idx >= 0 and bus_idx < buses.size():
		buses[bus_idx]["ai_style"] = clampi(style, 0, 2)


func bus_spec_max_kmh(b: Dictionary) -> int:
	return maxi(AI_MIN_MAX_KMH, int((b.get("spec", {}) as Dictionary).get("max_speed_kmh", 70)))


func line_bus_indices(lid: int) -> Array[int]:
	var out: Array[int] = []
	for i in range(buses.size()):
		if int(buses[i]["line_id"]) == lid:
			out.append(i)
	return out


func get_active_bus() -> Dictionary:
	if buses.is_empty():
		return {}
	active_bus_idx = clampi(active_bus_idx, 0, buses.size() - 1)
	return buses[active_bus_idx]


func set_manual_drive(enabled: bool) -> void:
	if manual_drive == enabled:
		return
	var b := get_active_bus()
	manual_drive = enabled
	if b.is_empty():
		return
	if enabled:
		_enter_free_drive_on_bus(b)
	else:
		_exit_free_drive_on_bus(b)


func toggle_manual_drive() -> bool:
	set_manual_drive(not manual_drive)
	return manual_drive


func toggle_gear_drive_reverse() -> int:
	var b := get_active_bus()
	if b.is_empty():
		return 1
	if absf(float(b["speed_mps"])) > 1.4:
		return int(b.get("gear", 1))
	var cur := int(b.get("gear", 1))
	var nxt := -1 if cur >= 0 else 1
	b["gear"] = nxt
	return nxt


func _enter_free_drive_on_bus(b: Dictionary) -> void:
	var binfo: Dictionary = b["bus_info"]
	var secs: Array = binfo["sections"]
	var sec0 := secs[0] as Node3D
	var tf0 := sec0.global_transform
	var fwd0 := (-tf0.basis.z).normalized()
	b["free_mode"] = true
	b["free_pos"] = Vector2(tf0.origin.x, tf0.origin.z)
	b["free_heading"] = atan2(-fwd0.x, -fwd0.z)
	if secs.size() >= 2:
		var tf1 := (secs[1] as Node3D).global_transform
		var fwd1 := (-tf1.basis.z).normalized()
		b["free_trailer_heading"] = atan2(-fwd1.x, -fwd1.z)
	else:
		b["free_trailer_heading"] = float(b["free_heading"])
	b["gear"] = 1
	var t_idx := _find_next_stop_idx(b["stops"], float(b["s"]), float(b["route_len"]))
	b["target_stop_idx"] = t_idx
	var stops_arr: Array = b["stops"]
	if not stops_arr.is_empty():
		var tst: Dictionary = stops_arr[clampi(t_idx, 0, stops_arr.size() - 1)]
		b["next_stop_id"] = int(tst["station_id"])
		b["next_stop_name"] = str(tst["name"])
	b["serviced_target_stop"] = false
	b["gps_rerouting"] = false
	b["gps_path"] = []
	b["gps_reroute_timer"] = 0.0
	b["collision_hit"] = ""


func _exit_free_drive_on_bus(b: Dictionary) -> void:
	b["free_mode"] = false
	b["gps_rerouting"] = false
	b["gps_path"] = []
	b["collision_hit"] = ""
	var curve: Curve3D = b["curve"]
	var rlen: float = float(b["route_len"])
	var fp: Vector2 = b.get("free_pos", Vector2.ZERO)
	var y := Terrain.surface(fp.x, fp.y) if Terrain.active else 0.0
	var s_proj := curve.get_closest_offset(Vector3(fp.x, y, fp.y))
	var front_len := float((b["bus_info"] as Dictionary)["front_len"])
	b["s"] = fposmod(s_proj + front_len * 0.5, rlen)
	b["speed_mps"] = maxf(0.0, float(b["speed_mps"]))
	b["gear"] = 1


func cycle_active_bus(delta_i: int = 1) -> void:
	if buses.is_empty():
		return
	var was_manual := manual_drive
	if was_manual:
		set_manual_drive(false)
	active_bus_idx = posmod(active_bus_idx + delta_i, buses.size())
	var lid := int(buses[active_bus_idx]["line_id"])
	_last_bus_of_line[lid] = active_bus_idx
	if was_manual:
		set_manual_drive(true)


func rebuild_fleet(graph: NetworkGraph, catalogue: Array, night_factor: float) -> void:
	var line_ord_counts: Dictionary = {}
	for old_b: Dictionary in buses:
		var old_lid := int(old_b.get("line_id", -1))
		var ord_i := int(line_ord_counts.get(old_lid, 0))
		line_ord_counts[old_lid] = ord_i + 1
		_bus_ai_prefs["%d:%d" % [old_lid, ord_i]] = {
			"ai_style": int(old_b.get("ai_style", AIStyle.NORMAL)),
			"ai_max_kmh": int(old_b.get("ai_max_kmh", bus_spec_max_kmh(old_b))),
			"ai_max_custom": bool(old_b.get("ai_max_custom", false)),
		}
	for c in get_children():
		c.queue_free()
	buses.clear()
	active_bus_idx = 0
	manual_drive = false
	operating_seconds = 0.0
	line_dist_m.clear()

	for lid: int in graph.lines.keys():
		var ln: Dictionary = graph.lines[lid]
		var compiled := graph.compile_line_route(ln)
		if compiled.is_empty():
			continue

		var spec := _find_model_spec(catalogue, str(ln.get("model_key", "new-flyer-xd40")))
		var fleet_n := clampi(int(ln.get("buses_count", 2)), 1, 12)
		var route_len := float(compiled["length"])
		var stops: Array = compiled["stops"]
		var cap := int(spec.get("capacity", 60))
		var badge := str(ln.get("badge", str(lid)))
		var dest_txt := "SEATTLE TRANSIT"
		if not stops.is_empty():
			dest_txt = str(stops[mini(1, stops.size() - 1)]["name"]).split("·")[0].strip_edges()

		var c_spawn: Curve3D = compiled["curve"]
		for bi in range(fleet_n):
			var binfo := BusBuilder.build_bus(spec, badge, dest_txt, ln["color"] as Color)
			add_child(binfo["root"] as Node3D)

			# Spread buses evenly around route AND stagger by line_id so shared hubs NEVER overlap!
			var line_stagger := float((lid - 1) % 6) * 95.0
			var init_s := fposmod(line_stagger + float(bi) * (route_len / float(fleet_n)) + 28.0, route_len)
			if bi == 0 and lid == 1 and not stops.is_empty():
				init_s = fposmod(float(stops[0]["offset"]) - 28.0, route_len)
			for _try in range(32):
				var p_cand := c_spawn.sample_baked(init_s)
				var clear := true
				for existing_b: Dictionary in buses:
					var ex_sec: Node3D = (existing_b["bus_info"]["sections"] as Array)[0]
					if is_instance_valid(ex_sec) and ex_sec.global_position.distance_squared_to(p_cand) < 28.0 * 28.0:
						clear = false
						break
				if clear:
					break
				init_s = fposmod(init_s + 32.0, route_len)

			var seed_dests: Array = []
			if stops.size() >= 2:
				var tgt_sid := int(stops[(bi + 1) % stops.size()]["station_id"])
				for _p in range(5 + (bi % 4) * 3):
					seed_dests.append(tgt_sid)
			BusBuilder.update_onboard_passengers(binfo, seed_dests.size(), cap)

			var spec_top_kmh := maxi(AI_MIN_MAX_KMH, int(spec.get("max_speed_kmh", 70)))
			var pref_d: Dictionary = _bus_ai_prefs.get("%d:%d" % [lid, bi], {})
			var line_def := clampi(int(line_ai_styles.get(lid, AIStyle.NORMAL)), 0, 2)
			var init_style := clampi(int(pref_d.get("ai_style", line_def)), 0, 2)
			var init_max := clampi(int(pref_d.get("ai_max_kmh", spec_top_kmh)), AI_MIN_MAX_KMH, spec_top_kmh)

			var b_dict := {
				"line_id": lid,
				"line_name": str(ln["name"]),
				"badge": badge,
				"express": bool(ln.get("express", false)),
				"line_color": ln["color"],
				"spec": spec,
				"bus_info": binfo,
				"curve": compiled["curve"],
				"route_len": route_len,
				"is_loop": true,
				"stops": stops,
				"speed_limits_kmh": compiled["speed_limits_kmh"],
				"curve_signs": compiled["curve_signs"],
				"edge_ids": compiled.get("edge_ids", []),
				"s": init_s,
				"speed_mps": 0.0,
				"accel_mps2": 0.0,
				"gear": 1,
				"notch": NOTCH_NEUTRAL,
				"free_mode": false,
				"free_pos": Vector2.ZERO,
				"free_heading": 0.0,
				"free_trailer_heading": 0.0,
				"doors_target_open": false,
				"door_ratio": 0.0,
				"kneel_ratio": 0.0,
				"dwell_timer": 0.0,
				"depart_cooldown": 0.0,
				"at_station_id": -1,
				"capacity": cap,
				"pax_dests": seed_dests,
				"pax_xfer_accum": 0.0,
				"steer_rad": 0.0,
				"body_roll_rad": 0.0,
				"turn_signal": 0,
				"st_dist_m": 0.0,
				"st_boarded": 0,
				"st_alighted": 0,
				"st_stops": 0,
				"ai_style": init_style,
				"ai_max_kmh": init_max,
				"ai_max_custom": bool(pref_d.get("ai_max_custom", false)),
				"next_stop_name": dest_txt,
				"next_stop_dist": 0.0,
				"next_stop_id": int(stops[0]["station_id"]) if not stops.is_empty() else -1,
				"target_stop_idx": 0,
				"serviced_target_stop": false,
				"gps_rerouting": false,
				"gps_path": [],
				"gps_reroute_timer": 0.0,
				"collision_hit": "",
				"collision_cooldown": 0.0,
				"speed_limit_kmh": 45,
				"turn_hint": 0, # -1 left, 0 straight, +1 right, 2 U-turn
				"turn_hint_dist": 0.0,
				"signal_state": "GO",
				"dock_status": "", # "" | "approach" | "aligned" | "docked"
				"dock_lat_err_m": 0.0,
				"rear_door_state": "closed", # "closed" | "alighting" | "boarding" | "ready"
				"stop_alighted_cnt": 0,
				"stop_boarded_cnt": 0,
				"stop_waiting_cnt": 0,
			}
			buses.append(b_dict)
			_position_bus_3d_curve(b_dict, 0.016)

	apply_night_lights(night_factor)


func apply_night_lights(night_factor: float) -> void:
	var nf := clampf(night_factor, 0.0, 1.0)
	for b: Dictionary in buses:
		var binfo: Dictionary = b["bus_info"]
		var hs: SpotLight3D = binfo.get("head_spot")
		if is_instance_valid(hs):
			hs.light_energy = lerpf(0.25, 3.6, nf)
		for il: OmniLight3D in binfo.get("interior_lights", []):
			if is_instance_valid(il):
				il.light_energy = lerpf(0.18, 1.25, nf)


func toggle_manual_doors(sound: SoundSynth = null) -> bool:
	var b := get_active_bus()
	if b.is_empty():
		return false
	if absf(float(b["speed_mps"])) > 1.5:
		return false
	b["doors_target_open"] = not bool(b["doors_target_open"])
	if bool(b["doors_target_open"]):
		b["speed_mps"] = 0.0
		b["stop_alighted_cnt"] = 0
		b["stop_boarded_cnt"] = 0
		if sound != null:
			sound.play_air_brake_hiss()
			sound.play_door_chime()
	else:
		if sound != null:
			sound.play_door_chime()
	return true


func step_all_buses(
	dt: float,
	graph: NetworkGraph,
	pax_sim: PassengerSim,
	traffic_sim: TrafficSim,
	sound: SoundSynth,
	cam_pos: Vector3 = Vector3.ZERO
) -> Dictionary:
	var dts := clampf(dt, 0.001, 0.12)
	_anim_time += dts
	_step_frame += 1
	operating_seconds += dts

	var blink_on := fmod(_anim_time, 0.72) < 0.38

	for i in range(buses.size()):
		var b: Dictionary = buses[i]
		var is_player := (manual_drive and i == active_bus_idx)
		if is_player:
			if not bool(b.get("free_mode", false)):
				_enter_free_drive_on_bus(b)
			_step_free_manual_bus(i, b, dts, graph, pax_sim, traffic_sim, sound, blink_on)
		else:
			if bool(b.get("free_mode", false)):
				_exit_free_drive_on_bus(b)
			_step_ai_bus(i, b, dts, graph, pax_sim, traffic_sim, sound if i == active_bus_idx else null, blink_on, cam_pos)

	if sound != null and not buses.is_empty():
		var ab := get_active_bus()
		var spec: Dictionary = ab["spec"]
		sound.is_electric = bool(spec.get("electric", false))
		sound.speed_mps = absf(float(ab["speed_mps"]))
		sound.traction_effort = clampf(float(ab["accel_mps2"]) / 1.6, -1.0, 1.0)
		sound.advance_distance(absf(float(ab["speed_mps"])) * dts)

	return {}


# =========================================================================
# 2D-BUS-GAME STYLE FREE-STEERING MANUAL BUS PHYSICS (WITH ARTICULATION!)
# =========================================================================

func _step_free_manual_bus(
	idx: int,
	b: Dictionary,
	dt: float,
	graph: NetworkGraph,
	pax_sim: PassengerSim,
	traffic_sim: TrafficSim,
	sound: SoundSynth,
	blink_on: bool
) -> void:
	var binfo: Dictionary = b["bus_info"]
	var spec: Dictionary = b["spec"]
	var curve: Curve3D = b["curve"]
	var rlen: float = float(b["route_len"])
	var stops: Array = b["stops"]
	var is_artic := (int(binfo.get("sections_count", 1)) >= 2)
	var front_len := float(binfo["front_len"])
	var rear_len := float(binfo["rear_len"])

	var max_accel := float(spec.get("accel", 1.35)) * 1.45 # Responsive player pedal feel
	var max_decel := float(spec.get("decel", 2.40)) * 2.25
	var top_mps := float(spec.get("max_speed_kmh", 75)) / 3.6
	var rev_mps := 18.0 / 3.6

	var throttle := clampf(player_throttle, 0.0, 1.0)
	var brake := clampf(player_brake, 0.0, 1.0)
	var steer_cmd := clampf(player_steer, -1.0, 1.0) # +1 = Left, -1 = Right
	var handbrake := player_handbrake

	var spd := float(b["speed_mps"])
	var gear := int(b.get("gear", 1))
	var doors_open := bool(b["doors_target_open"])

	# 1. Physical Door Interlock (exact 2d-bus-game rule: cannot move while doors open!)
	var braking_light := false
	var prev_spd := spd
	if doors_open or float(b["door_ratio"]) > 0.08:
		spd = move_toward(spd, 0.0, max_decel * 1.8 * dt)
		braking_light = true
		throttle = 0.0
	else:
		# 2. Smooth Steering with Auto-Centering (exact 2d-bus-game feel!)
		var max_steer := 0.56 if is_artic else 0.68 # ~32 deg articulated / ~39 deg standard
		var spd_damp := clampf(1.0 - (absf(spd) / 24.0) * 0.42, 0.50, 1.0)
		var target_steer := steer_cmd * max_steer * spd_damp
		var cur_steer := float(b["steer_rad"])
		if absf(steer_cmd) > 0.01:
			cur_steer = move_toward(cur_steer, target_steer, 2.45 * dt)
		else:
			cur_steer = move_toward(cur_steer, 0.0, 3.35 * dt)
		b["steer_rad"] = cur_steer

		# 3. Separated Handbrake, Foot Brake (strictly stops, NEVER reverses), and Accelerator Throttle
		if handbrake:
			braking_light = true
			spd = move_toward(spd, 0.0, max_decel * 2.2 * dt)
		else:
			if brake > 0.01:
				braking_light = true
				spd = move_toward(spd, 0.0, max_decel * brake * dt)
			elif throttle > 0.01:
				if gear > 0:
					spd = minf(top_mps, spd + max_accel * throttle * dt)
				elif gear < 0:
					spd = maxf(-rev_mps, spd - max_accel * 0.72 * throttle * dt)
			else:
				# Gentle natural rolling drag
				spd = move_toward(spd, 0.0, (0.45 + absf(spd) * 0.03) * dt)

	# 4. Integrate Ackermann Bicycle Model, Solid Building/Stop Collision & Articulated Trailer!
	var old_pos: Vector2 = b["free_pos"]
	var old_hdg: float = float(b["free_heading"])
	var old_tail_hdg: float = float(b["free_trailer_heading"])
	var wheelbase := 5.6 if is_artic else 6.4
	var bus_w := float(spec.get("width", 2.55))
	var cur_st := float(b["steer_rad"])
	var yaw_rate := (spd / wheelbase) * tan(cur_st)
	var new_hdg := wrapf(old_hdg + yaw_rate * dt, -PI, PI)
	var fwd2 := Vector2(-sin(new_hdg), -cos(new_hdg))
	var new_pos := old_pos + fwd2 * (spd * dt)

	b["collision_cooldown"] = maxf(0.0, float(b.get("collision_cooldown", 0.0)) - dt)
	b["collision_hit"] = ""

	# Gather nearby traffic cars & other buses for solid vehicle-to-vehicle collision!
	var veh_obbs := _collect_nearby_vehicle_obbs(idx, new_pos, traffic_sim)

	# 4a. Solid collision against ALL buildings, bus stops, roadside poles & vehicles (front hull)
	var col_f := graph.resolve_bus_hull_collision(new_pos, new_hdg, front_len, bus_w, veh_obbs)
	if bool(col_f["hit"]):
		var nrm: Vector2 = col_f["normal"]
		new_pos = col_f["pos"]
		var vel_v := fwd2 * spd
		var vn := vel_v.dot(nrm)
		if vn < 0.0:
			var head_on := absf(fwd2.dot(nrm))
			if head_on > 0.62:
				spd = 0.0
			else:
				spd *= 0.45
			braking_light = true
			if absf(vn) > 2.0 and float(b["collision_cooldown"]) <= 0.0:
				b["collision_hit"] = str(col_f["hit_kind"])
				b["collision_cooldown"] = 1.6
				if sound != null:
					sound.play_air_brake_hiss()

	if is_artic:
		var art_res := _integrate_articulated_trailer(
			old_pos, new_pos, old_hdg, new_hdg,
			old_tail_hdg, front_len, rear_len
		)
		if bool(art_res["rejected"]):
			# Reached 60-degree articulation stop while reversing -> prevent self-fold!
			new_pos = old_pos
			new_hdg = old_hdg
			spd = 0.0
			braking_light = true
		else:
			var cand_tail := float(art_res["tail_heading"])
			# 4b. Solid collision check for articulated rear trailer hull too!
			var hitch_c := new_pos - Vector2(-sin(new_hdg), -cos(new_hdg)) * (front_len * 0.5 + HITCH_HALF_GAP)
			var rear_c := hitch_c - Vector2(-sin(cand_tail), -cos(cand_tail)) * (rear_len * 0.5 + HITCH_HALF_GAP)
			var col_r := graph.resolve_bus_hull_collision(rear_c, cand_tail, rear_len, bus_w, veh_obbs)
			if bool(col_r["hit"]):
				var r_push: Vector2 = (col_r["pos"] as Vector2) - rear_c
				var try_pos := new_pos + r_push
				var recheck_f := graph.resolve_bus_hull_collision(try_pos, new_hdg, front_len, bus_w, veh_obbs)
				if bool(recheck_f["hit"]):
					# Tight pinch: revert step so neither section clips into buildings, poles, stops or cars
					new_pos = old_pos
					new_hdg = old_hdg
					cand_tail = old_tail_hdg
					spd = 0.0
				else:
					new_pos = try_pos
					spd *= 0.45
				braking_light = true
				if float(b["collision_cooldown"]) <= 0.0:
					b["collision_hit"] = str(col_r["hit_kind"])
					b["collision_cooldown"] = 1.6
					if sound != null:
						sound.play_air_brake_hiss()
			b["free_trailer_heading"] = cand_tail

	fwd2 = Vector2(-sin(new_hdg), -cos(new_hdg))
	b["free_pos"] = new_pos
	b["free_heading"] = new_hdg
	b["speed_mps"] = spd
	b["accel_mps2"] = (spd - prev_spd) / dt
	var ds_abs := absf(spd * dt)
	b["st_dist_m"] = float(b["st_dist_m"]) + ds_abs
	var lid := int(b["line_id"])
	line_dist_m[lid] = float(line_dist_m.get(lid, 0.0)) + ds_abs

	# Project current free position onto route curve for GPS Navigation, Speed Limit & Next Stop!
	var y_now := Terrain.surface(new_pos.x, new_pos.y) if Terrain.active else 0.0
	var s_proj := curve.get_closest_offset(Vector3(new_pos.x, y_now, new_pos.y))
	b["s"] = fposmod(s_proj + front_len * 0.5, rlen)

	_update_nav_and_docking_telemetry(b, dt, graph, pax_sim, new_pos, fwd2, traffic_sim)

	# Auto turn signal indicator when steering sharply or docking at stop
	var turn_sig := 0
	if str(b["dock_status"]) in ["approach", "aligned", "docked"]:
		turn_sig = 1
	elif cur_st > 0.14:
		turn_sig = -1 # Left turn
	elif cur_st < -0.14:
		turn_sig = 1 # Right turn
	b["turn_signal"] = turn_sig

	# 5. Doors, Kneeling, Ramp & Live Passenger Boarding/Alighting at Bus Stop!
	var d_target := 1.0 if doors_open else 0.0
	var d_cur := move_toward(float(b["door_ratio"]), d_target, dt * 1.55)
	b["door_ratio"] = d_cur
	b["kneel_ratio"] = move_toward(float(b["kneel_ratio"]), d_target, dt * 1.25)
	BusBuilder.update_doors(binfo, d_cur)
	BusBuilder.update_lights_and_signals(binfo, braking_light or absf(spd) < 0.15, turn_sig, blink_on)

	_service_passengers_at_stop(b, dt, pax_sim, d_cur, absf(spd))

	# 6. Animate Wheels, Steering Wheel, Foot Pedals, Gauges & 3D Transform on Real Terrain!
	BusBuilder.update_wheels_and_steering(binfo, spd, cur_st, dt)
	_update_cab_controls_visual(b, spd, throttle, brake, blink_on)
	_position_bus_3d_free(b)

	BusBuilder.set_onboard_passengers_culled(binfo, false, (b["pax_dests"] as Array).size(), int(b["capacity"]))
	BusBuilder.animate_onboard_passengers(binfo, _anim_time, absf(spd), float(b["accel_mps2"]), dt)


# Exact no-sideslip articulated trailer kinematics (substepped, exact kingpin-to-rear-axle wheelbase!)
static func _integrate_articulated_trailer(
	old_pos: Vector2,
	new_pos: Vector2,
	old_hdg: float,
	new_hdg: float,
	tail_hdg: float,
	front_len: float,
	rear_len: float
) -> Dictionary:
	var hitch_off := front_len * 0.5 + HITCH_HALF_GAP
	# Exact physical distance from kingpin pivot to rear trailer fixed axle (zero lateral tire scrub!)
	var rear_axle_from_center := maxf(0.8, rear_len * 0.5 - 2.55)
	var trailer_axle_l := (rear_len * 0.5 + HITCH_HALF_GAP) + rear_axle_from_center
	var substeps := 8
	var cur_tail := tail_hdg
	var prev_h := old_pos - Vector2(-sin(old_hdg), -cos(old_hdg)) * hitch_off
	for k in range(1, substeps + 1):
		var frac := float(k) / float(substeps)
		var p_i := old_pos.lerp(new_pos, frac)
		var h_i := lerp_angle(old_hdg, new_hdg, frac)
		var cur_h := p_i - Vector2(-sin(h_i), -cos(h_i)) * hitch_off
		var dh := cur_h - prev_h
		prev_h = cur_h
		var t_fwd := Vector2(-sin(cur_tail), -cos(cur_tail))
		var t_right := Vector2(cos(cur_tail), -sin(cur_tail))
		var lat_disp := dh.dot(t_right)
		# No-sideslip constraint: rear axle moves strictly along trailer longitudinal axis!
		cur_tail = wrapf(cur_tail - lat_disp / trailer_axle_l, -PI, PI)
		var fold := wrapf(h_i - cur_tail, -PI, PI)
		if absf(fold) > MAX_ARTIC_RAD:
			# Only reject movement if reversing into jackknife stop; forward driving clamps gently!
			if dh.dot(t_fwd) < -0.002:
				return {"tail_heading": tail_hdg, "rejected": true}
			cur_tail = wrapf(h_i - clampf(fold, -MAX_ARTIC_RAD, MAX_ARTIC_RAD), -PI, PI)
	return {"tail_heading": cur_tail, "rejected": false}


func _position_bus_3d_free(b: Dictionary) -> void:
	var binfo: Dictionary = b["bus_info"]
	var secs: Array = binfo["sections"]
	var gws: Array = binfo["gangways"]
	var front_len := float(binfo["front_len"])
	var rear_len := float(binfo["rear_len"])
	var kneel_r := float(b.get("kneel_ratio", 0.0))

	var fp: Vector2 = b["free_pos"]
	var fh: float = float(b["free_heading"])
	var tf_f := _sample_terrain_bus_transform(fp, fh, front_len, kneel_r)
	(secs[0] as Node3D).transform = tf_f

	if secs.size() >= 2:
		var th: float = float(b["free_trailer_heading"])
		var fwd_f := Vector2(-sin(fh), -cos(fh))
		var fwd_t := Vector2(-sin(th), -cos(th))
		var hitch := fp - fwd_f * (front_len * 0.5 + HITCH_HALF_GAP)
		var rear_center := hitch - fwd_t * (rear_len * 0.5 + HITCH_HALF_GAP)
		var tf_r := _sample_terrain_bus_transform(rear_center, th, rear_len, kneel_r)
		(secs[1] as Node3D).transform = tf_r
		BusBuilder.update_articulation_bellows(binfo, tf_f, tf_r)


static func _sample_terrain_bus_transform(center_xz: Vector2, yaw: float, length: float, kneel_r: float) -> Transform3D:
	var fwd2 := Vector2(-sin(yaw), -cos(yaw))
	var rt2 := Vector2(cos(yaw), -sin(yaw))
	var hl := length * 0.40
	var hw := 1.25
	var yc := Terrain.surface(center_xz.x, center_xz.y) if Terrain.active else 0.0
	var yf := Terrain.surface(center_xz.x + fwd2.x * hl, center_xz.y + fwd2.y * hl) if Terrain.active else 0.0
	var yb := Terrain.surface(center_xz.x - fwd2.x * hl, center_xz.y - fwd2.y * hl) if Terrain.active else 0.0
	var yl := Terrain.surface(center_xz.x - rt2.x * hw, center_xz.y - rt2.y * hw) if Terrain.active else 0.0
	var yr := Terrain.surface(center_xz.x + rt2.x * hw, center_xz.y + rt2.y * hw) if Terrain.active else 0.0

	var fwd3 := Vector3(fwd2.x * (hl * 2.0), yf - yb, fwd2.y * (hl * 2.0)).normalized()
	var rt3 := Vector3(rt2.x * (hw * 2.0), yr - yl, rt2.y * (hw * 2.0)).normalized()
	var up3 := rt3.cross(fwd3).normalized()
	rt3 = fwd3.cross(up3).normalized()
	var bas := Basis(rt3, up3, -fwd3) * Basis(Vector3.FORWARD, deg_to_rad(-1.9 * kneel_r))
	return Transform3D(bas, Vector3(center_xz.x, yc - 0.065 * kneel_r, center_xz.y))


# =========================================================================
# AI AUTOPILOT BUS STEPPING (SMOOTH ROUTE-FOLLOWING + TELEMETRY)
# =========================================================================

func _step_ai_bus(
	idx: int,
	b: Dictionary,
	dt: float,
	graph: NetworkGraph,
	pax_sim: PassengerSim,
	traffic_sim: TrafficSim,
	sound: SoundSynth,
	blink_on: bool,
	cam_pos: Vector3
) -> void:
	var binfo: Dictionary = b["bus_info"]
	var spec: Dictionary = b["spec"]
	var curve: Curve3D = b["curve"]
	var rlen: float = float(b["route_len"])
	var stops: Array = b["stops"]
	var s_now: float = float(b["s"])
	var spd: float = float(b["speed_mps"])
	var max_accel: float = float(spec.get("accel", 1.32))
	var max_decel: float = float(spec.get("decel", 2.35))
	var top_kmh: float = float(b.get("ai_max_kmh", bus_spec_max_kmh(b)))
	var ai_style: int = int(b.get("ai_style", AIStyle.NORMAL))

	if float(b["depart_cooldown"]) > 0.0:
		b["depart_cooldown"] = maxf(0.0, float(b["depart_cooldown"]) - dt)

	var next_stop := _find_next_stop(stops, s_now, rlen)
	var stop_dist := float(next_stop.get("dist", 999.0))
	var stop_sid := int(next_stop.get("station_id", -1))
	b["next_stop_name"] = str(next_stop.get("name", ""))
	b["next_stop_dist"] = stop_dist
	b["next_stop_id"] = stop_sid

	var lim_arr: PackedFloat32Array = b["speed_limits_kmh"]
	var curv_arr: PackedFloat32Array = b["curve_signs"]
	var n_lim := maxi(1, lim_arr.size())
	var sample_i := clampi(int(s_now / NetworkGraph.ROUTE_SAMPLE_STEP_M) % n_lim, 0, n_lim - 1)
	var look_i := clampi(int(fposmod(s_now + 16.0, rlen) / NetworkGraph.ROUTE_SAMPLE_STEP_M) % n_lim, 0, n_lim - 1)
	var look_far := clampi(int(fposmod(s_now + 36.0, rlen) / NetworkGraph.ROUTE_SAMPLE_STEP_M) % n_lim, 0, n_lim - 1)
	# Look 36m ahead so articulated buses decelerate smoothly BEFORE entering 90-deg turns!
	var curv_lim_kmh := minf(lim_arr[sample_i], minf(lim_arr[look_i], lim_arr[look_far] + 4.0))
	var curv_val := curv_arr[sample_i]
	var curv_ahead := curv_arr[look_i]
	b["speed_limit_kmh"] = int(round(curv_lim_kmh))
	b["turn_hint"] = (1 if curv_ahead > 0.25 else (-1 if curv_ahead < -0.25 else 0))
	b["turn_hint_dist"] = 18.0 if int(b["turn_hint"]) != 0 else 0.0

	var turn_sig := 0
	if stop_dist < 28.0 and stop_dist > 1.0:
		turn_sig = 1
	elif absf(curv_ahead) > 0.28:
		turn_sig = 1 if curv_ahead > 0.0 else -1
	b["turn_signal"] = turn_sig

	var tf_now := BusLaneBuilder.sample_track_frame(curve, s_now, rlen, true)
	var pos_now := tf_now.origin
	var fwd_now := (-tf_now.basis.z).normalized()
	var sig_stop_dist := 999.0
	b["signal_state"] = "GO"
	if traffic_sim != null:
		var use_tsp := graph.is_line_signal_priority(int(b["line_id"]))
		var sig_res := traffic_sim.query_bus_signal_ahead(pos_now, fwd_now, 44.0, use_tsp)
		if bool(sig_res.get("must_stop", false)):
			sig_stop_dist = maxf(0.0, float(sig_res.get("dist", 999.0)) - 9.5)
			b["signal_state"] = "STOP"

	var lead_gap := _distance_to_vehicle_ahead(idx, pos_now, fwd_now, traffic_sim)

	var desired_accel := 0.0
	var braking_light := false
	var at_stop := (stop_sid > 0 and stop_dist <= 3.6 and float(b["depart_cooldown"]) <= 0.0)
	var style_spd_mul := 0.80 if ai_style == AIStyle.SLOW else (1.16 if ai_style == AIStyle.FURIOUS else 1.0)
	var style_acc_mul := 0.72 if ai_style == AIStyle.SLOW else (1.35 if ai_style == AIStyle.FURIOUS else 1.0)
	var target_mps := minf(top_kmh, curv_lim_kmh * style_spd_mul) / 3.6

	if at_stop and spd <= 0.35:
		b["dock_status"] = "docked"
		if int(b["at_station_id"]) != stop_sid:
			b["at_station_id"] = stop_sid
			b["doors_target_open"] = true
			b["stop_alighted_cnt"] = 0
			b["stop_boarded_cnt"] = 0
			b["dwell_timer"] = 4.2 if ai_style == AIStyle.SLOW else (2.4 if ai_style == AIStyle.FURIOUS else 3.2)
			b["st_stops"] = int(b["st_stops"]) + 1
			if sound != null:
				sound.play_air_brake_hiss()
				sound.play_door_chime()
			if stops.size() >= 2:
				var next_after := _find_next_stop(stops, fposmod(s_now + 8.0, rlen), rlen)
				var d_txt := str(next_after.get("name", "SEATTLE")).split("·")[0].strip_edges()
				BusBuilder.set_headsign(binfo, str(b["badge"]), d_txt, b["line_color"] as Color)

		b["dwell_timer"] = maxf(0.0, float(b["dwell_timer"]) - dt)
		var still_waiting := false
		if pax_sim != null and float(b["door_ratio"]) > 0.85:
			var q_len := pax_sim.get_waiting_count_for_line(stop_sid, int(b["line_id"]))
			var cap := int(b["capacity"])
			var onboard := (b["pax_dests"] as Array).size()
			if q_len > 0 and onboard < cap and float(b["dwell_timer"]) < 0.3:
				b["dwell_timer"] = 0.65
				still_waiting = true
		if float(b["dwell_timer"]) <= 0.0 and not still_waiting:
			b["doors_target_open"] = false
			if float(b["door_ratio"]) <= 0.05:
				b["at_station_id"] = -1
				b["depart_cooldown"] = 4.5
		desired_accel = -max_decel
		braking_light = true
	else:
		b["doors_target_open"] = false
		b["at_station_id"] = -1
		b["dock_status"] = "approach" if (stop_dist < 28.0 and stop_sid > 0) else ""
		var stop_target_d := stop_dist if (float(b["depart_cooldown"]) <= 0.0 and stop_sid > 0) else 999.0
		var min_obst := minf(stop_target_d, minf(sig_stop_dist, lead_gap))
		if min_obst < 65.0:
			var safe_v := sqrt(maxf(0.0, 2.0 * (max_decel * 0.58) * maxf(0.0, min_obst - 1.5)))
			target_mps = minf(target_mps, safe_v)
		if min_obst < 3.0:
			target_mps = 0.0
		var dv := target_mps - spd
		if dv > 0.15:
			desired_accel = minf(max_accel * style_acc_mul, dv * 1.4)
		elif dv < -0.15:
			desired_accel = maxf(-max_decel * style_acc_mul, dv * 1.8)
			braking_light = true
		else:
			desired_accel = 0.0

	var new_spd := clampf(spd + desired_accel * dt, 0.0, (top_kmh + 6.0) / 3.6)
	if new_spd < 0.04 and desired_accel <= 0.0:
		new_spd = 0.0
	var ds := new_spd * dt
	b["accel_mps2"] = (new_spd - spd) / dt
	b["speed_mps"] = new_spd
	b["s"] = fposmod(s_now + ds, rlen)
	b["st_dist_m"] = float(b["st_dist_m"]) + ds
	var lid := int(b["line_id"])
	line_dist_m[lid] = float(line_dist_m.get(lid, 0.0)) + ds

	var d_target := 1.0 if bool(b["doors_target_open"]) else 0.0
	var d_cur := move_toward(float(b["door_ratio"]), d_target, dt * 1.45)
	b["door_ratio"] = d_cur
	b["kneel_ratio"] = move_toward(float(b["kneel_ratio"]), d_target, dt * 1.2)
	BusBuilder.update_doors(binfo, d_cur)
	BusBuilder.update_lights_and_signals(binfo, braking_light or new_spd < 0.2, turn_sig, blink_on)

	_service_passengers_at_stop(b, dt, pax_sim, d_cur, new_spd)

	_position_bus_3d_curve(b, dt)
	var target_steer := float(b.get("ai_steer_vis", clampf(-curv_val * 0.55, -0.48, 0.48)))
	b["steer_rad"] = lerpf(float(b["steer_rad"]), target_steer, clampf(dt * 7.5, 0.0, 1.0))
	BusBuilder.update_wheels_and_steering(binfo, new_spd, float(b["steer_rad"]), dt)
	_update_cab_controls_visual(b, new_spd, maxf(0.0, desired_accel / max_accel), 1.0 if braking_light else 0.0, blink_on)

	var sec0: Node3D = (binfo["sections"] as Array)[0]
	var dist_cam := cam_pos.distance_to(sec0.global_position) if cam_pos.length_squared() > 0.1 else 0.0
	var cull_pax := (dist_cam > 95.0 and idx != active_bus_idx)
	BusBuilder.set_onboard_passengers_culled(binfo, cull_pax, (b["pax_dests"] as Array).size(), int(b["capacity"]))
	if not cull_pax:
		BusBuilder.animate_onboard_passengers(binfo, _anim_time, new_spd, float(b["accel_mps2"]), dt)


func _update_nav_and_docking_telemetry(
	b: Dictionary,
	dt: float,
	graph: NetworkGraph,
	pax_sim: PassengerSim,
	pos2: Vector2,
	fwd2: Vector2,
	traffic_sim: TrafficSim
) -> void:
	var curve: Curve3D = b["curve"]
	var rlen := float(b["route_len"])
	var s_now := float(b["s"])
	var stops: Array = b["stops"]
	var lim_arr: PackedFloat32Array = b["speed_limits_kmh"]
	var curv_arr: PackedFloat32Array = b["curve_signs"]

	var pos3 := Vector3(pos2.x, Terrain.surface(pos2.x, pos2.y) if Terrain.active else 0.0, pos2.y)
	var fwd3 := Vector3(fwd2.x, 0.0, fwd2.y)

	# Check traffic signal ahead in free-drive too
	b["signal_state"] = "GO"
	if traffic_sim != null:
		var use_tsp := graph.is_line_signal_priority(int(b["line_id"]))
		var sr := traffic_sim.query_bus_signal_ahead(pos3, fwd3, 42.0, use_tsp)
		if bool(sr.get("must_stop", false)):
			b["signal_state"] = "STOP"

	# 1. Maintain persistent Target Next Stop (NEVER drops or jumps randomly when off-route!)
	var target_sid := -1
	var target_name := ""
	var target_s := s_now
	var tgt_phys_d := 999.0
	if not stops.is_empty():
		var t_idx := clampi(int(b.get("target_stop_idx", 0)), 0, stops.size() - 1)
		var tgt_st: Dictionary = stops[t_idx]
		target_sid = int(tgt_st["station_id"])
		target_name = str(tgt_st["name"])
		target_s = float(tgt_st["offset"])
		if graph.stations.has(target_sid):
			var tsp3: Vector3 = graph.stations[target_sid]["pos"]
			tgt_phys_d = pos2.distance_to(Vector2(tsp3.x, tsp3.z))

		# Mark target stop serviced once doors open near it, and advance to next stop once doors close!
		if tgt_phys_d < 24.0 and (bool(b["doors_target_open"]) or float(b["door_ratio"]) > 0.45):
			b["serviced_target_stop"] = true
		elif bool(b.get("serviced_target_stop", false)) and not bool(b["doors_target_open"]) and float(b["door_ratio"]) < 0.12:
			t_idx = (t_idx + 1) % stops.size()
			b["target_stop_idx"] = t_idx
			b["serviced_target_stop"] = false
			b["gps_reroute_timer"] = 0.0
			b["st_stops"] = int(b["st_stops"]) + 1
			tgt_st = stops[t_idx]
			target_sid = int(tgt_st["station_id"])
			target_name = str(tgt_st["name"])
			target_s = float(tgt_st["offset"])
			if graph.stations.has(target_sid):
				var tsp3_n: Vector3 = graph.stations[target_sid]["pos"]
				tgt_phys_d = pos2.distance_to(Vector2(tsp3_n.x, tsp3_n.z))
			var d_txt := target_name.split("·")[0].strip_edges()
			BusBuilder.set_headsign(b["bus_info"], str(b["badge"]), d_txt, b["line_color"] as Color)

	# 2. Detect Off-Route condition (lateral deviation > 14m OR wrong heading OR detached from route loop)
	var closest_p3 := curve.get_closest_point(pos3)
	var off_dist := pos2.distance_to(Vector2(closest_p3.x, closest_p3.z))
	var tf_c := BusLaneBuilder.sample_track_frame(curve, s_now, rlen, true)
	var c_fwd2 := Vector2(-tf_c.basis.z.x, -tf_c.basis.z.z).normalized()
	var align_dot := fwd2.dot(c_fwd2)
	var curve_dist_to_tgt := fposmod(target_s - s_now, rlen)
	var is_off_route := (
		off_dist > 14.0
		or (align_dot < 0.25 and tgt_phys_d > 22.0)
		or (curve_dist_to_tgt > tgt_phys_d * 2.1 + 160.0 and tgt_phys_d > 25.0)
	)

	var road_lim := graph.road_speed_limit_at(pos2)
	if is_off_route and target_sid > 0:
		var was_rr := bool(b.get("gps_rerouting", false))
		b["gps_rerouting"] = true
		b["gps_reroute_timer"] = float(b.get("gps_reroute_timer", 0.0)) - dt
		var cur_path: Array = b.get("gps_path", [])
		if not was_rr or float(b["gps_reroute_timer"]) <= 0.0 or cur_path.size() < 2:
			b["gps_reroute_timer"] = 0.40
			var is_art_rr := (int((b["bus_info"] as Dictionary).get("sections_count", 1)) >= 2)
			var rr := graph.compute_live_reroute(pos2, fwd2, target_sid, is_art_rr)
			if not rr.is_empty():
				b["gps_path"] = rr["pts"]
				b["next_stop_dist"] = float(rr["dist_m"])
				b["turn_hint"] = int(rr["turn_hint"])
				b["turn_hint_dist"] = float(rr["turn_dist_m"])
				b["speed_limit_kmh"] = int(rr["road_limit_kmh"])
		else:
			# Smoothly anchor start of live GPS path to bus position between periodic Dijkstra updates
			cur_path[0] = pos2
			var dyn_d := 0.0
			for pi in range(cur_path.size() - 1):
				dyn_d += (cur_path[pi] as Vector2).distance_to(cur_path[pi + 1] as Vector2)
			b["next_stop_dist"] = dyn_d
			b["speed_limit_kmh"] = mini(road_lim, 25) if (int(b["turn_hint"]) == 2 or dyn_d < 26.0) else road_lim
	else:
		b["gps_rerouting"] = false
		b["gps_path"] = []
		b["gps_reroute_timer"] = 0.0
		var si := clampi(int(s_now / NetworkGraph.ROUTE_SAMPLE_STEP_M) % maxi(1, lim_arr.size()), 0, lim_arr.size() - 1)
		var li := clampi(int(fposmod(s_now + 22.0, rlen) / NetworkGraph.ROUTE_SAMPLE_STEP_M) % maxi(1, lim_arr.size()), 0, lim_arr.size() - 1)
		var curv_lim := int(round(minf(lim_arr[si], lim_arr[li])))
		b["speed_limit_kmh"] = mini(road_lim, curv_lim)
		var ca := curv_arr[li]
		b["turn_hint"] = (1 if ca > 0.22 else (-1 if ca < -0.22 else 0))
		b["turn_hint_dist"] = 22.0 if int(b["turn_hint"]) != 0 else 0.0
		b["next_stop_dist"] = curve_dist_to_tgt

	# 3. Physical curbside docking alignment check (prioritize target stop, also allow docking at any stop on route!)
	var phys_sid := target_sid
	var phys_d := tgt_phys_d
	var phys_lat := 99.0
	for st_i: Dictionary in stops:
		var sid_k := int(st_i["station_id"])
		if not graph.stations.has(sid_k):
			continue
		var st_d: Dictionary = graph.stations[sid_k]
		var sp3: Vector3 = st_d["pos"]
		var d2 := pos2.distance_to(Vector2(sp3.x, sp3.z))
		if d2 < phys_d or sid_k == target_sid:
			if d2 < phys_d:
				phys_d = d2
				phys_sid = sid_k
			if sid_k == phys_sid:
				var sf3: Vector3 = st_d["fwd"]
				var sf2 := Vector2(sf3.x, sf3.z).normalized()
				var sr2 := Vector2(-sf2.y, sf2.x)
				phys_lat = absf((pos2 - Vector2(sp3.x, sp3.z)).dot(sr2))

	if phys_d < 22.0 and phys_sid > 0:
		b["next_stop_id"] = phys_sid
		b["next_stop_name"] = str(graph.stations[phys_sid]["name"])
		b["next_stop_dist"] = phys_d
		b["dock_lat_err_m"] = phys_lat
		if bool(b["doors_target_open"]) or float(b["door_ratio"]) > 0.1:
			b["dock_status"] = "docked"
			b["at_station_id"] = phys_sid
		elif phys_d < 13.5 and absf(float(b["speed_mps"])) < 1.2:
			b["dock_status"] = "aligned"
			b["at_station_id"] = phys_sid
		else:
			b["dock_status"] = "approach"
			b["at_station_id"] = -1
	else:
		b["next_stop_id"] = target_sid
		b["next_stop_name"] = target_name
		b["dock_lat_err_m"] = 0.0
		b["dock_status"] = "approach" if float(b["next_stop_dist"]) < 35.0 else ""
		b["at_station_id"] = -1


func _service_passengers_at_stop(b: Dictionary, dt: float, pax_sim: PassengerSim, door_ratio: float, abs_spd: float) -> void:
	var sid := int(b.get("at_station_id", -1))
	if sid <= 0:
		sid = int(b.get("next_stop_id", -1)) if float(b.get("next_stop_dist", 999.0)) < 14.0 else -1
	var lid := int(b["line_id"])
	if pax_sim != null and sid > 0:
		b["stop_waiting_cnt"] = pax_sim.get_waiting_count_for_line(sid, lid)
	else:
		b["stop_waiting_cnt"] = 0

	if door_ratio < 0.65 or abs_spd > 0.45 or sid <= 0 or pax_sim == null:
		b["rear_door_state"] = "closed" if door_ratio < 0.1 else "ready"
		return

	var dests: Array = b["pax_dests"]
	var need_alight := false
	for d_sid in dests:
		if int(d_sid) == sid:
			need_alight = true
			break
	var q_wait := int(b["stop_waiting_cnt"])
	var has_room := dests.size() < int(b["capacity"])
	if need_alight:
		b["rear_door_state"] = "alighting"
	elif q_wait > 0 and has_room:
		b["rear_door_state"] = "boarding"
	else:
		b["rear_door_state"] = "ready"

	b["pax_xfer_accum"] = float(b["pax_xfer_accum"]) + dt
	if float(b["pax_xfer_accum"]) >= 0.42:
		b["pax_xfer_accum"] = 0.0
		var portals: Array = (b["bus_info"] as Dictionary).get("door_portals", [])
		var alighted := false
		for pi in range(dests.size()):
			if int(dests[pi]) == sid:
				dests.remove_at(pi)
				b["st_alighted"] = int(b["st_alighted"]) + 1
				b["stop_alighted_cnt"] = int(b.get("stop_alighted_cnt", 0)) + 1
				pax_sim.spawn_alighting_passenger(sid, portals, lid)
				alighted = true
				break
		if not alighted and dests.size() < int(b["capacity"]):
			var boarded_dest := pax_sim.pop_boarding_passenger(sid, lid, b["stops"], portals)
			if boarded_dest > 0:
				dests.append(boarded_dest)
				b["st_boarded"] = int(b["st_boarded"]) + 1
				b["stop_boarded_cnt"] = int(b.get("stop_boarded_cnt", 0)) + 1
		BusBuilder.update_onboard_passengers(b["bus_info"], dests.size(), int(b["capacity"]))


func _update_cab_controls_visual(b: Dictionary, spd: float, throttle_v: float, brake_v: float, _blink_on: bool) -> void:
	var cc: Dictionary = (b["bus_info"] as Dictionary).get("cab_controls", {})
	var mfd_lbl: Label3D = cc.get("mfd_label")
	if is_instance_valid(mfd_lbl):
		mfd_lbl.text = "%02d" % int(round(absf(spd) * 3.6))
	var sig_lbl: Label3D = cc.get("sig_label")
	if is_instance_valid(sig_lbl):
		var g_txt := gear_label(int(b.get("gear", 1)))
		sig_lbl.text = "%s %s" % [g_txt, str(b["signal_state"])]
		sig_lbl.modulate = Color(1.0, 0.25, 0.20) if str(b["signal_state"]) == "STOP" else Color(0.30, 0.96, 0.62)
	var needle: Node3D = cc.get("speed_needle")
	if is_instance_valid(needle):
		var spd_frac := clampf((absf(spd) * 3.6) / 80.0, 0.0, 1.0)
		needle.rotation.z = deg_to_rad(lerpf(135.0, -135.0, spd_frac))
	var gp: Node3D = cc.get("gas_pedal")
	if is_instance_valid(gp):
		gp.rotation.x = deg_to_rad(throttle_v * 18.0)
	var bp: Node3D = cc.get("brake_pedal")
	if is_instance_valid(bp):
		bp.rotation.x = deg_to_rad(brake_v * 18.0)
	if wipers_on:
		var w_ang := sin(_anim_time * 5.2) * deg_to_rad(32.0)
		for wp: Node3D in cc.get("wipers", []):
			if is_instance_valid(wp):
				wp.rotation.z = w_ang


func _position_bus_3d_curve(b: Dictionary, dt: float) -> void:
	var binfo: Dictionary = b["bus_info"]
	var sections: Array = binfo["sections"]
	var curve: Curve3D = b["curve"]
	var rlen: float = float(b["route_len"])
	var s_head: float = float(b["s"])
	var front_len: float = float(binfo["front_len"])
	var rear_len: float = float(binfo["rear_len"])
	var kneel_r: float = float(b.get("kneel_ratio", 0.0))

	# 1. True Two-Axle Ackermann Front Tractor Tracking (front steerable axle + rear drive axle on curve!)
	var fa_from_front := 2.25
	var da_from_back := 1.95
	var fa_off := maxf(1.5, front_len * 0.5 - fa_from_front)
	var da_off := maxf(1.5, front_len * 0.5 - da_from_back)
	var wb := fa_off + da_off
	var s_fa := fposmod(s_head - fa_from_front, rlen)
	var s_da := fposmod(s_head - fa_from_front - wb, rlen)
	var p_fa3 := curve.sample_baked(s_fa)
	var p_da3 := curve.sample_baked(s_da)
	var chord_f := Vector2(p_fa3.x - p_da3.x, p_fa3.z - p_da3.z)
	var f_fwd2 := chord_f.normalized() if chord_f.length_squared() > 0.04 else Vector2(0, -1)
	var front_hdg := atan2(-f_fwd2.x, -f_fwd2.y)
	var f_pos2 := Vector2(p_da3.x, p_da3.z) + f_fwd2 * da_off

	# Compute authentic front-wheel steering angle from curve tangent at the steerable front axle!
	var tf_fa := BusLaneBuilder.sample_track_frame(curve, s_fa, rlen, true)
	var tan_fa := Vector2(-tf_fa.basis.z.x, -tf_fa.basis.z.z)
	if tan_fa.length_squared() > 1e-4:
		tan_fa = tan_fa.normalized()
		var tan_hdg := atan2(-tan_fa.x, -tan_fa.y)
		b["ai_steer_vis"] = clampf(wrapf(tan_hdg - front_hdg, -PI, PI) * 1.15, -0.52, 0.52)

	var tf_f := _sample_terrain_bus_transform(f_pos2, front_hdg, front_len, kneel_r)
	(sections[0] as Node3D).transform = tf_f

	if sections.size() >= 2:
		# 2. Exact No-Sideslip Articulated Trailer Physics (ZERO tail whip / ZERO lateral tire scrub!)
		var prev_pos: Vector2 = b.get("ai_prev_f_pos", Vector2(1e9, 1e9))
		var need_warm := (not b.has("ai_trailer_heading")) or (prev_pos.distance_squared_to(f_pos2) > 8.0 * 8.0)
		var tail_hdg: float
		if need_warm:
			# Warm-start by rolling 24m smoothly along the curve up to s_head so trailer begins at exact natural off-tracking!
			var warm_steps := 48
			var warm_dist := 24.0
			var w_s0 := fposmod(s_head - warm_dist, rlen)
			var w_fa0 := curve.sample_baked(fposmod(w_s0 - fa_from_front, rlen))
			var w_da0 := curve.sample_baked(fposmod(w_s0 - fa_from_front - wb, rlen))
			var wd0 := Vector2(w_fa0.x - w_da0.x, w_fa0.z - w_da0.z)
			wd0 = wd0.normalized() if wd0.length_squared() > 0.04 else f_fwd2
			var w_hdg := atan2(-wd0.x, -wd0.y)
			var w_pos := Vector2(w_da0.x, w_da0.z) + wd0 * da_off
			tail_hdg = w_hdg
			for wk in range(1, warm_steps + 1):
				var ws := fposmod(w_s0 + warm_dist * (float(wk) / float(warm_steps)), rlen)
				var wfa := curve.sample_baked(fposmod(ws - fa_from_front, rlen))
				var wda := curve.sample_baked(fposmod(ws - fa_from_front - wb, rlen))
				var wd := Vector2(wfa.x - wda.x, wfa.z - wda.z)
				wd = wd.normalized() if wd.length_squared() > 0.04 else wd0
				var nh := atan2(-wd.x, -wd.y)
				var np := Vector2(wda.x, wda.z) + wd * da_off
				var wres := _integrate_articulated_trailer(w_pos, np, w_hdg, nh, tail_hdg, front_len, rear_len)
				if not bool(wres["rejected"]):
					tail_hdg = float(wres["tail_heading"])
				w_pos = np
				w_hdg = nh
		else:
			tail_hdg = float(b["ai_trailer_heading"])
			var prev_hdg := float(b.get("ai_prev_f_hdg", front_hdg))
			if prev_pos.distance_squared_to(f_pos2) > 1e-6 or absf(wrapf(front_hdg - prev_hdg, -PI, PI)) > 1e-5:
				var ares := _integrate_articulated_trailer(prev_pos, f_pos2, prev_hdg, front_hdg, tail_hdg, front_len, rear_len)
				if not bool(ares["rejected"]):
					tail_hdg = float(ares["tail_heading"])
				else:
					var f_clamp := clampf(wrapf(tail_hdg - front_hdg, -PI, PI), -MAX_ARTIC_RAD, MAX_ARTIC_RAD)
					tail_hdg = wrapf(front_hdg + f_clamp, -PI, PI)

		b["ai_trailer_heading"] = tail_hdg
		b["ai_prev_f_pos"] = f_pos2
		b["ai_prev_f_hdg"] = front_hdg

		var hitch_xz := f_pos2 - f_fwd2 * (front_len * 0.5 + HITCH_HALF_GAP)
		var tail_fwd2 := Vector2(-sin(tail_hdg), -cos(tail_hdg))
		var rear_center := hitch_xz - tail_fwd2 * (rear_len * 0.5 + HITCH_HALF_GAP)
		var tf_r := _sample_terrain_bus_transform(rear_center, tail_hdg, rear_len, kneel_r)
		(sections[1] as Node3D).transform = tf_r
		BusBuilder.update_articulation_bellows(binfo, tf_f, tf_r)


func _find_next_stop(stops: Array, s_now: float, rlen: float) -> Dictionary:
	var best := {}
	var best_d := 1e9
	for st: Dictionary in stops:
		var d := fposmod(float(st["offset"]) - s_now, rlen)
		if d < best_d:
			best_d = d
			best = st.duplicate()
			best["dist"] = d
	return best


func _find_next_stop_idx(stops: Array, s_now: float, rlen: float) -> int:
	var best_i := 0
	var best_d := 1e9
	for i in range(stops.size()):
		var d := fposmod(float((stops[i] as Dictionary)["offset"]) - s_now, rlen)
		if d < best_d:
			best_d = d
			best_i = i
	return best_i


func _collect_nearby_vehicle_obbs(self_idx: int, pos2: Vector2, traffic_sim: TrafficSim) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# 1. Nearby AI traffic cars
	if traffic_sim != null:
		for c: Dictionary in traffic_sim.cars:
			var cp: Vector2 = c["pos2"]
			if pos2.distance_squared_to(cp) > 36.0 * 36.0:
				continue
			var cf: Vector2 = c["fwd2"]
			out.append({
				"pos2": cp,
				"fwd2": cf,
				"rt2": Vector2(-cf.y, cf.x),
				"hl": float(c.get("half_len", TrafficSim.CAR_HL)),
				"hw": float(c.get("half_w", TrafficSim.CAR_HW)),
			})
	# 2. Other buses (front tractor + articulated trailer)
	for j in range(buses.size()):
		if j == self_idx:
			continue
		var ob: Dictionary = buses[j]
		var binfo: Dictionary = ob["bus_info"]
		var secs: Array = binfo["sections"]
		var ohw := float((ob["spec"] as Dictionary).get("width", 2.55)) * 0.5
		for si in range(secs.size()):
			var sec := secs[si] as Node3D
			if not is_instance_valid(sec):
				continue
			var tf := sec.global_transform
			var op := Vector2(tf.origin.x, tf.origin.z)
			if pos2.distance_squared_to(op) > 38.0 * 38.0:
				continue
			var f3 := (-tf.basis.z).normalized()
			var of2 := Vector2(f3.x, f3.z).normalized()
			var fl := float(binfo["front_len"]) if si == 0 else float(binfo["rear_len"])
			out.append({
				"pos2": op,
				"fwd2": of2,
				"rt2": Vector2(-of2.y, of2.x),
				"hl": fl * 0.5,
				"hw": ohw,
			})
	return out


func _distance_to_vehicle_ahead(self_idx: int, pos_now: Vector3, fwd_now: Vector3, traffic_sim: TrafficSim) -> float:
	var best := 999.0
	var p2 := Vector2(pos_now.x, pos_now.z)
	var f2 := Vector2(fwd_now.x, fwd_now.z).normalized()
	var r2 := Vector2(-f2.y, f2.x)

	# 1. Other buses ahead in same lane
	for j in range(buses.size()):
		if j == self_idx:
			continue
		var ob: Dictionary = buses[j]
		var ob_sec: Node3D = (ob["bus_info"]["sections"] as Array)[0]
		if not is_instance_valid(ob_sec):
			continue
		var delta := ob_sec.global_position - pos_now
		var along := delta.dot(fwd_now)
		if along <= 2.0 or along > 42.0:
			continue
		var lat := (delta - fwd_now * along).length()
		if lat < 4.5:
			var ob_fwd := (-ob_sec.global_transform.basis.z).normalized()
			if ob_fwd.dot(fwd_now) > 0.35:
				var rear_half := float(ob["bus_info"]["front_len"]) * 0.5 + float(ob["bus_info"]["rear_len"]) + 5.0
				best = minf(best, maxf(0.0, along - rear_half))

	# 2. Traffic cars ahead in or crossing the bus's lane (ZERO AI-bus-through-car clipping!)
	if traffic_sim != null:
		for c: Dictionary in traffic_sim.cars:
			var cp: Vector2 = c["pos2"]
			var rel := cp - p2
			if rel.length_squared() > 38.0 * 38.0:
				continue
			var along := rel.dot(f2)
			if along <= 0.5 or along > 36.0:
				continue
			var lat := absf(rel.dot(r2))
			if lat < 2.65:
				best = minf(best, maxf(0.0, along - (TrafficSim.CAR_HL + 3.2)))
	return best


func export_run_state() -> Dictionary:
	var arr: Array = []
	for b: Dictionary in buses:
		var fp: Vector2 = b.get("free_pos", Vector2.ZERO)
		arr.append({
			"line_id": int(b["line_id"]),
			"s": float(b["s"]),
			"speed_mps": float(b["speed_mps"]),
			"gear": int(b.get("gear", 1)),
			"free_mode": bool(b.get("free_mode", false)),
			"free_pos": [fp.x, fp.y],
			"free_heading": float(b.get("free_heading", 0.0)),
			"free_trailer_heading": float(b.get("free_trailer_heading", 0.0)),
			"doors_target_open": bool(b["doors_target_open"]),
			"door_ratio": float(b["door_ratio"]),
			"pax_dests": (b["pax_dests"] as Array).duplicate(),
			"ai_style": int(b.get("ai_style", AIStyle.NORMAL)),
			"ai_max_kmh": int(b.get("ai_max_kmh", bus_spec_max_kmh(b))),
			"ai_max_custom": bool(b.get("ai_max_custom", false)),
			"st_dist_m": float(b.get("st_dist_m", 0.0)),
			"st_boarded": int(b.get("st_boarded", 0)),
			"st_alighted": int(b.get("st_alighted", 0)),
			"st_stops": int(b.get("st_stops", 0)),
		})
	var ls_out := {}
	for lid_k in line_ai_styles:
		ls_out[str(lid_k)] = int(line_ai_styles[lid_k])
	return {
		"active_bus_idx": active_bus_idx,
		"manual_drive": manual_drive,
		"line_ai_styles": ls_out,
		"buses": arr,
	}


func import_run_state(run_state: Dictionary) -> void:
	if run_state.is_empty():
		return
	var arr: Array = run_state.get("buses", [])
	for i in range(mini(buses.size(), arr.size())):
		var st: Dictionary = arr[i]
		var b: Dictionary = buses[i]
		if int(st.get("line_id", -1)) != int(b["line_id"]):
			continue
		var rlen := float(b["route_len"])
		b["s"] = fposmod(float(st.get("s", b["s"])), rlen)
		b["speed_mps"] = clampf(float(st.get("speed_mps", 0.0)), -10.0, 26.0)
		b["gear"] = clampi(int(st.get("gear", 1)), -1, 1)
		b["free_mode"] = bool(st.get("free_mode", false))
		var fpa: Array = st.get("free_pos", [0.0, 0.0])
		if fpa.size() >= 2:
			b["free_pos"] = Vector2(float(fpa[0]), float(fpa[1]))
		b["free_heading"] = float(st.get("free_heading", 0.0))
		b["free_trailer_heading"] = float(st.get("free_trailer_heading", 0.0))
		b["doors_target_open"] = bool(st.get("doors_target_open", false))
		b["door_ratio"] = clampf(float(st.get("door_ratio", 0.0)), 0.0, 1.0)
		b["pax_dests"] = (st.get("pax_dests", []) as Array).duplicate()
		b["ai_style"] = clampi(int(st.get("ai_style", AIStyle.NORMAL)), 0, 2)
		b["ai_max_kmh"] = clampi(int(st.get("ai_max_kmh", bus_spec_max_kmh(b))), AI_MIN_MAX_KMH, bus_spec_max_kmh(b))
		b["ai_max_custom"] = bool(st.get("ai_max_custom", false))
		b["st_dist_m"] = float(st.get("st_dist_m", 0.0))
		b["st_boarded"] = int(st.get("st_boarded", 0))
		b["st_alighted"] = int(st.get("st_alighted", 0))
		b["st_stops"] = int(st.get("st_stops", 0))
		if bool(b["free_mode"]):
			_position_bus_3d_free(b)
		else:
			_position_bus_3d_curve(b, 0.016)
		BusBuilder.update_doors(b["bus_info"], float(b["door_ratio"]))
		BusBuilder.update_onboard_passengers(b["bus_info"], (b["pax_dests"] as Array).size(), int(b["capacity"]))
	line_ai_styles.clear()
	var ls: Dictionary = run_state.get("line_ai_styles", {})
	for k in ls:
		line_ai_styles[int(k)] = clampi(int(ls[k]), 0, 2)
	active_bus_idx = clampi(int(run_state.get("active_bus_idx", 0)), 0, maxi(0, buses.size() - 1))
	manual_drive = bool(run_state.get("manual_drive", false))


static func _find_model_spec(catalogue: Array, key: String) -> Dictionary:
	for m in catalogue:
		if str((m as Dictionary).get("key", "")) == key:
			return m as Dictionary
	return catalogue[0] as Dictionary if not catalogue.is_empty() else {}
