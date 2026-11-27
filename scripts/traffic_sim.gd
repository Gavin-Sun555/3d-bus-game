class_name TrafficSim
extends Node3D

const MAX_CARS := 36
const CYCLE_SEC := 24.0
const CAR_HL := 2.22 # 4.44m car length / 2
const CAR_HW := 0.94 # 1.88m car width / 2

var cars: Array[Dictionary] = []
var signals: Dictionary = {} # node_id -> {pos2, axis, timer, state_code, heads_a, heads_b}
var _sim_clock := 0.0
var _car_meshes: Array[ArrayMesh] = []
var _veh_mat: ShaderMaterial
var _mat_pole: StandardMaterial3D
var _mat_box: StandardMaterial3D
var _mat_off: StandardMaterial3D
var _mat_red: StandardMaterial3D
var _mat_yel: StandardMaterial3D
var _mat_grn: StandardMaterial3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_init_mats()
	_build_car_meshes()


func _init_mats() -> void:
	_veh_mat = ShaderMaterial.new()
	_veh_mat.shader = load("res://shaders/vehicle_pbr.gdshader") as Shader

	_mat_pole = StandardMaterial3D.new(); _mat_pole.albedo_color = Color(0.16, 0.18, 0.20); _mat_pole.metallic = 0.6; _mat_pole.roughness = 0.38
	_mat_box = StandardMaterial3D.new(); _mat_box.albedo_color = Color(0.08, 0.09, 0.11); _mat_box.roughness = 0.55
	_mat_off = StandardMaterial3D.new(); _mat_off.albedo_color = Color(0.14, 0.15, 0.16); _mat_off.roughness = 0.65
	_mat_red = _glow(Color(1.0, 0.16, 0.12))
	_mat_yel = _glow(Color(1.0, 0.76, 0.12))
	_mat_grn = _glow(Color(0.16, 0.96, 0.46))


