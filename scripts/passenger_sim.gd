class_name PassengerSim
extends Node3D

const SPAWN_RATES := [0.0, 0.35, 0.75, 1.45, 2.55, 4.50]
const SPAWN_LEVEL_NAMES := ["", "1档 稀少", "2档 较少", "3档 标准", "4档 繁忙", "5档 高峰"]
const SPAWN_LEVEL_NAMES_EN := ["", "Lv.1 Sparse", "Lv.2 Light", "Lv.3 Normal", "Lv.4 Busy", "Lv.5 Peak"]

static func spawn_level_name(lvl: int) -> String:
	var idx := clampi(lvl, 1, SPAWN_LEVEL_NAMES.size() - 1)
	return SPAWN_LEVEL_NAMES_EN[idx] if L10n.is_en() else SPAWN_LEVEL_NAMES[idx]

var spawn_level := 3
var total_delivered := 0
var total_boarded := 0
var station_boarded: Dictionary = {}
var station_alighted: Dictionary = {}
var line_boarded: Dictionary = {}
var line_delivered: Dictionary = {}

var station_queues: Dictionary = {} # station_id -> Array[{dest_sid, line_id, agent}]
var _station_views: Dictionary = {}
var _active_walkers: Array[Dictionary] = []
var _spawn_accum := 0.0
var _idle_time := 0.0
var _rng := RandomNumberGenerator.new()

var _coat_mats: Array[Material] = []
var _pants_mats: Array[Material] = []
var _skin_mats: Array[Material] = []
var _hair_mats: Array[Material] = []
var _shoe_mat: StandardMaterial3D


func _ready() -> void:
	_rng.randomize()
	var fab_shader := load("res://shaders/fabric_person.gdshader") as Shader
	var coat_cols: Array[Color] = [
		Color(0.14, 0.22, 0.34), Color(0.52, 0.39, 0.26), Color(0.20, 0.28, 0.22),
		Color(0.24, 0.25, 0.28), Color(0.44, 0.17, 0.18), Color(0.32, 0.38, 0.44),
		Color(0.18, 0.32, 0.36), Color(0.62, 0.15, 0.14), Color(0.72, 0.56, 0.18),
		Color(0.48, 0.62, 0.78),
	]
	for c in coat_cols:
		var sm := ShaderMaterial.new()
		sm.shader = fab_shader
		sm.set_shader_parameter("base_tint", c)
		sm.set_shader_parameter("is_skin", 0.0)
		_coat_mats.append(sm)
	var pants_cols: Array[Color] = [
		Color(0.20, 0.30, 0.46), Color(0.56, 0.49, 0.38), Color(0.36, 0.38, 0.41), Color(0.16, 0.20, 0.30),
	]
	for pc in pants_cols:
		var pm := ShaderMaterial.new()
		pm.shader = fab_shader
		pm.set_shader_parameter("base_tint", pc)
		pm.set_shader_parameter("is_skin", 0.0)
		_pants_mats.append(pm)
	var skin_cols: Array[Color] = [Color(0.87, 0.71, 0.60), Color(0.78, 0.60, 0.47), Color(0.91, 0.77, 0.67), Color(0.54, 0.38, 0.28)]
	for sc in skin_cols:
		var skm := ShaderMaterial.new()
		skm.shader = fab_shader
		skm.set_shader_parameter("base_tint", sc)
		skm.set_shader_parameter("is_skin", 1.0)
		_skin_mats.append(skm)
	for hc: Color in [Color(0.11, 0.09, 0.08), Color(0.24, 0.15, 0.10), Color(0.38, 0.28, 0.16)]:
		var hm := StandardMaterial3D.new()
		hm.albedo_color = hc; hm.roughness = 0.78
		_hair_mats.append(hm)
	_shoe_mat = StandardMaterial3D.new()
	_shoe_mat.albedo_color = Color(0.14, 0.14, 0.15); _shoe_mat.roughness = 0.72


func reset_for_stations(st_views: Dictionary, graph: NetworkGraph, seed_initial: bool = true) -> void:
	for c in get_children():
		c.queue_free()
	station_queues.clear()
	_active_walkers.clear()
	_station_views = st_views
	for sid: int in st_views.keys():
		station_queues[sid] = []
	if seed_initial and not graph.lines.is_empty():
		for sid: int in st_views.keys():
			var n_seed := _rng.randi_range(2, 5)
			for _k in range(n_seed):
				_spawn_passenger_at(sid, graph, true)
	_refresh_all_wait_labels()


func step(dt: float, graph: NetworkGraph) -> void:
	_idle_time += dt
	if not graph.lines.is_empty():
		var rate: float = SPAWN_RATES[clampi(spawn_level, 1, 5)]
		_spawn_accum += dt * rate
		var tries := 0
		while _spawn_accum >= 1.0 and tries < 6:
			_spawn_accum -= 1.0
			tries += 1
			var sids := _station_views.keys()
			if not sids.is_empty():
				var sid := int(sids[_rng.randi() % sids.size()])
				if (station_queues.get(sid, []) as Array).size() < 16:
					_spawn_passenger_at(sid, graph, false)

	# Animate walking passengers (arriving to stop, boarding bus, alighting bus)
	var i := _active_walkers.size() - 1
	while i >= 0:
		var w: Dictionary = _active_walkers[i]
		var raw_root = w.get("root")
		if not is_instance_valid(raw_root):
			_active_walkers.remove_at(i)
			i -= 1
			continue
		var n := raw_root as Node3D
		var tgt: Vector3 = w["target"]
		var pos := n.global_position
		var diff := tgt - pos
		diff.y = 0.0
		var dist := diff.length()
		if dist < 0.25:
			if bool(w.get("despawn_at_end", false)):
				n.queue_free()
				_active_walkers.remove_at(i)
			else:
				n.global_position = tgt
				_active_walkers.remove_at(i)
		else:
			var step_d := minf(dist, 1.45 * dt)
			var dir := diff / dist
			var next_p := pos + dir * step_d
			next_p.y = lerpf(pos.y, tgt.y, clampf(step_d / maxf(0.1, dist), 0.0, 1.0))
			n.global_position = next_p
			n.rotation.y = atan2(-dir.x, -dir.z)
			_animate_walk_cycle(w, _idle_time)
		i -= 1


func get_waiting_count_for_line(sid: int, lid: int) -> int:
	var q: Array = station_queues.get(sid, [])
	var cnt := 0
	for item: Dictionary in q:
		if int(item["line_id"]) == lid:
			cnt += 1
	return cnt


func total_waiting() -> int:
	var tot := 0
	for q: Array in station_queues.values():
		tot += q.size()
	return tot


func pop_boarding_passenger(sid: int, lid: int, stops: Array, door_portals: Array) -> int:
	var q: Array = station_queues.get(sid, [])
	for qi in range(q.size()):
		var item: Dictionary = q[qi]
		if int(item["line_id"]) == lid:
			var dest_sid := int(item["dest_sid"])
			var ag: Dictionary = item["agent"]
			q.remove_at(qi)
			total_boarded += 1
			station_boarded[sid] = int(station_boarded.get(sid, 0)) + 1
			line_boarded[lid] = int(line_boarded.get(lid, 0)) + 1
			if is_instance_valid(ag.get("root")):
				var portal_pos := (ag["root"] as Node3D).global_position
				if not door_portals.is_empty():
					var dp: Dictionary = door_portals[_rng.randi() % door_portals.size()]
					var anc: Node3D = dp.get("inner", dp.get("outer"))
					if is_instance_valid(anc):
						portal_pos = anc.global_position
				ag["target"] = portal_pos
				ag["despawn_at_end"] = true
				_active_walkers.append(ag)
			_refresh_wait_label(sid)
			return dest_sid
	return -1


func spawn_alighting_passenger(sid: int, door_portals: Array, lid: int) -> void:
	total_delivered += 1
	station_alighted[sid] = int(station_alighted.get(sid, 0)) + 1
	line_delivered[lid] = int(line_delivered.get(lid, 0)) + 1
	if not _station_views.has(sid) or door_portals.is_empty():
		return
	var sv: Dictionary = _station_views[sid]
	var dp: Dictionary = door_portals[_rng.randi() % door_portals.size()]
	var anc: Node3D = dp.get("outer")
	if not is_instance_valid(anc):
		return
	var ag := _create_commuter_rig(_rng.randi() % 100)
	add_child(ag["root"] as Node3D)
	(ag["root"] as Node3D).global_position = anc.global_position
	ag["target"] = sv["exit_point"]
	ag["despawn_at_end"] = true
	_active_walkers.append(ag)


func _spawn_passenger_at(sid: int, graph: NetworkGraph, instant: bool) -> void:
	if not _station_views.has(sid):
		return
	# Pick a line serving this bus stop and another stop on that line as destination
	var serving: Array[Dictionary] = []
	for lid: int in graph.lines.keys():
		var ln: Dictionary = graph.lines[lid]
		var sids: Array = ln["station_ids"]
		if sids.has(sid) and sids.size() >= 2:
			serving.append(ln)
	if serving.is_empty():
		return
	var chosen_ln: Dictionary = serving[_rng.randi() % serving.size()]
	var sids_arr: Array = chosen_ln["station_ids"]
	var dest_sid := sid
	for _t in range(6):
		var cand := int(sids_arr[_rng.randi() % sids_arr.size()])
		if cand != sid:
			dest_sid = cand
			break
	if dest_sid == sid:
		return

	var sv: Dictionary = _station_views[sid]
	var slots: Array = sv.get("waiting_slots", [])
	if slots.is_empty():
		return
	var q: Array = station_queues.get(sid, [])
	var slot_p: Vector3 = slots[q.size() % slots.size()]

	var ag := _create_commuter_rig(_rng.randi() % 100)
	add_child(ag["root"] as Node3D)
	var root_n: Node3D = ag["root"]
	if instant:
		root_n.global_position = slot_p
		var fwd: Vector3 = sv["fwd"]
		var side := float(sv["side"])
		var face_dir := -fwd.cross(Vector3.UP).normalized() * side
		root_n.rotation.y = atan2(-face_dir.x, -face_dir.z)
	else:
		root_n.global_position = sv["entry_point"]
		ag["target"] = slot_p
		ag["despawn_at_end"] = false
		_active_walkers.append(ag)

	q.append({
		"dest_sid": dest_sid,
		"line_id": int(chosen_ln["id"]),
		"agent": ag,
	})
	station_queues[sid] = q
	_refresh_wait_label(sid)