static func _glow(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col; m.emission_enabled = true; m.emission = col; m.emission_energy_multiplier = 2.6
	return m


func _build_car_meshes() -> void:
	var cols: Array[Color] = [
		Color(0.16, 0.24, 0.38), Color(0.76, 0.78, 0.80), Color(0.18, 0.19, 0.21),
		Color(0.64, 0.16, 0.16), Color(0.20, 0.38, 0.28), Color(0.86, 0.85, 0.82),
		Color(0.42, 0.46, 0.52), Color(0.78, 0.58, 0.16),
	]
	for c in cols:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		# Lower car body
		_emit_box(st, Vector3(0, 0.56, 0), Vector3(1.80, 0.62, 4.35), c)
		# Cabin greenhouse
		_emit_box(st, Vector3(0, 1.08, 0.15), Vector3(1.56, 0.52, 2.25), Color(0.08, 0.12, 0.16))
		# Headlights (front -Z) & taillights (rear +Z)
		_emit_box(st, Vector3(-0.62, 0.62, -2.16), Vector3(0.32, 0.14, 0.08), Color(0.98, 0.96, 0.84))
		_emit_box(st, Vector3(0.62, 0.62, -2.16), Vector3(0.32, 0.14, 0.08), Color(0.98, 0.96, 0.84))
		_emit_box(st, Vector3(-0.62, 0.62, 2.16), Vector3(0.34, 0.14, 0.08), Color(0.88, 0.12, 0.10))
		_emit_box(st, Vector3(0.62, 0.62, 2.16), Vector3(0.34, 0.14, 0.08), Color(0.88, 0.12, 0.10))
		# Wheels
		for wx: float in [-0.84, 0.84]:
			for wz: float in [-1.32, 1.32]:
				_emit_box(st, Vector3(wx, 0.32, wz), Vector3(0.24, 0.60, 0.60), Color(0.08, 0.08, 0.09))
		st.generate_normals()
		_car_meshes.append(st.commit())


static func _emit_box(st: SurfaceTool, pos: Vector3, sz: Vector3, col: Color) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var arrays := bm.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var idxs: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for idx in idxs:
		st.set_color(col)
		st.set_normal(norms[idx])
		st.add_vertex(verts[idx] + pos)


func rebuild_traffic(graph: NetworkGraph, focus_pos: Vector3, buses: Array = []) -> void:
	for c in get_children():
		c.queue_free()
	cars.clear()
	signals.clear()
	if graph.edges.is_empty():
		return

	_build_signals(graph, focus_pos)
	_spawn_cars(graph, focus_pos, buses)


func _build_signals(graph: NetworkGraph, focus_pos: Vector3) -> void:
	var placed: Array[Vector2] = []
	var sig_poles: Array[Dictionary] = []
	var f2 := Vector2(focus_pos.x, focus_pos.z)
	for nid: int in graph.nodes.keys():
		var nbs: Array = graph.adj.get(nid, [])
		if nbs.size() < 4:
			continue
		var np2: Vector2 = graph.nodes[nid]["pos"]
		if np2.distance_squared_to(f2) > 1350.0 * 1350.0:
			continue
		var too_close := false
		for p in placed:
			if p.distance_squared_to(np2) < 88.0 * 88.0:
				too_close = true
				break
		if too_close:
			continue
		placed.append(np2)
		var axis := Vector2(0, 1)
		if not nbs.is_empty():
			var other := int(nbs[0]["to"])
			var d := (graph.nodes[other]["pos"] as Vector2) - np2
			if d.length_squared() > 0.1:
				axis = d.normalized()

		var y := Terrain.surface(np2.x, np2.y) if Terrain.active else 0.0
		var sig_node := Node3D.new()
		sig_node.position = Vector3(np2.x, y, np2.y)
		add_child(sig_node)
		var heads_a: Array[Dictionary] = []
		var heads_b: Array[Dictionary] = []
		var perp := Vector2(-axis.y, axis.x)
		for k in range(2):
			var corner := (axis * (1.0 if k == 0 else -1.0) + perp * (1.0 if k == 0 else -1.0)) * 7.2
			var pole := MeshInstance3D.new()
			var pm := CylinderMesh.new(); pm.top_radius = 0.09; pm.bottom_radius = 0.11; pm.height = 5.6; pm.material = _mat_pole
			pole.mesh = pm; pole.position = Vector3(corner.x, 2.8, corner.y); pole.visibility_range_end = 260.0
			sig_node.add_child(pole)
			var h := _make_signal_head(sig_node, Vector3(corner.x, 5.2, corner.y))
			if k == 0:
				heads_a.append(h)
			else:
				heads_b.append(h)
			# Register every traffic signal post into solid roadside pole collision index!
			sig_poles.append({"pos": np2 + corner, "r": 0.24, "kind": "signal_pole"})

		signals[nid] = {
			"pos2": np2,
			"axis": axis,
			"timer": fmod(float(nid) * 3.7, CYCLE_SEC),
			"state_code": 0,
			"heads_a": heads_a,
			"heads_b": heads_b,
		}

	graph.register_dynamic_poles(sig_poles, "signals")


func _make_signal_head(parent: Node3D, pos: Vector3) -> Dictionary:
	var h := Node3D.new(); h.position = pos; parent.add_child(h)
	var bm := BoxMesh.new(); bm.size = Vector3(0.38, 1.04, 0.32); bm.material = _mat_box
	var bmi := MeshInstance3D.new(); bmi.mesh = bm; bmi.visibility_range_end = 240.0; h.add_child(bmi)
	var lamps := {}
	var ys := {"r": 0.30, "y": 0.0, "g": -0.30}
	for k in ys:
		var sm := SphereMesh.new(); sm.radius = 0.11; sm.height = 0.22; sm.material = _mat_off
		var lmi := MeshInstance3D.new(); lmi.mesh = sm; lmi.position = Vector3(0, ys[k], 0); lmi.visibility_range_end = 240.0
		h.add_child(lmi)
		lamps[k] = lmi
	return lamps


func _spawn_cars(graph: NetworkGraph, focus_pos: Vector3, buses: Array = []) -> void:
	var f2 := Vector2(focus_pos.x, focus_pos.z)
	var bus_obbs := _collect_bus_obbs(buses)
	var cand_eids: Array[int] = []
	for eid: int in graph.edges.keys():
		if graph._blocked_edges.has(eid):
			continue
		var ed: Dictionary = graph.edges[eid]
		if float(ed["length"]) < 28.0:
			continue
		var p0: Vector2 = (ed["pts"] as Array)[0]
		if p0.distance_squared_to(f2) < 950.0 * 950.0:
			cand_eids.append(eid)
	if cand_eids.is_empty():
		return
	var n_cars := mini(MAX_CARS, cand_eids.size())
	for i in range(n_cars):
		var eid := -1
		var s_init := 10.0
		var dir := 1.0
		var elen := 30.0
		var pose := {}
		for _try in range(16):
			var c_eid := cand_eids[_rng.randi() % cand_eids.size()]
			var ed: Dictionary = graph.edges[c_eid]
			var c_len := float(ed["length"])
			var c_dir := 1.0 if (int(ed["lanes_f"]) > 0) else -1.0
			var c_s := _rng.randf_range(9.0, maxf(9.5, c_len - 9.0))
			var p := _sample_lane_pose(graph, c_eid, c_s, c_len, c_dir)
			var p2: Vector2 = p["pos2"]
			var f_c: Vector2 = p["fwd2"]
			var overlap := _car_overlaps_any_bus(p2, f_c, bus_obbs)
			if not overlap:
				for ex: Dictionary in cars:
					if p2.distance_squared_to(ex["pos2"] as Vector2) < 10.0 * 10.0:
						overlap = true
						break
			if not overlap:
				eid = c_eid
				s_init = c_s
				dir = c_dir
				elen = c_len
				pose = p
				break
		if eid < 0:
			continue

		var mi := MeshInstance3D.new()
		mi.mesh = _car_meshes[i % _car_meshes.size()]
		mi.material_override = _veh_mat
		mi.visibility_range_end = 260.0
		add_child(mi)
		var c := {
			"node": mi,
			"edge_id": eid,
			"dir": dir,
			"s": s_init,
			"edge_len": elen,
			"speed": _rng.randf_range(6.5, 10.5),
			"cruise": _rng.randf_range(8.5, 12.2),
			"pos2": pose["pos2"] as Vector2,
			"fwd2": pose["fwd2"] as Vector2,
			"half_len": CAR_HL,
			"half_w": CAR_HW,
			"turning": false,
			"turn_pts": [] as Array[Vector2],
			"turn_cum": PackedFloat32Array(),
			"turn_len": 0.0,
			"turn_dist": 0.0,
			"next_eid": -1,
			"next_dir": 1.0,
			"next_s": 0.0,
			"next_elen": 10.0,
		}
		_apply_car_transform(c, pose["pos2"] as Vector2, pose["fwd2"] as Vector2)
		cars.append(c)


func step(dt: float, graph: NetworkGraph, buses: Array = []) -> void:
	var dts := clampf(dt, 0.001, 0.12)
	_sim_clock += dts
	for nid: int in signals.keys():
		var sg: Dictionary = signals[nid]
		var t := fmod(float(sg["timer"]) + dts, CYCLE_SEC)
		sg["timer"] = t
		var code := 0 # 0: A green, 1: A yellow, 2: B green, 3: B yellow
		if t < 9.5:
			code = 0
		elif t < 12.0:
			code = 1
		elif t < 21.5:
			code = 2
		else:
			code = 3
		if code != int(sg["state_code"]):
			sg["state_code"] = code
			_apply_signal_lamps(sg, code)

	var bus_obbs := _collect_bus_obbs(buses)

	for ci in range(cars.size()):
		var c: Dictionary = cars[ci]
		var eid := int(c["edge_id"])
		if not graph.edges.has(eid):
			continue

		var cur_pos: Vector2 = c["pos2"]
		var cur_fwd: Vector2 = c["fwd2"]
		var cur_spd := float(c["speed"])
		var cruise := float(c["cruise"])
		var turning := bool(c["turning"])

		# 1. Compute safe target speed (slow for corners, stop for red lights, yield to ALL buses & cars!)
		var target_spd := cruise
		if turning:
			target_spd = minf(target_spd, 6.2)
		else:
			var elen := float(c["edge_len"])
			var s_now := float(c["s"])
			var dir := float(c["dir"])
			var stop_off := minf(7.5, elen * 0.30)
			var rem_edge := (elen - stop_off - s_now) if dir > 0.0 else (s_now - stop_off)
			if rem_edge < 14.0:
				target_spd = minf(target_spd, 6.8)
			# Yield at red/yellow traffic signals before entering the intersection
			var sig_d := _query_car_signal_dist(cur_pos, cur_fwd, 24.0)
			if sig_d < 24.0:
				var stop_gap := maxf(0.0, sig_d - 9.0)
				target_spd = minf(target_spd, sqrt(maxf(0.0, 2.0 * 6.5 * stop_gap)))

		# Yield to ALL buses (front tractor + articulated trailer, AI & manual!) and other traffic cars!
		var min_gap := _find_forward_obstacle_gap(ci, cur_pos, cur_fwd, bus_obbs)
		if min_gap < 22.0:
			var safe_v := sqrt(maxf(0.0, 2.0 * 7.2 * maxf(0.0, min_gap - 2.6)))
			target_spd = minf(target_spd, safe_v)
		if min_gap <= 2.7:
			target_spd = 0.0

		var next_spd := move_toward(cur_spd, target_spd, (9.8 if target_spd < cur_spd else 3.2) * dts)
		if target_spd <= 0.01 and next_spd < 0.25:
			next_spd = 0.0
		var ds := next_spd * dts

		# 2. Compute candidate next pose (either along smooth C1 Bezier turn arc OR along current street!)
		var cand_pos := cur_pos
		var cand_fwd := cur_fwd
		var cand_turning := turning
		var cand_turn_dist := float(c["turn_dist"])
		var cand_s := float(c["s"])
		var cand_eid := eid
		var cand_dir := float(c["dir"])
		var cand_elen := float(c["edge_len"])
		var started_turn := false
		var new_turn_data := {}

		if ds > 1e-5:
			if turning:
				var t_len := float(c["turn_len"])
				cand_turn_dist += ds
				if cand_turn_dist >= t_len:
					# Seamlessly exit turn onto the exact exit point of the next street (zero jump!)
					var over := cand_turn_dist - t_len
					cand_turning = false
					cand_eid = int(c["next_eid"])
					cand_dir = float(c["next_dir"])
					cand_elen = float(c["next_elen"])
					cand_s = clampf(float(c["next_s"]) + cand_dir * over, 0.5, maxf(1.0, cand_elen - 0.5))
					var pose_out := _sample_lane_pose(graph, cand_eid, cand_s, cand_elen, cand_dir)
					cand_pos = pose_out["pos2"]
					cand_fwd = pose_out["fwd2"]
				else:
					var tp := _sample_turn_polyline(c["turn_pts"] as Array[Vector2], c["turn_cum"] as PackedFloat32Array, cand_turn_dist)
					cand_pos = tp["pos2"]
					cand_fwd = tp["fwd2"]
			else:
				var elen := float(c["edge_len"])
				var dir := float(c["dir"])
				var stop_off := minf(7.5, elen * 0.30)
				var s_next := float(c["s"]) + dir * ds
				var hit_end := (dir > 0.0 and s_next >= elen - stop_off) or (dir < 0.0 and s_next <= stop_off)
				if hit_end:
					var td := _plan_smooth_turn(graph, eid, dir, cur_pos, cur_fwd)
					if not td.is_empty():
						started_turn = true
						new_turn_data = td
						cand_turning = true
						cand_turn_dist = minf(ds, float(td["turn_len"]) * 0.5)
						var tp0 := _sample_turn_polyline(td["turn_pts"] as Array[Vector2], td["turn_cum"] as PackedFloat32Array, cand_turn_dist)
						cand_pos = tp0["pos2"]
						cand_fwd = tp0["fwd2"]
					else:
						cand_s = clampf(s_next, 1.0, maxf(1.5, elen - 1.0))
						var p_stay := _sample_lane_pose(graph, eid, cand_s, elen, dir)
						cand_pos = p_stay["pos2"]
						cand_fwd = p_stay["fwd2"]
				else:
					cand_s = s_next
					var p_lin := _sample_lane_pose(graph, eid, cand_s, elen, dir)
					cand_pos = p_lin["pos2"]
					cand_fwd = p_lin["fwd2"]

		# 3. Hard anti-clipping OBB check against EVERY bus section & car (car NEVER enters a bus!)
		var blocked := false
		if ds > 1e-5:
			if _car_overlaps_any_bus(cand_pos, cand_fwd, bus_obbs):
				blocked = true
			elif _car_overlaps_other_car(ci, cand_pos, cand_fwd):
				blocked = true

		if blocked:
			c["speed"] = 0.0
			# Keep exact previous non-overlapping pose
			continue

		# Commit smooth state!
		c["speed"] = next_spd
		c["turning"] = cand_turning
		c["turn_dist"] = cand_turn_dist
		if started_turn:
			c["turn_pts"] = new_turn_data["turn_pts"]
			c["turn_cum"] = new_turn_data["turn_cum"]
			c["turn_len"] = float(new_turn_data["turn_len"])
			c["next_eid"] = int(new_turn_data["next_eid"])
			c["next_dir"] = float(new_turn_data["next_dir"])
			c["next_s"] = float(new_turn_data["next_s"])
			c["next_elen"] = float(new_turn_data["next_elen"])
		else:
			c["edge_id"] = cand_eid
			c["dir"] = cand_dir
			c["edge_len"] = cand_elen
			c["s"] = cand_s

		# Smooth physical continuity guard: car position & heading NEVER snap even on sharp OSM bends!
		var step_vec := cand_pos - cur_pos
		var step_d := step_vec.length()
		var max_step := maxf(ds * 1.25, 0.12)
		var final_pos := cand_pos
		if step_d > max_step and step_d > 1e-5:
			final_pos = cur_pos + (step_vec / step_d) * max_step
		var max_yaw_step := 3.2 * dts
		var ang_cur := atan2(cur_fwd.y, cur_fwd.x)
		var ang_tgt := atan2(cand_fwd.y, cand_fwd.x)
		var ang_diff := wrapf(ang_tgt - ang_cur, -PI, PI)
		var ang_new := ang_cur + clampf(ang_diff, -max_yaw_step, max_yaw_step)
		var smooth_fwd := Vector2(cos(ang_new), sin(ang_new))
		c["pos2"] = final_pos
		c["fwd2"] = smooth_fwd
		_apply_car_transform(c, final_pos, smooth_fwd)


func _plan_smooth_turn(graph: NetworkGraph, eid: int, dir: float, p0: Vector2, t0: Vector2) -> Dictionary:
	var ed: Dictionary = graph.edges[eid]
	var end_n := int(ed["b"]) if dir > 0.0 else int(ed["a"])
	var nbs: Array = graph.adj.get(end_n, [])
	if nbs.is_empty():
		return {}

	# Filter & score outgoing edges: strongly prefer straight/left/right over U-turns!
	var good_cands: Array[Dictionary] = []
	var fallback_cands: Array[Dictionary] = []
	for nb_raw in nbs:
		var nb: Dictionary = nb_raw
		var neid := int(nb["edge_id"])
		if not graph.edges.has(neid) or graph._blocked_edges.has(neid):
			continue
		var ned: Dictionary = graph.edges[neid]
		var nlen := float(ned["length"])
		if nlen < 6.0:
			continue
		var ndir := 1.0 if int(ned["a"]) == end_n else -1.0
		var exit_off := minf(7.5, nlen * 0.30)
		var ns := exit_off if ndir > 0.0 else maxf(1.0, nlen - exit_off)
		var npose := _sample_lane_pose(graph, neid, ns, nlen, ndir)
		var t2: Vector2 = npose["fwd2"]
		var dot_v := t0.dot(t2)
		var item := {"neid": neid, "ndir": ndir, "ns": ns, "nlen": nlen, "p2": npose["pos2"] as Vector2, "t2": t2}
		if neid != eid and dot_v > -0.78:
			good_cands.append(item)
		else:
			fallback_cands.append(item)

	var pool := good_cands if not good_cands.is_empty() else fallback_cands
	if pool.is_empty():
		return {}
	var pick: Dictionary = pool[_rng.randi() % pool.size()]
	var p2: Vector2 = pick["p2"]
	var t2: Vector2 = pick["t2"]

	# Build C1-continuous Cubic Bezier turn curve (exact entry pos/dir -> exact exit pos/dir!)
	var chord := p0.distance_to(p2)
	var handle := clampf(chord * 0.42, 1.4, 8.5)
	var c1 := p0 + t0 * handle
	var c2 := p2 - t2 * handle
	# If U-turning at a dead-end, swing outward smoothly so the car loops cleanly rather than folding in place!
	if t0.dot(t2) < -0.70 and chord < 7.0:
		var out_rt := Vector2(-t0.y, t0.x)
		c1 = p0 + t0 * 4.5 - out_rt * 1.2
		c2 = p2 - t2 * 4.5 - out_rt * 1.2

	var steps := 14
	var pts: Array[Vector2] = []
	var cum := PackedFloat32Array()
	cum.resize(steps + 1)
	var acc := 0.0
	for k in range(steps + 1):
		var u := float(k) / float(steps)
		var omt := 1.0 - u
		var pt := (omt * omt * omt) * p0 + (3.0 * omt * omt * u) * c1 + (3.0 * omt * u * u) * c2 + (u * u * u) * p2
		pts.append(pt)
		if k > 0:
			acc += pts[k - 1].distance_to(pt)
		cum[k] = acc

	if acc < 0.4:
		return {}
	return {
		"turn_pts": pts,
		"turn_cum": cum,
		"turn_len": acc,
		"next_eid": int(pick["neid"]),
		"next_dir": float(pick["ndir"]),
		"next_s": float(pick["ns"]),
		"next_elen": float(pick["nlen"]),
	}


static func _sample_turn_polyline(pts: Array[Vector2], cum: PackedFloat32Array, dist: float) -> Dictionary:
	var n := pts.size()
	if n < 2:
		return {"pos2": Vector2.ZERO, "fwd2": Vector2(0, -1)}
	var total := cum[n - 1]
	var d := clampf(dist, 0.0, total)
	for i in range(n - 1):
		if cum[i + 1] >= d or i == n - 2:
			var seg_l := maxf(1e-4, cum[i + 1] - cum[i])
			var f := clampf((d - cum[i]) / seg_l, 0.0, 1.0)
			var pos2 := pts[i].lerp(pts[i + 1], f)
			var d_a := (pts[i + 1] - pts[i]).normalized()
			var d_b := (pts[mini(n - 1, i + 2)] - pts[i + 1]).normalized() if i + 2 < n else d_a
			var fwd2 := d_a.lerp(d_b, f)
			if fwd2.length_squared() < 1e-6:
				fwd2 = d_a
			else:
				fwd2 = fwd2.normalized()
			return {"pos2": pos2, "fwd2": fwd2}
	return {"pos2": pts[n - 1], "fwd2": (pts[n - 1] - pts[n - 2]).normalized()}


static func _sample_lane_pose(graph: NetworkGraph, eid: int, s: float, elen: float, dir: float) -> Dictionary:
	var ed: Dictionary = graph.edges[eid]
	var safe_len := maxf(1.0, elen)
	var t := clampf(s / safe_len, 0.0, 1.0)
	var samp := graph.sample_edge(eid, t)
	# Use a 7m chord tangent across s-3.5m .. s+3.5m so internal OSM bends stay C1-smooth (zero lane-offset jump!)
	var t_b := clampf((s - 3.5) / safe_len, 0.0, 1.0)
	var t_f := clampf((s + 3.5) / safe_len, 0.0, 1.0)
	var pb3: Vector3 = graph.sample_edge(eid, t_b)["pos"]
	var pf3: Vector3 = graph.sample_edge(eid, t_f)["pos"]
	var chord := Vector2(pf3.x - pb3.x, pf3.z - pb3.z) * dir
	var fwd2: Vector2
	if chord.length_squared() > 0.04:
		fwd2 = chord.normalized()
	else:
		var fwd3: Vector3 = samp["fwd"] * dir
		fwd2 = Vector2(fwd3.x, fwd3.z)
		fwd2 = fwd2.normalized() if fwd2.length_squared() > 1e-6 else Vector2(0, -1)
	var rt2 := Vector2(-fwd2.y, fwd2.x)
	var lane_off := clampf(float(ed.get("width", 11.0)) * 0.20, 1.85, 2.35)
	var p3: Vector3 = samp["pos"]
	var pos2 := Vector2(p3.x, p3.z) + rt2 * lane_off
	return {"pos2": pos2, "fwd2": fwd2}


static func _slerp_dir2(a: Vector2, b: Vector2, weight: float) -> Vector2:
	var ang_a := atan2(a.y, a.x)
	var ang_b := atan2(b.y, b.x)
	var ang := lerp_angle(ang_a, ang_b, weight)
	return Vector2(cos(ang), sin(ang))


static func _collect_bus_obbs(buses: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for b_raw in buses:
		var b: Dictionary = b_raw
		var binfo: Dictionary = b.get("bus_info", {})
		var secs: Array = binfo.get("sections", [])
		var spec: Dictionary = b.get("spec", {})
		var hw := float(spec.get("width", 2.55)) * 0.5 + 0.14
		for si in range(secs.size()):
			var sec := secs[si] as Node3D
			if not is_instance_valid(sec):
				continue
			var tf := sec.global_transform
			var f3 := (-tf.basis.z).normalized()
			var f2 := Vector2(f3.x, f3.z)
			if f2.length_squared() < 1e-6:
				f2 = Vector2(0, -1)
			else:
				f2 = f2.normalized()
			var r2 := Vector2(-f2.y, f2.x)
			var fl := float(binfo.get("front_len", 11.5)) if si == 0 else float(binfo.get("rear_len", 7.2))
			out.append({
				"pos2": Vector2(tf.origin.x, tf.origin.z),
				"fwd2": f2,
				"rt2": r2,
				"hl": fl * 0.5 + 0.22,
				"hw": hw,
			})
	return out


func _find_forward_obstacle_gap(self_idx: int, pos2: Vector2, fwd2: Vector2, bus_obbs: Array[Dictionary]) -> float:
	var rt2 := Vector2(-fwd2.y, fwd2.x)
	var best_gap := 999.0

	# 1. Check ALL bus sections (tractor + articulated trailer, manual & AI!)
	for bo: Dictionary in bus_obbs:
		var bp: Vector2 = bo["pos2"]
		if pos2.distance_squared_to(bp) > 34.0 * 34.0:
			continue
		var bf: Vector2 = bo["fwd2"]
		var br: Vector2 = bo["rt2"]
		var bhl := float(bo["hl"])
		var bhw := float(bo["hw"])
		# Test center + 4 corners of the bus section in the car's local frame
		var min_along := 999.0
		var hits_corridor := false
		var min_lat := 999.0
		var max_lat := -999.0
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var wp := bp + br * (sx * bhw) + bf * (sz * bhl)
				var rel := wp - pos2
				var along := rel.dot(fwd2)
				var lat := rel.dot(rt2)
				min_lat = minf(min_lat, lat)
				max_lat = maxf(max_lat, lat)
				if along > -CAR_HL and along < 25.0 and absf(lat) <= CAR_HW + 0.48:
					hits_corridor = true
					min_along = minf(min_along, along)
		# Also catch a wide bus crossing perpendicularly across our nose!
		var rel_c := bp - pos2
		var c_along := rel_c.dot(fwd2)
		if not hits_corridor and c_along > 0.0 and c_along < 25.0 and min_lat <= CAR_HW + 0.35 and max_lat >= -(CAR_HW + 0.35):
			hits_corridor = true
			min_along = minf(min_along, maxf(0.0, c_along - maxf(bhw, bhl) * 0.5))
		if hits_corridor:
			best_gap = minf(best_gap, maxf(0.0, min_along - CAR_HL))

	# 2. Check ALL other traffic cars ahead
	for j in range(cars.size()):
		if j == self_idx:
			continue
		var oc: Dictionary = cars[j]
		var op: Vector2 = oc["pos2"]
		var rel := op - pos2
		if rel.length_squared() > 24.0 * 24.0:
			continue
		var along := rel.dot(fwd2)
		if along < 0.2 or along > 22.0:
			continue
		var lat := absf(rel.dot(rt2))
		if lat < CAR_HW * 2.0 + 0.45:
			best_gap = minf(best_gap, maxf(0.0, along - CAR_HL * 2.0))

	return best_gap


static func _car_overlaps_any_bus(car_pos: Vector2, car_fwd: Vector2, bus_obbs: Array[Dictionary]) -> bool:
	var car_rt := Vector2(-car_fwd.y, car_fwd.x)
	for bo: Dictionary in bus_obbs:
		var bp: Vector2 = bo["pos2"]
		var max_r := float(bo["hl"]) + CAR_HL + 2.0
		if car_pos.distance_squared_to(bp) > max_r * max_r:
			continue
		if _obb_intersects_2d(car_pos, car_rt, car_fwd, CAR_HW + 0.12, CAR_HL + 0.15, bp, bo["rt2"] as Vector2, bo["fwd2"] as Vector2, float(bo["hw"]), float(bo["hl"])):
			return true
	return false


func _car_overlaps_other_car(self_idx: int, car_pos: Vector2, car_fwd: Vector2) -> bool:
	var car_rt := Vector2(-car_fwd.y, car_fwd.x)
	for j in range(cars.size()):
		if j == self_idx:
			continue
		var oc: Dictionary = cars[j]
		var op: Vector2 = oc["pos2"]
		if car_pos.distance_squared_to(op) > 6.5 * 6.5:
			continue
		var ofwd: Vector2 = oc["fwd2"]
		var ort := Vector2(-ofwd.y, ofwd.x)
		if _obb_intersects_2d(car_pos, car_rt, car_fwd, CAR_HW + 0.08, CAR_HL + 0.08, op, ort, ofwd, CAR_HW, CAR_HL):
			return true
	return false


static func _obb_intersects_2d(
	c1: Vector2, r1: Vector2, f1: Vector2, hw1: float, hl1: float,
	c2: Vector2, r2: Vector2, f2: Vector2, hw2: float, hl2: float
) -> bool:
	var d := c2 - c1
	for ax: Vector2 in [r1, f1, r2, f2]:
		var p1 := absf(r1.dot(ax)) * hw1 + absf(f1.dot(ax)) * hl1
		var p2 := absf(r2.dot(ax)) * hw2 + absf(f2.dot(ax)) * hl2
		if absf(d.dot(ax)) >= p1 + p2:
			return false
	return true


func _query_car_signal_dist(p2: Vector2, f2: Vector2, look_m: float) -> float:
	var best := 999.0
	for nid: int in signals.keys():
		var sg: Dictionary = signals[nid]
		var sp2: Vector2 = sg["pos2"]
		var dvec := sp2 - p2
		var along := dvec.dot(f2)
		if along < 7.5 or along > look_m:
			continue
		var lat := absf(dvec.x * (-f2.y) + dvec.y * f2.x)
		if lat > 7.5:
			continue
		var axis: Vector2 = sg["axis"]
		var is_phase_a := absf(f2.dot(axis)) >= 0.65
		var code := int(sg["state_code"])
		var is_green := (code == 0) if is_phase_a else (code == 2)
		if not is_green:
			best = minf(best, along)
	return best


func query_bus_signal_ahead(pos: Vector3, fwd: Vector3, look_m: float, use_tsp: bool) -> Dictionary:
	var p2 := Vector2(pos.x, pos.z)
	var f2 := Vector2(fwd.x, fwd.z).normalized()
	for nid: int in signals.keys():
		var sg: Dictionary = signals[nid]
		var sp2: Vector2 = sg["pos2"]
		var dvec := sp2 - p2
		var along := dvec.dot(f2)
		if along < 7.0 or along > look_m:
			continue
		var lat := absf(dvec.x * (-f2.y) + dvec.y * f2.x)
		if lat > 9.5:
			continue
		var axis: Vector2 = sg["axis"]
		var is_phase_a := absf(f2.dot(axis)) >= 0.65
		var code := int(sg["state_code"])
		var is_green := (code == 0) if is_phase_a else (code == 2)
		if not is_green and use_tsp:
			# Transit Signal Priority: preempt light to green for approaching rapid bus!
			sg["timer"] = 1.0 if is_phase_a else 13.0
			sg["state_code"] = 0 if is_phase_a else 2
			_apply_signal_lamps(sg, int(sg["state_code"]))
			is_green = true
		if not is_green:
			return {"must_stop": true, "dist": along}
	return {"must_stop": false, "dist": 999.0}


func _apply_signal_lamps(sg: Dictionary, code: int) -> void:
	for h: Dictionary in sg["heads_a"]:
		(h["g"] as MeshInstance3D).material_override = _mat_grn if code == 0 else _mat_off
		(h["y"] as MeshInstance3D).material_override = _mat_yel if code == 1 else _mat_off
		(h["r"] as MeshInstance3D).material_override = _mat_red if code >= 2 else _mat_off
	for h: Dictionary in sg["heads_b"]:
		(h["g"] as MeshInstance3D).material_override = _mat_grn if code == 2 else _mat_off
		(h["y"] as MeshInstance3D).material_override = _mat_yel if code == 3 else _mat_off
		(h["r"] as MeshInstance3D).material_override = _mat_red if code <= 1 else _mat_off


func _apply_car_transform(c: Dictionary, pos2: Vector2, fwd2: Vector2) -> void:
	var n: Node3D = c["node"]
	if not is_instance_valid(n):
		return
	var y := Terrain.surface(pos2.x, pos2.y) if Terrain.active else 0.0
	var f2 := fwd2.normalized() if fwd2.length_squared() > 1e-6 else Vector2(0, -1)
	var fwd3 := Vector3(f2.x, 0.0, f2.y)
	var right3 := fwd3.cross(Vector3.UP).normalized()
	if Terrain.active:
		var yf := Terrain.surface(pos2.x + f2.x * 1.8, pos2.y + f2.y * 1.8)
		var yb := Terrain.surface(pos2.x - f2.x * 1.8, pos2.y - f2.y * 1.8)
		fwd3 = Vector3(f2.x * 3.6, yf - yb, f2.y * 3.6).normalized()
		right3 = fwd3.cross(Vector3.UP).normalized()
	var up3 := right3.cross(fwd3).normalized()
	n.transform = Transform3D(Basis(right3, up3, -fwd3), Vector3(pos2.x, y, pos2.y))