func _create_commuter_rig(seed_i: int) -> Dictionary:
	var p := Node3D.new()
	var arch := seed_i % 4
	var coat_m: Material = _coat_mats[seed_i % _coat_mats.size()]
	var pants_m: Material = _pants_mats[seed_i % _pants_mats.size()]
	var skin_m: Material = _skin_mats[seed_i % _skin_mats.size()]
	var hair_m: Material = _hair_mats[seed_i % _hair_mats.size()]

	var leg_l := Node3D.new(); leg_l.position = Vector3(-0.085, 0.80, 0.0); p.add_child(leg_l)
	var leg_r := Node3D.new(); leg_r.position = Vector3(0.085, 0.80, 0.0); p.add_child(leg_r)
	for lg: Node3D in [leg_l, leg_r]:
		_mi(lg, HumanMeshGen.get_thigh_mesh(), Vector3(0, -0.18, 0), pants_m)
		_mi(lg, HumanMeshGen.get_shin_mesh(), Vector3(0, -0.56, 0), pants_m)
		_mi(lg, HumanMeshGen.get_shoe_mesh(), Vector3(0, -0.78, -0.02), _shoe_mat)

	var torso := Node3D.new(); torso.position = Vector3(0, 1.08, 0); p.add_child(torso)
	_mi(torso, HumanMeshGen.get_torso_mesh(arch), Vector3.ZERO, coat_m)
	_mi(torso, HumanMeshGen.get_neck_mesh(), Vector3(0, 0.295, 0), skin_m)

	var arm_l := Node3D.new(); arm_l.position = Vector3(-0.18, 0.175, 0); torso.add_child(arm_l)
	var arm_r := Node3D.new(); arm_r.position = Vector3(0.18, 0.175, 0); torso.add_child(arm_r)
	for ar: Node3D in [arm_l, arm_r]:
		_mi(ar, HumanMeshGen.get_upper_arm_mesh(), Vector3(0, -0.12, 0), coat_m)
		_mi(ar, HumanMeshGen.get_forearm_mesh(), Vector3(0, -0.32, 0), coat_m)
		_mi(ar, HumanMeshGen.get_hand_mesh(), Vector3(0, -0.43, 0), skin_m)

	var head := HumanMeshGen.build_detailed_head(torso, skin_m, hair_m, seed_i % 4, Color(0.85, 0.69, 0.58), Color(0.14, 0.11, 0.09), seed_i % 5 == 0)
	head.position = Vector3(0, 0.40, -0.005)
	return {"root": p, "leg_l": leg_l, "leg_r": leg_r, "arm_l": arm_l, "arm_r": arm_r, "phase": float(seed_i)}


static func _mi(parent: Node3D, m: Mesh, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.visibility_range_end = 125.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _animate_walk_cycle(w: Dictionary, t: float) -> void:
	var ph := t * 7.5 + float(w.get("phase", 0.0))
	var sw := sin(ph) * 0.48
	var ll: Node3D = w.get("leg_l")
	var lr: Node3D = w.get("leg_r")
	var al: Node3D = w.get("arm_l")
	var ar: Node3D = w.get("arm_r")
	if is_instance_valid(ll): ll.rotation.x = sw
	if is_instance_valid(lr): lr.rotation.x = -sw
	if is_instance_valid(al): al.rotation.x = -sw * 0.7
	if is_instance_valid(ar): ar.rotation.x = sw * 0.7


func _refresh_all_wait_labels() -> void:
	for sid: int in _station_views.keys():
		_refresh_wait_label(sid)


func _refresh_wait_label(sid: int) -> void:
	if not _station_views.has(sid):
		return
	var lbl: Label3D = _station_views[sid].get("wait_label")
	if not is_instance_valid(lbl):
		return
	var cnt := (station_queues.get(sid, []) as Array).size()
	lbl.text = L10n.t("候车 %d 人", "Waiting: %d") % cnt if cnt > 0 else ""
