class_name NetworkGraph
extends RefCounted

const GRID_CELL_M := 75.0
const BLD_GRID_CELL_M := 40.0
const POLE_GRID_CELL_M := 32.0
const ROUTE_SAMPLE_STEP_M := 1.0

# Graph geometry loaded from map json
var nodes: Dictionary = {} # node_id (int) -> {id, pos: Vector2, name: String}
var edges: Dictionary = {} # edge_id (int) -> {id, a, b, name, width, lanes_f, lanes_b, length, pts: Array[Vector2]}
var adj: Dictionary = {}   # node_id (int) -> Array[{to, edge_id, length, oneway_ok}]
var _edge_grid: Dictionary = {}

# Solid Building Polygon Collision Index (~50,000 Seattle OSM buildings & landmarks!)
var _bld_polys: Array[Dictionary] = [] # {poly: PackedVector2Array, min: Vector2, max: Vector2}
var _bld_grid: Dictionary = {}         # Vector2i -> Array[int] (indices into _bld_polys)
var _blocked_edges: Dictionary = {}    # edge_id -> true (OSM underpass/courtyard edges intersecting solid 3D buildings!)

# Solid Roadside Pole Collision Index (streetlamps, trees, trolley poles, traffic signal poles!)
var _static_poles: Array[Dictionary] = [] # {pos: Vector2, r: float, kind: String}
var _static_pole_grid: Dictionary = {}    # Vector2i -> Array[int]
var _dyn_poles_by_tag: Dictionary = {}    # tag (String) -> Array[Dictionary]
var _dyn_poles: Array[Dictionary] = []
var _dyn_pole_grid: Dictionary = {}       # Vector2i -> Array[int]

# Player-built bus infrastructure & bus routes
var built_bus_lanes: Dictionary = {} # edge_id (int) -> BusLaneBuilder.LaneStyle (int)
var stations: Dictionary = {}        # station_id (int) -> {id, name, edge_id, t, side, style, road_half_w, pos: Vector3, fwd: Vector3}
var lines: Dictionary = {}           # line_id (int) -> {id, name, badge, color: Color, model_key, buses_count, station_ids: Array[int], express, signal_priority}

var next_station_id := 1
var next_line_id := 1
var global_signal_priority := false

var road_edits: Array = []
var demolished_buildings: Dictionary = {}
var _base_geo: Dictionary = {}

const LINE_PALETTE: Array[Color] = [
	Color(0.84, 0.18, 0.20), # RapidRide Crimson
	Color(0.10, 0.46, 0.80), # Sound Transit Blue
	Color(0.12, 0.64, 0.46), # Metro Trolley Emerald
	Color(0.92, 0.66, 0.14), # Metro Gold
	Color(0.58, 0.32, 0.82), # Violet Express
	Color(0.14, 0.68, 0.74), # Waterfront Teal
]


func is_line_signal_priority(lid: int) -> bool:
	if global_signal_priority:
		return true
	if not lines.has(lid):
		return false
	return bool((lines[lid] as Dictionary).get("signal_priority", false))


func set_line_signal_priority(lid: int, enabled: bool) -> void:
	if lines.has(lid):
		(lines[lid] as Dictionary)["signal_priority"] = enabled


func load_from_map_data(map_data: Dictionary, use_starter: bool = false) -> void:
	nodes.clear()
	edges.clear()
	adj.clear()
	_edge_grid.clear()
	built_bus_lanes.clear()
	stations.clear()
	lines.clear()
	next_station_id = 1
	next_line_id = 1
	global_signal_priority = false

	for n_raw in map_data.get("graph_nodes", []):
		var nid := int(n_raw["id"])
		var p: Array = n_raw["pos"]
		nodes[nid] = {
			"id": nid,
			"pos": Vector2(float(p[0]), float(p[1])),
			"name": str(n_raw.get("name", "路口")),
		}
		adj[nid] = []

	for e_raw in map_data.get("graph_edges", []):
		var eid := int(e_raw["id"])
		var a := int(e_raw["a"])
		var b := int(e_raw["b"])
		var pts2: Array[Vector2] = []
		for rp in e_raw.get("pts", []):
			pts2.append(Vector2(float(rp[0]), float(rp[1])))
		var elen := float(e_raw.get("length", 20.0))
		var lf := int(e_raw.get("lanes_f", 1))
		var lb := int(e_raw.get("lanes_b", 1))
		edges[eid] = {
			"id": eid,
			"a": a,
			"b": b,
			"name": str(e_raw.get("name", "Street")),
			"width": float(e_raw.get("width", 12.0)),
			"lanes_f": lf,
			"lanes_b": lb,
			"length": elen,
			"pts": pts2,
		}
		if bool(e_raw.get("bridge", false)):
			edges[eid]["bridge"] = true
		if adj.has(a):
			adj[a].append({"to": b, "edge_id": eid, "length": elen, "allowed": lf > 0 or lb == 0})
		if adj.has(b):
			adj[b].append({"to": a, "edge_id": eid, "length": elen, "allowed": lb > 0 or lf == 0})
		_insert_edge_into_grid(eid, pts2)

	_base_geo = {"nodes": nodes.duplicate(true), "edges": edges.duplicate(true), "adj": adj.duplicate(true)}
	road_edits.clear()
	demolished_buildings.clear()
	_build_building_collision_index(map_data.get("buildings", []))
	_mark_building_blocked_edges()
	_build_static_pole_index(map_data.get("streetlamps", []), map_data.get("trees", []))

	if use_starter:
		seed_seattle_demo_bus_network()


func clear_player_network() -> void:
	built_bus_lanes.clear()
	stations.clear()
	lines.clear()
	road_edits.clear()
	demolished_buildings.clear()
	next_station_id = 1
	next_line_id = 1


# Authentic Seattle 3-Line Demo Bus Network (RapidRide E Articulated + ST 512 Double-Decker + Route 7 Trolleybus!)
func seed_seattle_demo_bus_network() -> void:
	clear_player_network()
	if edges.is_empty():
		return

	# Find reliable road edges near Seattle's iconic landmarks!
	var stop_targets := [
		{"name": "Westlake Center · 西湖中心", "xz": Vector2(-132.0, 565.0), "style": BusStopBuilder.StopStyle.RAPIDRIDE_BRT},
		{"name": "Amazon Spheres · 亚马逊球体", "xz": Vector2(-120.0, 260.0), "style": BusStopBuilder.StopStyle.RAPIDRIDE_BRT},
		{"name": "Denny Park · 丹尼公园", "xz": Vector2(-145.0, -70.0), "style": BusStopBuilder.StopStyle.RAPIDRIDE_BRT},
		{"name": "South Lake Union · 联合湖南岸", "xz": Vector2(-115.0, -445.0), "style": BusStopBuilder.StopStyle.HUB_DUAL},
		{"name": "Space Needle · 太空针塔", "xz": Vector2(-820.0, -200.0), "style": BusStopBuilder.StopStyle.RAPIDRIDE_BRT},
		{"name": "Seattle Center / MoPOP · 音乐博物馆", "xz": Vector2(-730.0, -340.0), "style": BusStopBuilder.StopStyle.STANDARD},
		{"name": "Belltown · 贝尔敦大道", "xz": Vector2(-530.0, 350.0), "style": BusStopBuilder.StopStyle.STANDARD},
		{"name": "Pike Place Market · 派克市场", "xz": Vector2(-240.0, 960.0), "style": BusStopBuilder.StopStyle.HUB_DUAL},
		{"name": "Waterfront & Great Wheel · 滨海摩天轮", "xz": Vector2(-280.0, 1260.0), "style": BusStopBuilder.StopStyle.STANDARD},
	]

	var sids: Array[int] = []
	for st_t: Dictionary in stop_targets:
		var best := find_nearest_edge(st_t["xz"] as Vector2, 160.0)
		if best.is_empty():
			continue
		var sid := add_bus_stop(int(best["edge_id"]), float(best["t"]), 1, int(st_t["style"]), str(st_t["name"]))
		if sid > 0:
			sids.append(sid)

	if sids.size() < 4:
		return

	# Line 1: RapidRide E (Westlake -> Amazon Spheres -> Denny Park -> SLU -> Westlake loop) with Red Bus-Only Lanes!
	var l1_stops: Array[int] = [sids[0], sids[1], sids[2], sids[3], sids[0]]
	_paint_bus_lanes_between(l1_stops, BusLaneBuilder.LaneStyle.RED_BUS_LANE)
	add_line("RapidRide E · 西湖—联合湖快速线", "E", "new-flyer-xd60", 3, l1_stops, true, true, LINE_PALETTE[0])

	# Line 2: ST Express 512 Double-Decker (Westlake -> Belltown -> Space Needle -> MoPOP -> Denny Park -> Westlake)
	if sids.size() >= 7:
		var l2_stops: Array[int] = [sids[0], sids[6], sids[4], sids[5], sids[2], sids[0]]
		_paint_bus_lanes_between([sids[4], sids[5]], BusLaneBuilder.LaneStyle.GREEN_BUS_LANE)
		add_line("512路 · 太空针双层观光快线", "512", "adl-enviro500", 2, l2_stops, false, true, LINE_PALETTE[1])

	# Line 3: Route 7 Electric Trolleybus (Westlake -> Pike Place Market -> Waterfront -> Westlake) with Overhead Twin Wires!
	if sids.size() >= 9:
		var l3_stops: Array[int] = [sids[0], sids[7], sids[8], sids[0]]
		_paint_bus_lanes_between(l3_stops, BusLaneBuilder.LaneStyle.TROLLEY_WIRE)
		add_line("7路 · 派克市场无轨电车线", "7", "new-flyer-xt40", 2, l3_stops, false, false, LINE_PALETTE[2])


func _paint_bus_lanes_between(stop_ids: Array[int], lane_style: int) -> void:
	for i in range(stop_ids.size() - 1):
		var a_id := stop_ids[i]
		var b_id := stop_ids[i + 1]
		if not stations.has(a_id) or not stations.has(b_id):
			continue
		var ea := int(stations[a_id]["edge_id"])
		var eb := int(stations[b_id]["edge_id"])
		var path := find_edge_path_between_stops(a_id, b_id)
		for eid: int in path:
			if not built_bus_lanes.has(eid):
				built_bus_lanes[eid] = lane_style
		if not built_bus_lanes.has(ea):
			built_bus_lanes[ea] = lane_style
		if not built_bus_lanes.has(eb):
			built_bus_lanes[eb] = lane_style


func set_bus_lane(eid: int, style: int) -> bool:
	if not edges.has(eid):
		return false
	built_bus_lanes[eid] = clampi(style, 0, 3)
	return true


func remove_bus_lane(eid: int) -> bool:
	if built_bus_lanes.has(eid):
		built_bus_lanes.erase(eid)
		return true
	return false


func add_bus_stop(eid: int, t_val: float, side: int = 1, style: int = BusStopBuilder.StopStyle.RAPIDRIDE_BRT, custom_name: String = "") -> int:
	if not edges.has(eid):
		return -1
	var tc := clampf(t_val, 0.16, 0.84)
	var samp := sample_edge(eid, tc)
	var ed: Dictionary = edges[eid]
	var sid := next_station_id
	next_station_id += 1
	var nm := custom_name if not custom_name.is_empty() else ("%s 站" % str(ed.get("name", "Bus Stop")))
	stations[sid] = {
		"id": sid,
		"name": nm,
		"edge_id": eid,
		"t": tc,
		"side": 1 if side >= 0 else -1,
		"style": clampi(style, 0, 2),
		"road_half_w": float(ed.get("width", 12.0)) * 0.5,
		"pos": samp["pos"],
		"fwd": samp["fwd"],
	}
	return sid


func remove_bus_stop(sid: int) -> bool:
	if not stations.has(sid):
		return false
	stations.erase(sid)
	var dead_lines: Array[int] = []
	for lid: int in lines.keys():
		var ln: Dictionary = lines[lid]
		var sids: Array = ln["station_ids"]
		var kept: Array[int] = []
		for s in sids:
			if int(s) != sid:
				kept.append(int(s))
		if kept.size() < 2:
			dead_lines.append(lid)
		else:
			ln["station_ids"] = kept
	for dl in dead_lines:
		lines.erase(dl)
	return true


func add_line(
	line_name: String,
	badge: String,
	model_key: String,
	buses_count: int,
	station_ids: Array[int],
	express: bool = false,
	signal_priority: bool = false,
	color_override: Color = Color(-1, 0, 0)
) -> int:
	if station_ids.size() < 2:
		return -1
	var lid := next_line_id
	next_line_id += 1
	var col := color_override if color_override.r >= 0.0 else LINE_PALETTE[(lid - 1) % LINE_PALETTE.size()]
	lines[lid] = {
		"id": lid,
		"name": line_name,
		"badge": badge if not badge.is_empty() else str(lid),
		"color": col,
		"model_key": model_key,
		"buses_count": clampi(buses_count, 1, 12),
		"station_ids": station_ids.duplicate(),
		"express": express,
		"signal_priority": signal_priority,
	}
	return lid


func update_line(
	lid: int,
	line_name: String,
	badge: String,
	model_key: String,
	buses_count: int,
	station_ids: Array[int],
	express: bool = false,
	signal_priority: bool = false
) -> bool:
	if not lines.has(lid) or station_ids.size() < 2:
		return false
	var ln: Dictionary = lines[lid]
	ln["name"] = line_name
	ln["badge"] = badge if not badge.is_empty() else str(lid)
	ln["model_key"] = model_key
	ln["buses_count"] = clampi(buses_count, 1, 12)
	ln["station_ids"] = station_ids.duplicate()
	ln["express"] = express
	ln["signal_priority"] = signal_priority
	return true


func remove_line(lid: int) -> void:
	lines.erase(lid)


func export_state() -> Dictionary:
	var lane_arr: Array = []
	for eid: int in built_bus_lanes.keys():
		lane_arr.append({"edge_id": eid, "style": int(built_bus_lanes[eid])})
	var st_arr: Array = []
	for sid: int in stations.keys():
		var st: Dictionary = stations[sid]
		st_arr.append({
			"id": sid,
			"name": st["name"],
			"edge_id": st["edge_id"],
			"t": st["t"],
			"side": st["side"],
			"style": int(st.get("style", BusStopBuilder.StopStyle.RAPIDRIDE_BRT)),
		})
	var ln_arr: Array = []
	for lid: int in lines.keys():
		var ln: Dictionary = lines[lid]
		var c: Color = ln["color"]
		ln_arr.append({
			"id": lid,
			"name": ln["name"],
			"badge": str(ln.get("badge", str(lid))),
			"color": [c.r, c.g, c.b],
			"model_key": ln["model_key"],
			"buses_count": int(ln.get("buses_count", 2)),
			"station_ids": ln["station_ids"],
			"express": bool(ln.get("express", false)),
			"signal_priority": bool(ln.get("signal_priority", false)),
		})
	return {
		"bus_lanes": lane_arr,
		"stations": st_arr,
		"lines": ln_arr,
		"global_signal_priority": global_signal_priority,
	}


func import_state(state: Dictionary) -> void:
	clear_player_network()
	global_signal_priority = bool(state.get("global_signal_priority", false))
	for bl in state.get("bus_lanes", []):
		var eid := int(bl["edge_id"])
		if edges.has(eid):
			built_bus_lanes[eid] = clampi(int(bl.get("style", 0)), 0, 3)
	for s_item in state.get("stations", []):
		var eid := int(s_item["edge_id"])
		if not edges.has(eid):
			continue
		var sid := int(s_item["id"])
		var tc := clampf(float(s_item.get("t", 0.5)), 0.16, 0.84)
		var samp := sample_edge(eid, tc)
		stations[sid] = {
			"id": sid,
			"name": str(s_item.get("name", "公交站 %d" % sid)),
			"edge_id": eid,
			"t": tc,
			"side": 1 if int(s_item.get("side", 1)) >= 0 else -1,
			"style": clampi(int(s_item.get("style", BusStopBuilder.StopStyle.RAPIDRIDE_BRT)), 0, 2),
			"road_half_w": float((edges[eid] as Dictionary).get("width", 12.0)) * 0.5,
			"pos": samp["pos"],
			"fwd": samp["fwd"],
		}
		next_station_id = maxi(next_station_id, sid + 1)
	for l_item in state.get("lines", []):
		var lid := int(l_item["id"])
		var sids: Array[int] = []
		for raw_sid in l_item.get("station_ids", []):
			if stations.has(int(raw_sid)):
				sids.append(int(raw_sid))
		if sids.size() < 2:
			continue
		var ca: Array = l_item.get("color", [0.84, 0.18, 0.20])
		lines[lid] = {
			"id": lid,
			"name": str(l_item.get("name", "Bus %d" % lid)),
			"badge": str(l_item.get("badge", str(lid))),
			"color": Color(float(ca[0]), float(ca[1]), float(ca[2])),
			"model_key": str(l_item.get("model_key", "new-flyer-xd40")),
			"buses_count": clampi(int(l_item.get("buses_count", 2)), 1, 12),
			"station_ids": sids,
			"express": bool(l_item.get("express", false)),
			"signal_priority": bool(l_item.get("signal_priority", false)),
		}
		next_line_id = maxi(next_line_id, lid + 1)


# =========================================================================
# SPATIAL QUERIES & DIJKSTRA ROAD PATHFINDING (ALL STREETS DRIVABLE!)
# =========================================================================

func _insert_edge_into_grid(eid: int, pts: Array[Vector2]) -> void:
	var seen := {}
	for p: Vector2 in pts:
		var ck := Vector2i(int(floor(p.x / GRID_CELL_M)), int(floor(p.y / GRID_CELL_M)))
		if not seen.has(ck):
			seen[ck] = true
			if not _edge_grid.has(ck):
				_edge_grid[ck] = []
			(_edge_grid[ck] as Array).append(eid)


func sample_edge(eid: int, t: float) -> Dictionary:
	if not edges.has(eid):
		return {"pos": Vector3.ZERO, "fwd": Vector3.FORWARD}
	var pts: Array = edges[eid]["pts"]
	var total := 0.0
	var lens: Array[float] = []
	for i in range(pts.size() - 1):
		var seg_l := (pts[i] as Vector2).distance_to(pts[i + 1] as Vector2)
		lens.append(seg_l)
		total += seg_l
	var target := clampf(t, 0.0, 1.0) * total
	var acc := 0.0
	for i in range(lens.size()):
		if acc + lens[i] >= target or i == lens.size() - 1:
			var f := clampf((target - acc) / maxf(0.001, lens[i]), 0.0, 1.0)
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var p2 := a.lerp(b, f)
			var d2 := (b - a).normalized()
			var y := Terrain.surface(p2.x, p2.y) if Terrain.active else 0.0
			return {
				"pos": Vector3(p2.x, y, p2.y),
				"fwd": Vector3(d2.x, 0.0, d2.y),
			}
		acc += lens[i]
	return {"pos": Vector3.ZERO, "fwd": Vector3.FORWARD}


func find_nearest_edge(xz: Vector2, max_dist: float = 40.0) -> Dictionary:
	var ck := Vector2i(int(floor(xz.x / GRID_CELL_M)), int(floor(xz.y / GRID_CELL_M)))
	var r_cells := maxi(1, int(ceil(max_dist / GRID_CELL_M)))
	var best_eid := -1
	var best_d2 := max_dist * max_dist
	var best_t := 0.5
	var best_side := 1
	var checked := {}
	for dx in range(-r_cells, r_cells + 1):
		for dz in range(-r_cells, r_cells + 1):
			for eid_raw in _edge_grid.get(ck + Vector2i(dx, dz), []):
				var eid := int(eid_raw)
				if checked.has(eid) or _blocked_edges.has(eid):
					continue
				checked[eid] = true
				var ed: Dictionary = edges[eid]
				var pts: Array = ed["pts"]
				var total := maxf(0.1, float(ed["length"]))
				var acc := 0.0
				for i in range(pts.size() - 1):
					var a: Vector2 = pts[i]
					var b: Vector2 = pts[i + 1]
					var ab := b - a
					var l2 := ab.length_squared()
					if l2 < 1e-6:
						continue
					var seg_l := sqrt(l2)
					var u := clampf((xz - a).dot(ab) / l2, 0.0, 1.0)
					var proj := a + ab * u
					var d2 := xz.distance_squared_to(proj)
					if d2 < best_d2:
						best_d2 = d2
						best_eid = eid
						best_t = clampf((acc + u * seg_l) / total, 0.0, 1.0)
						var right2 := Vector2(-ab.y, ab.x)
						best_side = 1 if (xz - proj).dot(right2) >= 0.0 else -1
					acc += seg_l
	if best_eid < 0:
		return {}
	return {"edge_id": best_eid, "t": best_t, "dist": sqrt(best_d2), "side": best_side}


func find_nearest_node(xz: Vector2, max_dist: float = 35.0) -> int:
	var best_nid := -1
	var best_d2 := max_dist * max_dist
	for nid: int in nodes.keys():
		var p: Vector2 = nodes[nid]["pos"]
		var d2 := xz.distance_squared_to(p)
		if d2 < best_d2:
			best_d2 = d2
			best_nid = nid
	return best_nid


func find_nearest_station(xz: Vector2, max_dist: float = 32.0) -> int:
	var best_sid := -1
	var best_d2 := max_dist * max_dist
	for sid: int in stations.keys():
		var p3: Vector3 = stations[sid]["pos"]
		var d2 := xz.distance_squared_to(Vector2(p3.x, p3.z))
		if d2 < best_d2:
			best_d2 = d2
			best_sid = sid
	return best_sid


func find_road_node_path(start_nid: int, end_nid: int) -> Array[int]:
	if start_nid == end_nid:
		return [start_nid]
	if not adj.has(start_nid) or not adj.has(end_nid):
		return []
	var dist := {start_nid: 0.0}
	var prev := {}
	# Simple binary min-heap for fast Dijkstra over 6,059 Seattle nodes!
	var heap: Array = [[0.0, start_nid]]
	var visited := {}
	var end_pos: Vector2 = nodes[end_nid]["pos"]

	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var u := int(top[1])
		if visited.has(u):
			continue
		visited[u] = true
		if u == end_nid:
			break
		var du := float(dist[u])
		for nb: Dictionary in adj.get(u, []):
			var v := int(nb["to"])
			if visited.has(v):
				continue
			var eid := int(nb["edge_id"])
			if _blocked_edges.has(eid):
				continue
			var w := float(nb["length"])
			# Prefer dedicated bus lanes and legal one-way travel direction
			if built_bus_lanes.has(eid):
				w *= 0.76
			if not bool(nb.get("allowed", true)):
				w *= 2.4 # Allow fallback if one-way dead-end, but strongly prefer legal direction
			var nd := du + w
			if nd < float(dist.get(v, 1e12)):
				dist[v] = nd
				prev[v] = u
				var h := (nodes[v]["pos"] as Vector2).distance_to(end_pos) * 0.72
				_heap_push(heap, [nd + h, v])

	if not prev.has(end_nid):
		return []
	var out: Array[int] = []
	var cur := end_nid
	while cur != start_nid:
		out.append(cur)
		cur = int(prev[cur])
	out.append(start_nid)
	out.reverse()
	return out


func find_edge_path_between_nodes(start_nid: int, end_nid: int) -> Array[int]:
	var npath := find_road_node_path(start_nid, end_nid)
	var epath: Array[int] = []
	for i in range(npath.size() - 1):
		var eid := _find_edge_between(npath[i], npath[i + 1])
		if eid >= 0:
			epath.append(eid)
	return epath


func find_edge_path_between_stops(sid_a: int, sid_b: int) -> Array[int]:
	if not stations.has(sid_a) or not stations.has(sid_b):
		return []
	var ea := int(stations[sid_a]["edge_id"])
	var eb := int(stations[sid_b]["edge_id"])
	if ea == eb:
		return [ea]
	var na := int(edges[ea]["b"])
	var nb := int(edges[eb]["a"])
	var res := find_edge_path_between_nodes(na, nb)
	if res.is_empty():
		res = find_edge_path_between_nodes(int(edges[ea]["a"]), int(edges[eb]["b"]))
	return res


func _find_edge_between(u: int, v: int) -> int:
	for nb: Dictionary in adj.get(u, []):
		if int(nb["to"]) == v:
			return int(nb["edge_id"])
	return -1


func _edge_dir_at_end(eid: int, forward: bool, at_exit: bool) -> Vector2:
	var ed: Dictionary = edges[eid]
	var pts: Array = ed["pts"]
	if pts.size() < 2:
		return Vector2(0, -1)
	var d: Vector2
	if forward:
		d = ((pts[pts.size() - 1] as Vector2) - (pts[pts.size() - 2] as Vector2)) if at_exit else ((pts[1] as Vector2) - (pts[0] as Vector2))
	else:
		d = ((pts[0] as Vector2) - (pts[1] as Vector2)) if at_exit else ((pts[pts.size() - 2] as Vector2) - (pts[pts.size() - 1] as Vector2))
	return d.normalized() if d.length_squared() > 1e-6 else Vector2(0, -1)


func find_directed_edge_path(
	start_eid: int,
	start_fwd: bool,
	end_eid: int,
	end_fwd_constraint: int = 0, # 0 = any, +1 = must arrive forward, -1 = must arrive reverse
	is_artic: bool = false
) -> Dictionary:
	if not edges.has(start_eid) or not edges.has(end_eid):
		return {}
	var start_sk := start_eid * 2 + (1 if start_fwd else 0)
	var end_ed: Dictionary = edges[end_eid]
	var end_pts: Array = end_ed["pts"]
	var end_mid: Vector2 = end_pts[end_pts.size() / 2]

	var dist := {start_sk: 0.0}
	var prev := {}
	var heap: Array = [[0.0, start_sk]]
	var visited := {}
	var goal_sk := -1

	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var sk := int(top[1])
		if visited.has(sk):
			continue
		visited[sk] = true

		var u_eid := sk >> 1
		var u_fwd := (sk & 1) == 1
		var du := float(dist[sk])

		# Check if we reached target edge (must have moved at least 1 step if start_eid == end_eid)
		if u_eid == end_eid and (prev.has(sk) or start_eid != end_eid):
			var dir_ok := (end_fwd_constraint == 0) or (end_fwd_constraint > 0 and u_fwd) or (end_fwd_constraint < 0 and not u_fwd)
			if dir_ok:
				goal_sk = sk
				break

		var u_ed: Dictionary = edges[u_eid]
		var v_node := int(u_ed["b"]) if u_fwd else int(u_ed["a"])
		var arr_dir := _edge_dir_at_end(u_eid, u_fwd, true)
		var nbs: Array = adj.get(v_node, [])
		var u_w := float(u_ed.get("width", 12.0))

		for nb_raw in nbs:
			var nb: Dictionary = nb_raw
			var neid := int(nb["edge_id"])
			if _blocked_edges.has(neid):
				continue
			var ned: Dictionary = edges[neid]
			var nfwd := (int(ned["a"]) == v_node)
			var nsk := neid * 2 + (1 if nfwd else 0)
			if visited.has(nsk):
				continue

			var dep_dir := _edge_dir_at_end(neid, nfwd, false)
			var dot_v := arr_dir.dot(dep_dir)
			var cross_z := arr_dir.x * dep_dir.y - arr_dir.y * dep_dir.x
			var n_w := float(ned.get("width", 12.0))

			# Realistic transit turn & U-turn penalties (articulated buses NEVER U-turn mid-street!)
			var turn_pen := 0.0
			var is_uturn := (neid == u_eid) or (dot_v < -0.70)
			if is_uturn:
				if nbs.size() <= 1:
					turn_pen = 450.0 # Only dead-end cul-de-sac fallback
				elif is_artic:
					# Articulated buses may ONLY U-turn at major >=4-way boulevards (>=15m), still heavily penalized!
					if nbs.size() < 4 or maxf(u_w, n_w) < 15.0:
						continue
					turn_pen = 1600.0
				else:
					if nbs.size() < 3 or maxf(u_w, n_w) < 12.0:
						turn_pen = 2200.0
					else:
						turn_pen = 1100.0
			elif dot_v < -0.35:
				# Acute >110 deg diagonal hairpin (e.g. Westlake Ave triangle): 60ft articulated bus avoids!
				turn_pen = 1650.0 if is_artic else 480.0
			elif dot_v < -0.16:
				# Moderately acute 99-110 deg corner: strongly prefer clean <=95 deg orthogonal intersections
				turn_pen = 720.0 if is_artic else 190.0
			elif dot_v < 0.25:
				turn_pen = 14.0 if cross_z >= 0.0 else 28.0 # Prefer smooth right-hand block turns
			elif dot_v < 0.72:
				turn_pen = 5.0

			var w := float(nb["length"])
			if built_bus_lanes.has(neid):
				w *= 0.76
			if not bool(nb.get("allowed", true)):
				w *= 2.4
			var nd := du + w + turn_pen
			if nd < float(dist.get(nsk, 1e12)):
				dist[nsk] = nd
				prev[nsk] = sk
				var exit_n := int(ned["b"]) if nfwd else int(ned["a"])
				var h := (nodes[exit_n]["pos"] as Vector2).distance_to(end_mid) * 0.65
				_heap_push(heap, [nd + h, nsk])

	if goal_sk < 0:
		return {}
	var steps: Array[Dictionary] = []
	var cur := goal_sk
	while true:
		steps.append({"edge_id": cur >> 1, "forward": (cur & 1) == 1})
		if cur == start_sk or not prev.has(cur):
			break
		cur = int(prev[cur])
	steps.reverse()
	return {"steps": steps, "cost": float(dist[goal_sk]), "end_fwd": (goal_sk & 1) == 1}


func _append_edge_subpoly(out: Array[Vector2], eid: int, forward: bool, t_from: float, t_to: float) -> void:
	var ed: Dictionary = edges[eid]
	var pts: Array = ed["pts"]
	if pts.size() < 2:
		return
	var total := maxf(0.1, float(ed["length"]))
	var ordered: Array[Vector2] = []
	if forward:
		for p in pts:
			ordered.append(p as Vector2)
	else:
		for i in range(pts.size() - 1, -1, -1):
			ordered.append(pts[i] as Vector2)
	var d0 := clampf(t_from, 0.0, 1.0) * total
	var d1 := clampf(t_to, 0.0, 1.0) * total
	if d1 < d0:
		var tmp := d0; d0 = d1; d1 = tmp
	var acc := 0.0
	for i in range(ordered.size() - 1):
		var a := ordered[i]
		var b := ordered[i + 1]
		var sl := a.distance_to(b)
		if sl < 1e-4:
			continue
		var seg0 := acc
		var seg1 := acc + sl
		if seg1 >= d0 and seg0 <= d1:
			var f0 := clampf((maxf(d0, seg0) - seg0) / sl, 0.0, 1.0)
			var f1 := clampf((minf(d1, seg1) - seg0) / sl, 0.0, 1.0)
			var pa := a.lerp(b, f0)
			var pb := a.lerp(b, f1)
			if out.is_empty() or out[out.size() - 1].distance_squared_to(pa) > 0.35 * 0.35:
				out.append(pa)
			if out.is_empty() or out[out.size() - 1].distance_squared_to(pb) > 0.35 * 0.35:
				out.append(pb)
		acc = seg1


# =========================================================================
# COMPILE SMOOTH RIGHT-HAND-LANE NO-U-TURN BUS ROUTE CURVE
# =========================================================================

func compile_line_route(ln: Dictionary) -> Dictionary:
	var sids: Array = ln.get("station_ids", [])
	if sids.size() < 2:
		return {}
	var is_loop := (sids.size() >= 3 and int(sids[0]) == int(sids[sids.size() - 1]))
	var model_key := str(ln.get("model_key", ""))
	var is_artic := model_key in ["new-flyer-xd60", "new-flyer-xt60", "mercedes-citaro-g"]

	# Build full stop sequence: if not closed loop, append reverse return leg so bus always runs a continuous right-hand-lane circuit!
	var seq_sids: Array[int] = []
	for s in sids:
		seq_sids.append(int(s))
	if not is_loop:
		for i in range(sids.size() - 2, -1, -1):
			seq_sids.append(int(sids[i]))

	# Try BOTH initial travel directions at stop 0 and choose the continuous no-U-turn circuit with minimum cost!
	var best_pts2: Array[Vector2] = []
	var best_stop_targets: Array[Dictionary] = []
	var best_edge_ids: Array[int] = []
	var best_total_cost := 1e14

	for init_fwd_i: int in [1, 0]:
		var init_fwd: bool = (init_fwd_i == 1)
		var cur_fwd: bool = init_fwd
		var cand_pts2: Array[Vector2] = []
		var cand_stops: Array[Dictionary] = []
		var cand_edges: Array[int] = []
		var cand_cost := 0.0
		var ok := true

		for leg_i in range(seq_sids.size() - 1):
			var sid_a := seq_sids[leg_i]
			var sid_b := seq_sids[leg_i + 1]
			if not stations.has(sid_a) or not stations.has(sid_b):
				continue
			var st_a: Dictionary = stations[sid_a]
			var st_b: Dictionary = stations[sid_b]
			var ea := int(st_a["edge_id"])
			var eb := int(st_b["edge_id"])
			var ta := float(st_a["t"])
			var tb := float(st_b["t"])
			var ta_dir := ta if cur_fwd else (1.0 - ta)

			# On the closing leg back to stop 0, enforce arriving in init_fwd so the loop closes with ZERO U-turn!
			var end_constraint := (1 if init_fwd else -1) if (leg_i == seq_sids.size() - 2) else 0
			var leg_pts2: Array[Vector2] = []

			if ea == eb and (end_constraint == 0 or (end_constraint > 0) == cur_fwd):
				var tb_dir := tb if cur_fwd else (1.0 - tb)
				if tb_dir > ta_dir + 0.02:
					_append_edge_subpoly(leg_pts2, ea, cur_fwd, ta_dir, tb_dir)
					cand_edges.append(ea)
					cand_cost += float(edges[ea]["length"]) * (tb_dir - ta_dir)
				else:
					var res_same := find_directed_edge_path(ea, cur_fwd, eb, end_constraint, is_artic)
					if res_same.is_empty():
						ok = false; break
					var steps: Array = res_same["steps"]
					cand_cost += float(res_same["cost"])
					var end_f := bool(res_same["end_fwd"])
					_emit_directed_steps(leg_pts2, cand_edges, steps, ta_dir, tb if end_f else (1.0 - tb))
					cur_fwd = end_f
			else:
				var res := find_directed_edge_path(ea, cur_fwd, eb, end_constraint, is_artic)
				if res.is_empty():
					# Fallback without end constraint if strict loop closure unavailable
					res = find_directed_edge_path(ea, cur_fwd, eb, 0, is_artic)
				if res.is_empty():
					ok = false; break
				var steps: Array = res["steps"]
				cand_cost += float(res["cost"])
				var end_f := bool(res["end_fwd"])
				_emit_directed_steps(leg_pts2, cand_edges, steps, ta_dir, tb if end_f else (1.0 - tb))
				cur_fwd = end_f

			if leg_pts2.size() < 2:
				continue
			cand_stops.append({
				"station_id": sid_a,
				"name": str(st_a["name"]),
				"pos2": leg_pts2[0],
			})
			for p2: Vector2 in leg_pts2:
				if cand_pts2.is_empty() or cand_pts2[cand_pts2.size() - 1].distance_squared_to(p2) > 1.0 * 1.0:
					cand_pts2.append(p2)

		if ok and cand_pts2.size() >= 4 and cand_cost < best_total_cost:
			best_total_cost = cand_cost
			best_pts2 = cand_pts2
			best_stop_targets = cand_stops
			best_edge_ids = cand_edges

	if best_pts2.size() < 4:
		return {}

	# 1. Simplify micro-kinks, resample uniformly along the guaranteed-clear road centerline,
	#    apply authentic wide-intersection bus corner smoothing (tapering right-lane offset inside right turns
	#    like a real 60ft bus driver so the rear axle never jumps the curb or clips corner buildings!).
	var simp_pts := _simplify_closed_polyline(best_pts2)
	var smooth_pts2 := _build_smooth_bus_lane_loop(simp_pts, is_artic)

	var raw_pts: Array[Vector3] = []
	for p2: Vector2 in smooth_pts2:
		var y := Terrain.surface(p2.x, p2.y) if Terrain.active else 0.0
		var v3 := Vector3(p2.x, y, p2.y)
		if raw_pts.is_empty() or raw_pts[raw_pts.size() - 1].distance_squared_to(v3) > 1.2 * 1.2:
			raw_pts.append(v3)

	if raw_pts.size() < 4:
		return {}

	var curve := _create_filleted_bus_curve(raw_pts)
	var total_len := curve.get_baked_length()
	if total_len < 15.0:
		return {}

	# Map each stop accurately onto the compiled curve offset `s`
	var stops: Array[Dictionary] = []
	var used_s := -999.0
	for st_t: Dictionary in best_stop_targets:
		var p2: Vector2 = st_t["pos2"]
		var q3 := Vector3(p2.x, Terrain.surface(p2.x, p2.y) if Terrain.active else 0.0, p2.y)
		var best_s := curve.get_closest_offset(q3)
		if absf(best_s - used_s) > 4.0:
			stops.append({
				"station_id": int(st_t["station_id"]),
				"name": str(st_t["name"]),
				"offset": best_s,
			})
			used_s = best_s

	# Precompute curvature & realistic bus turning speed profile every ROUTE_SAMPLE_STEP_M along the route
	var n_samp := maxi(4, int(ceil(total_len / ROUTE_SAMPLE_STEP_M)))
	var speed_limits := PackedFloat32Array()
	var curve_signs := PackedFloat32Array()
	speed_limits.resize(n_samp)
	curve_signs.resize(n_samp)
	for i in range(n_samp):
		var sc := float(i) * ROUTE_SAMPLE_STEP_M
		var f0 := BusLaneBuilder.sample_track_frame(curve, sc - 4.0, total_len, true)
		var f1 := BusLaneBuilder.sample_track_frame(curve, sc + 4.0, total_len, true)
		var d0 := Vector2(-f0.basis.z.x, -f0.basis.z.z).normalized()
		var d1 := Vector2(-f1.basis.z.x, -f1.basis.z.z).normalized()
		var cross_z := d0.x * d1.y - d0.y * d1.x # + right turn, - left turn in XZ
		var ang := acos(clampf(d0.dot(d1), -1.0, 1.0))
		var curv := ang / 8.0
		curve_signs[i] = clampf(cross_z * 2.2, -1.0, 1.0)
		var lim := 48.0
		if curv > 0.065:
			lim = 18.0 if is_artic else 22.0
		elif curv > 0.038:
			lim = 26.0
		elif curv > 0.018:
			lim = 36.0
		speed_limits[i] = lim

	return {
		"curve": curve,
		"length": total_len,
		"is_loop": true,
		"stops": stops,
		"speed_limits_kmh": speed_limits,
		"curve_signs": curve_signs,
		"edge_ids": best_edge_ids,
	}


func _emit_directed_steps(out: Array[Vector2], edge_collector: Array[int], steps: Array, t_start_dir: float, t_end_dir: float) -> void:
	var n := steps.size()
	for i in range(n):
		var stp: Dictionary = steps[i]
		var eid := int(stp["edge_id"])
		var fwd := bool(stp["forward"])
		edge_collector.append(eid)
		var t0 := t_start_dir if i == 0 else 0.0
		var t1 := t_end_dir if i == n - 1 else 1.0
		_append_edge_subpoly(out, eid, fwd, t0, t1)


static func _simplify_closed_polyline(pts: Array[Vector2]) -> Array[Vector2]:
	var clean: Array[Vector2] = []
	for p: Vector2 in pts:
		if clean.is_empty() or clean[clean.size() - 1].distance_squared_to(p) > 1.6 * 1.6:
			clean.append(p)
	while clean.size() > 3 and clean[0].distance_squared_to(clean[clean.size() - 1]) < 1.6 * 1.6:
		clean.pop_back()
	# Remove tiny nearly-collinear vertices along straight avenues so corner fillets can use full block lengths!
	var out: Array[Vector2] = []
	var n := clean.size()
	for i in range(n):
		var pp := clean[(i - 1 + n) % n]
		var pc := clean[i]
		var pn := clean[(i + 1) % n]
		var d0 := (pc - pp).normalized()
		var d1 := (pn - pc).normalized()
		if d0.dot(d1) > 0.996 and pp.distance_to(pn) < 42.0:
			continue
		out.append(pc)
	return out if out.size() >= 4 else clean


static func _offset_closed_polyline_right_lane(pts: Array[Vector2], right_off: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var n := pts.size()
	if n < 3:
		return pts.duplicate()
	for i in range(n):
		var p_prev := pts[(i - 1 + n) % n]
		var p_curr := pts[i]
		var p_next := pts[(i + 1) % n]
		var d0 := p_curr - p_prev
		var d1 := p_next - p_curr
		if d0.length_squared() < 1e-4 or d1.length_squared() < 1e-4:
			out.append(p_curr)
			continue
		d0 = d0.normalized()
		d1 = d1.normalized()
		var r0 := Vector2(-d0.y, d0.x)
		var r1 := Vector2(-d1.y, d1.x)
		var miter := r0 + r1
		var ml := miter.length()
		if ml < 0.25:
			out.append(p_curr + r0 * right_off)
		else:
			miter /= ml
			var denom := maxf(0.68, miter.dot(r0))
			var scale_m := clampf(right_off / denom, right_off * 0.85, right_off * 1.42)
			out.append(p_curr + miter * scale_m)
	return out


func _build_smooth_bus_lane_loop(center_pts: Array[Vector2], is_artic: bool) -> Array[Vector2]:
	var n := center_pts.size()
	if n < 4:
		return center_pts.duplicate()

	# Step 1: Uniform 2.0m resampling of the guaranteed-clear road centerline
	var step_m := 2.0
	var ref_c: Array[Vector2] = []
	for i in range(n):
		var a := center_pts[i]
		var b := center_pts[(i + 1) % n]
		var seg_l := a.distance_to(b)
		if seg_l < 0.05:
			continue
		var sub := maxi(1, int(round(seg_l / step_m)))
		for k in range(sub):
			ref_c.append(a.lerp(b, float(k) / float(sub)))
	var m := ref_c.size()
	if m < 8:
		return ref_c

	# Step 2: Detect intersection corners & turn direction (right vs left!) over wide +-30m window
	var corner_w := PackedFloat32Array(); corner_w.resize(m)
	var right_turn_w := PackedFloat32Array(); right_turn_w.resize(m)
	var left_turn_w := PackedFloat32Array(); left_turn_w.resize(m)
	var half_win := 15 if is_artic else 9 # +-30m for 18m articulated buses -> authentic R >= 12.0m turning arc!
	for i in range(m):
		var p_back := ref_c[(i - 3 + m) % m]
		var p_curr := ref_c[i]
		var p_fwd := ref_c[(i + 3) % m]
		var d0 := p_curr - p_back
		var d1 := p_fwd - p_curr
		if d0.length_squared() > 0.01 and d1.length_squared() > 0.01:
			d0 = d0.normalized(); d1 = d1.normalized()
			var dot_v := d0.dot(d1)
			var cross_z := d0.x * d1.y - d0.y * d1.x # >0 right turn, <0 left turn in XZ
			if dot_v < 0.96:
				for off in range(-half_win, half_win + 1):
					var idx := (i + off + m) % m
					var w := 1.0 - absf(float(off)) / float(half_win + 1)
					w = w * (2.0 - w) # Smooth broad plateau across the entire intersection!
					corner_w[idx] = maxf(corner_w[idx], w)
					if cross_z > 0.08:
						right_turn_w[idx] = maxf(right_turn_w[idx], w)
					elif cross_z < -0.08:
						left_turn_w[idx] = maxf(left_turn_w[idx], w)

	# Step 3: Authentic Wide-Swing Bus Turn Smoothing (R >= 12.0m on BOTH left & right turns!)
	#   Pre-bias sharp corner apexes slightly outward into the open intersection box so wide R=12m smoothing
	#   glides cleanly across paved intersection asphalt WITHOUT cutting inward across sidewalks/buildings!
	var cur: Array[Vector2] = []
	cur.assign(ref_c)
	for i in range(m):
		var rw := right_turn_w[i]
		var lw := left_turn_w[i]
		if rw > 0.35 or lw > 0.35:
			var d_avg := (ref_c[(i + 3) % m] - ref_c[(i - 3 + m) % m])
			if d_avg.length_squared() > 0.1:
				var lf := Vector2(d_avg.y, -d_avg.x).normalized() # Left of travel direction
				var swing_vec := Vector2.ZERO
				if rw >= lw:
					swing_vec = lf * (rw * (2.8 if is_artic else 1.4)) # Swing left/outward on right turn
				else:
					swing_vec = -lf * (lw * (2.4 if is_artic else 1.1)) # Swing right/outward on left turn
				var swing_cand := cur[i] + swing_vec
				if not _is_point_near_building(swing_cand, 1.65):
					cur[i] = swing_cand

	var passes := 54 if is_artic else 22
	for _p in range(passes):
		var nxt: Array[Vector2] = []
		nxt.resize(m)
		for i in range(m):
			var w := corner_w[i]
			if w <= 0.01:
				nxt[i] = cur[i]
			else:
				var avg: Vector2 = cur[(i - 1 + m) % m] * 0.25 + cur[i] * 0.50 + cur[(i + 1) % m] * 0.25
				var cand := cur[i].lerp(avg, w * 0.92)
				if _is_point_near_building(cand, 1.35):
					nxt[i] = cur[i]
				else:
					nxt[i] = cand
		cur = nxt

	# Step 4: Apply authentic wide-turn right-lane offset (2.05m straight -> -0.30m wide intersection center on right turns!)
	var out: Array[Vector2] = []
	out.resize(m)
	for i in range(m):
		var d := cur[(i + 1) % m] - cur[(i - 1 + m) % m]
		if d.length_squared() < 1e-4:
			out[i] = cur[i]
			continue
		d = d.normalized()
		var rt := Vector2(-d.y, d.x)
		var apex_off := -0.30 if is_artic else 0.15
		var desired_off := lerpf(2.05, apex_off, right_turn_w[i])
		var cand := cur[i] + rt * desired_off
		if _is_point_near_building(cand, 1.35):
			cand = cur[i] + rt * (desired_off * 0.40)
			if _is_point_near_building(cand, 1.25):
				cand = cur[i]
		out[i] = cand

	# Step 5: 8 final C2 smoothing passes so lane-offset transitions & curvature are silky everywhere!
	for _fp in range(8):
		var nxt2: Array[Vector2] = []
		nxt2.resize(m)
		for i in range(m):
			var avg2: Vector2 = out[(i - 1 + m) % m] * 0.25 + out[i] * 0.50 + out[(i + 1) % m] * 0.25
			nxt2[i] = avg2 if not _is_point_near_building(avg2, 1.35) else out[i]
		out = nxt2
	return out


func _is_point_near_building(p: Vector2, pad: float) -> bool:
	var gx0 := int(floor((p.x - pad) / BLD_GRID_CELL_M))
	var gx1 := int(floor((p.x + pad) / BLD_GRID_CELL_M))
	var gz0 := int(floor((p.y - pad) / BLD_GRID_CELL_M))
	var gz1 := int(floor((p.y + pad) / BLD_GRID_CELL_M))
	for gx in range(gx0, gx1 + 1):
		for gz in range(gz0, gz1 + 1):
			for bi_raw in _bld_grid.get(Vector2i(gx, gz), []):
				var bd: Dictionary = _bld_polys[int(bi_raw)]
				var mn: Vector2 = bd["min"]
				var mx: Vector2 = bd["max"]
				if p.x < mn.x - pad or p.x > mx.x + pad or p.y < mn.y - pad or p.y > mx.y + pad:
					continue
				if _push_out_of_polygon(p, bd["poly"] as PackedVector2Array, pad).length_squared() > 1e-6:
					return true
	return false


static func _create_filleted_bus_curve(pts: Array[Vector3]) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.5
	var n := pts.size()
	if n < 3:
		return curve
	for i in range(n):
		var p_curr := pts[i]
		var p_prev := pts[(i - 1 + n) % n]
		var p_next := pts[(i + 1) % n]
		var d_prev := p_curr.distance_to(p_prev)
		var d_next := p_curr.distance_to(p_next)
		# Gentle 12% tangent handles over already-filleted arcs -> zero Catmull-Rom overshoot or S-wobble!
		var tan_v := (p_next - p_prev) * 0.12
		var max_h := minf(d_prev, d_next) * 0.22
		if tan_v.length() > max_h and tan_v.length() > 0.001:
			tan_v = tan_v.normalized() * max_h
		curve.add_point(p_curr, -tan_v, tan_v)
	curve.add_point(pts[0], curve.get_point_in(0), Vector3.ZERO)
	return curve


func _mark_building_blocked_edges() -> void:
	_blocked_edges.clear()
	for eid: int in edges.keys():
		var ed: Dictionary = edges[eid]
		var pts: Array = ed["pts"]
		if pts.size() < 2:
			continue
		var blocked := false
		for k in range(pts.size() - 1):
			var a: Vector2 = pts[k]
			var b: Vector2 = pts[k + 1]
			var seg_l := a.distance_to(b)
			var steps := maxi(4, int(ceil(seg_l / 0.75)))
			for si in range(0, steps + 1):
				var f := float(si) / float(steps)
				var pt := a.lerp(b, f)
				if _is_point_inside_any_building(pt):
					blocked = true
					break
			if blocked:
				break
		if blocked:
			_blocked_edges[eid] = true


func _is_point_inside_any_building(p: Vector2) -> bool:
	var gk := Vector2i(int(floor(p.x / BLD_GRID_CELL_M)), int(floor(p.y / BLD_GRID_CELL_M)))
	for bi_raw in _bld_grid.get(gk, []):
		var bd: Dictionary = _bld_polys[int(bi_raw)]
		var mn: Vector2 = bd["min"]
		var mx: Vector2 = bd["max"]
		if p.x < mn.x or p.x > mx.x or p.y < mn.y or p.y > mx.y:
			continue
		if Geometry2D.is_point_in_polygon(p, bd["poly"] as PackedVector2Array):
			return true
	return false


func _push_point_clear_of_buildings(p: Vector2, clearance: float) -> Vector2:
	var pos := p
	var gx0 := int(floor((pos.x - clearance) / BLD_GRID_CELL_M))
	var gx1 := int(floor((pos.x + clearance) / BLD_GRID_CELL_M))
	var gz0 := int(floor((pos.y - clearance) / BLD_GRID_CELL_M))
	var gz1 := int(floor((pos.y + clearance) / BLD_GRID_CELL_M))
	for _iter in range(2):
		var best_push := Vector2.ZERO
		var best_l2 := 0.0
		for gx in range(gx0, gx1 + 1):
			for gz in range(gz0, gz1 + 1):
				for bi_raw in _bld_grid.get(Vector2i(gx, gz), []):
					var bd: Dictionary = _bld_polys[int(bi_raw)]
					var mn: Vector2 = bd["min"]
					var mx: Vector2 = bd["max"]
					if pos.x < mn.x - clearance or pos.x > mx.x + clearance or pos.y < mn.y - clearance or pos.y > mx.y + clearance:
						continue
					var push := _push_out_of_polygon(pos, bd["poly"] as PackedVector2Array, clearance)
					var l2 := push.length_squared()
					if l2 > best_l2:
						best_l2 = l2
						best_push = push
		if best_l2 > 1e-6:
			pos += best_push
		else:
			break
	return pos


static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if float(heap[i][0]) < float(heap[p][0]):
			var tmp = heap[i]; heap[i] = heap[p]; heap[p] = tmp
			i = p
		else:
			break


static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var n := heap.size()
		var i := 0
		while true:
			var l := i * 2 + 1
			var r := l + 1
			var sm := i
			if l < n and float(heap[l][0]) < float(heap[sm][0]):
				sm = l
			if r < n and float(heap[r][0]) < float(heap[sm][0]):
				sm = r
			if sm != i:
				var tmp = heap[i]; heap[i] = heap[sm]; heap[sm] = tmp
				i = sm
			else:
				break
	return top


# =========================================================================
# REAL-TIME DYNAMIC GPS REROUTING TO TARGET NEXT STOP (OFF-ROUTE PROOF!)
# =========================================================================

func road_speed_limit_at(pos2: Vector2) -> int:
	var near := find_nearest_edge(pos2, 32.0)
	if near.is_empty():
		return 40
	var ed: Dictionary = edges[int(near["edge_id"])]
	var w := float(ed.get("width", 12.0))
	var lanes := int(ed.get("lanes_f", 1)) + int(ed.get("lanes_b", 1))
	if w >= 15.0 or lanes >= 4:
		return 50
	if w >= 10.5 or lanes >= 2:
		return 40
	return 30


func compute_live_reroute(pos2: Vector2, fwd2: Vector2, target_sid: int, is_artic: bool = false) -> Dictionary:
	if not stations.has(target_sid):
		return {}
	var st: Dictionary = stations[target_sid]
	var st_pos3: Vector3 = st["pos"]
	var st_pos2 := Vector2(st_pos3.x, st_pos3.z)
	var st_eid := int(st["edge_id"])
	var st_t := float(st["t"])
	var road_lim := road_speed_limit_at(pos2)

	var near := find_nearest_edge(pos2, 160.0)
	var pts: Array[Vector2] = [pos2]

	if not near.is_empty():
		var cur_eid := int(near["edge_id"])
		var cur_t := float(near["t"])
		var cur_ed: Dictionary = edges[cur_eid]
		var ed_fwd_vec := _edge_dir_at_end(cur_eid, true, false)
		var travel_fwd := (ed_fwd_vec.dot(fwd2) >= 0.0)
		var cur_t_dir := cur_t if travel_fwd else (1.0 - cur_t)

		if cur_eid == st_eid:
			var st_t_dir := st_t if travel_fwd else (1.0 - st_t)
			if st_t_dir >= cur_t_dir - 0.04:
				_append_edge_subpoly(pts, cur_eid, travel_fwd, cur_t_dir, st_t_dir)
			else:
				# Stop is behind us on the same street -> loop smoothly around the block instead of mid-road U-turn!
				var rr_loop := find_directed_edge_path(cur_eid, travel_fwd, st_eid, 0, is_artic)
				if not rr_loop.is_empty():
					var dummy_e: Array[int] = []
					var ef := bool(rr_loop["end_fwd"])
					_emit_directed_steps(pts, dummy_e, rr_loop["steps"] as Array, cur_t_dir, st_t if ef else (1.0 - st_t))
				else:
					pts.append(st_pos2)
		else:
			# Route forward along current heading using no-U-turn directed Dijkstra!
			var rr_dir := find_directed_edge_path(cur_eid, travel_fwd, st_eid, 0, is_artic)
			if rr_dir.is_empty():
				rr_dir = find_directed_edge_path(cur_eid, not travel_fwd, st_eid, 0, is_artic)
			if not rr_dir.is_empty():
				var dummy_e: Array[int] = []
				var ef := bool(rr_dir["end_fwd"])
				_emit_directed_steps(pts, dummy_e, rr_dir["steps"] as Array, cur_t_dir, st_t if ef else (1.0 - st_t))
			else:
				pts.append(st_pos2)
		if pts[pts.size() - 1].distance_squared_to(st_pos2) > 4.0:
			pts.append(st_pos2)
	else:
		pts.append(st_pos2)

	# Compute total street distance & upcoming turn instruction along recalculated GPS path!
	var total_d := 0.0
	for i in range(pts.size() - 1):
		total_d += pts[i].distance_to(pts[i + 1])

	var turn_hint := 0 # 0 straight, -1 left, +1 right, 2 U-turn
	var turn_dist := 0.0
	if pts.size() >= 2:
		var init_dir := (pts[1] - pts[0])
		if init_dir.length_squared() > 1.0:
			init_dir = init_dir.normalized()
			if init_dir.dot(fwd2) < -0.55 and total_d > 22.0:
				turn_hint = 2 # U-turn needed!
				turn_dist = 0.0
	if turn_hint == 0:
		var acc_d := 0.0
		var ref_dir := fwd2.normalized()
		for i in range(pts.size() - 1):
			var seg := pts[i + 1] - pts[i]
			var sl := seg.length()
			if sl < 1.5:
				continue
			var sdir := seg / sl
			if acc_d > 4.0:
				var cross_z := ref_dir.x * sdir.y - ref_dir.y * sdir.x
				var dot_v := ref_dir.dot(sdir)
				if dot_v < 0.72: # > ~44 deg corner ahead!
					turn_hint = 1 if cross_z > 0.0 else -1
					turn_dist = acc_d
					break
			if acc_d > 140.0:
				break
			ref_dir = sdir
			acc_d += sl

	var eff_lim := road_lim
	if turn_hint == 2 or (turn_hint != 0 and turn_dist < 28.0) or total_d < 26.0:
		eff_lim = mini(eff_lim, 25)

	return {
		"pts": pts,
		"dist_m": total_d,
		"turn_hint": turn_hint,
		"turn_dist_m": turn_dist,
		"road_limit_kmh": eff_lim,
	}


# =========================================================================
# SOLID BUILDING & BUS STOP COLLISION INDEX (ZERO CLIPPING!)
# =========================================================================

func _build_building_collision_index(buildings: Array) -> void:
	_bld_polys.clear()
	_bld_grid.clear()
	for b_raw in buildings:
		var b: Dictionary = b_raw
		var h := float(b.get("h", 0.0))
		if h < 1.8:
			continue
		var raw_pts: Array = b.get("pts", [])
		if raw_pts.size() < 3:
			continue
		var poly := PackedVector2Array()
		var mn := Vector2(1e9, 1e9)
		var mx := Vector2(-1e9, -1e9)
		for rp in raw_pts:
			var v := Vector2(float(rp[0]), float(rp[1]))
			poly.append(v)
			mn = mn.min(v)
			mx = mx.max(v)
		if (mx.x - mn.x) < 1.0 or (mx.y - mn.y) < 1.0:
			continue
		var bi := _bld_polys.size()
		_bld_polys.append({"poly": poly, "min": mn, "max": mx})
		var gx0 := int(floor(mn.x / BLD_GRID_CELL_M))
		var gx1 := int(floor(mx.x / BLD_GRID_CELL_M))
		var gz0 := int(floor(mn.y / BLD_GRID_CELL_M))
		var gz1 := int(floor(mx.y / BLD_GRID_CELL_M))
		for gx in range(gx0, gx1 + 1):
			for gz in range(gz0, gz1 + 1):
				var gk := Vector2i(gx, gz)
				if not _bld_grid.has(gk):
					_bld_grid[gk] = []
				(_bld_grid[gk] as Array).append(bi)


func _build_static_pole_index(streetlamps: Array, trees: Array) -> void:
	_static_poles.clear()
	_static_pole_grid.clear()
	for lp in streetlamps:
		var arr := lp as Array
		if arr.size() < 2:
			continue
		var p := Vector2(float(arr[0]), float(arr[1]))
		var idx := _static_poles.size()
		_static_poles.append({"pos": p, "r": 0.22, "kind": "pole"})
		var gk := Vector2i(int(floor(p.x / POLE_GRID_CELL_M)), int(floor(p.y / POLE_GRID_CELL_M)))
		if not _static_pole_grid.has(gk):
			_static_pole_grid[gk] = []
		(_static_pole_grid[gk] as Array).append(idx)
	for tr in trees:
		var arr := tr as Array
		if arr.size() < 2:
			continue
		var p := Vector2(float(arr[0]), float(arr[1]))
		var idx := _static_poles.size()
		_static_poles.append({"pos": p, "r": 0.34, "kind": "pole"})
		var gk := Vector2i(int(floor(p.x / POLE_GRID_CELL_M)), int(floor(p.y / POLE_GRID_CELL_M)))
		if not _static_pole_grid.has(gk):
			_static_pole_grid[gk] = []
		(_static_pole_grid[gk] as Array).append(idx)


func register_dynamic_poles(poles: Array[Dictionary], tag: String) -> void:
	_dyn_poles_by_tag[tag] = poles.duplicate()
	_dyn_poles.clear()
	_dyn_pole_grid.clear()
	for k in _dyn_poles_by_tag.keys():
		for item_raw in (_dyn_poles_by_tag[k] as Array):
			var item: Dictionary = item_raw
			var p: Vector2 = item["pos"]
			var idx := _dyn_poles.size()
			_dyn_poles.append({"pos": p, "r": float(item.get("r", 0.22)), "kind": "pole"})
			var gk := Vector2i(int(floor(p.x / POLE_GRID_CELL_M)), int(floor(p.y / POLE_GRID_CELL_M)))
			if not _dyn_pole_grid.has(gk):
				_dyn_pole_grid[gk] = []
			(_dyn_pole_grid[gk] as Array).append(idx)


func resolve_bus_hull_collision(center_xz: Vector2, yaw: float, length: float, width: float, vehicle_obbs: Array = []) -> Dictionary:
	var pos := center_xz
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var rt := Vector2(cos(yaw), -sin(yaw))
	var hl := length * 0.5 - 0.18
	var hw := width * 0.5 - 0.10
	var full_hl := length * 0.5
	var full_hw := width * 0.5
	var pad := 0.24

	# 10 hull perimeter sample offsets (corners + front/rear centers + flank midpoints)
	var hull_offs: Array[Vector2] = [
		Vector2(-hw, hl), Vector2(0.0, hl), Vector2(hw, hl),
		Vector2(-hw, hl * 0.35), Vector2(hw, hl * 0.35),
		Vector2(-hw, -hl * 0.35), Vector2(hw, -hl * 0.35),
		Vector2(-hw, -hl), Vector2(0.0, -hl), Vector2(hw, -hl),
	]

	var hit := false
	var hit_kind := ""
	var total_nrm := Vector2.ZERO

	# Pre-gather candidate buildings within bus bounding circle
	var reach := length * 0.5 + width * 0.5 + 2.0
	var gx0 := int(floor((pos.x - reach) / BLD_GRID_CELL_M))
	var gx1 := int(floor((pos.x + reach) / BLD_GRID_CELL_M))
	var gz0 := int(floor((pos.y - reach) / BLD_GRID_CELL_M))
	var gz1 := int(floor((pos.y + reach) / BLD_GRID_CELL_M))
	var cand_blds: Array[int] = []
	var seen_b := {}
	for gx in range(gx0, gx1 + 1):
		for gz in range(gz0, gz1 + 1):
			for bi_raw in _bld_grid.get(Vector2i(gx, gz), []):
				var bi := int(bi_raw)
				if not seen_b.has(bi):
					seen_b[bi] = true
					cand_blds.append(bi)

	# Pre-gather candidate roadside poles (streetlamps, utility/trolley poles, traffic signals, street trees!)
	var px0 := int(floor((pos.x - reach) / POLE_GRID_CELL_M))
	var px1 := int(floor((pos.x + reach) / POLE_GRID_CELL_M))
	var pz0 := int(floor((pos.y - reach) / POLE_GRID_CELL_M))
	var pz1 := int(floor((pos.y + reach) / POLE_GRID_CELL_M))
	var cand_poles: Array[Dictionary] = []
	for gx in range(px0, px1 + 1):
		for gz in range(pz0, pz1 + 1):
			var gk := Vector2i(gx, gz)
			for pi_raw in _static_pole_grid.get(gk, []):
				var po: Dictionary = _static_poles[int(pi_raw)]
				if (po["pos"] as Vector2).distance_squared_to(pos) <= (reach + 1.2) * (reach + 1.2):
					cand_poles.append(po)
			for di_raw in _dyn_pole_grid.get(gk, []):
				var po: Dictionary = _dyn_poles[int(di_raw)]
				if (po["pos"] as Vector2).distance_squared_to(pos) <= (reach + 1.2) * (reach + 1.2):
					cand_poles.append(po)

	# Pre-gather nearby bus stop shelter footprints (curbside raised platforms + canopies!)
	var cand_stops: Array[Dictionary] = []
	for sid: int in stations.keys():
		var st: Dictionary = stations[sid]
		var sp3: Vector3 = st["pos"]
		var sp2 := Vector2(sp3.x, sp3.z)
		if sp2.distance_squared_to(pos) > (reach + 24.0) * (reach + 24.0):
			continue
		var sf3: Vector3 = st["fwd"]
		var sf2 := Vector2(sf3.x, sf3.z).normalized()
		var sr2 := Vector2(-sf2.y, sf2.x)
		var side := 1.0 if int(st.get("side", 1)) >= 0 else -1.0
		var rhw := float(st.get("road_half_w", 6.0))
		var style := int(st.get("style", BusStopBuilder.StopStyle.RAPIDRIDE_BRT))
		var plat_len := 14.0 if style == BusStopBuilder.StopStyle.STANDARD else (22.0 if style == BusStopBuilder.StopStyle.RAPIDRIDE_BRT else 32.0)
		var plat_w := 2.4 if style == BusStopBuilder.StopStyle.STANDARD else 2.85
		# Platform solid box starts 0.18m behind the curb edge so buses can pull flush to the curb without hitting the shelter!
		var plat_center := sp2 + sr2 * (side * (rhw + 0.18 + plat_w * 0.5))
		cand_stops.append({
			"center": plat_center,
			"fwd": sf2,
			"right": sr2,
			"half_w": plat_w * 0.5,
			"half_l": plat_len * 0.5,
		})

	for _iter in range(3):
		var max_push := Vector2.ZERO
		var max_push_len2 := 0.0
		var iter_kind := ""

		for off: Vector2 in hull_offs:
			var wp := pos + rt * off.x + fwd * off.y

			# 1. Check against all nearby OSM building polygons
			for bi in cand_blds:
				var bd: Dictionary = _bld_polys[bi]
				var mn: Vector2 = bd["min"]
				var mx: Vector2 = bd["max"]
				if wp.x < mn.x - pad or wp.x > mx.x + pad or wp.y < mn.y - pad or wp.y > mx.y + pad:
					continue
				var push := _push_out_of_polygon(wp, bd["poly"] as PackedVector2Array, pad)
				var pl2 := push.length_squared()
				if pl2 > max_push_len2:
					max_push_len2 = pl2
					max_push = push
					iter_kind = "building"

			# 2. Check against all nearby Bus Stop platforms & shelters
			for so: Dictionary in cand_stops:
				var push_s := _push_out_of_obb(wp, so["center"] as Vector2, so["right"] as Vector2, so["fwd"] as Vector2, float(so["half_w"]), float(so["half_l"]), pad)
				var pl2 := push_s.length_squared()
				if pl2 > max_push_len2:
					max_push_len2 = pl2
					max_push = push_s
					iter_kind = "bus_stop"

		# 3. Check full bus OBB against every nearby roadside pole (streetlamps, utility/trolley poles, signal poles, trees!)
		for po: Dictionary in cand_poles:
			var push_p := _push_obb_out_of_circle(pos, rt, fwd, full_hw, full_hl, po["pos"] as Vector2, float(po["r"]))
			var pl2 := push_p.length_squared()
			if pl2 > max_push_len2:
				max_push_len2 = pl2
				max_push = push_p
				iter_kind = "pole"

		# 4. Check full bus OBB against every nearby traffic car & other bus (2D SAT OBB-vs-OBB — zero clipping!)
		for vo_raw in vehicle_obbs:
			var vo: Dictionary = vo_raw
			var vc: Vector2 = vo["pos2"]
			var vhl := float(vo["hl"])
			var vhw := float(vo["hw"])
			var max_d := full_hl + vhl + 2.5
			if pos.distance_squared_to(vc) > max_d * max_d:
				continue
			var push_v := _push_obb_out_of_obb(pos, rt, fwd, full_hw, full_hl, vc, vo["rt2"] as Vector2, vo["fwd2"] as Vector2, vhw, vhl)
			var pl2 := push_v.length_squared()
			if pl2 > max_push_len2:
				max_push_len2 = pl2
				max_push = push_v
				iter_kind = "vehicle"

		if max_push_len2 > 1e-6:
			pos += max_push
			hit = true
			hit_kind = iter_kind
			total_nrm += max_push.normalized()
		else:
			break

	return {
		"pos": pos,
		"hit": hit,
		"hit_kind": hit_kind,
		"normal": total_nrm.normalized() if total_nrm.length_squared() > 1e-6 else Vector2.ZERO,
	}


static func _push_obb_out_of_circle(
	bus_c: Vector2, bus_rt: Vector2, bus_fwd: Vector2, bus_hw: float, bus_hl: float,
	pole_c: Vector2, pole_r: float
) -> Vector2:
	var rel := pole_c - bus_c
	var lx := rel.dot(bus_rt)
	var lz := rel.dot(bus_fwd)
	var cx := clampf(lx, -bus_hw, bus_hw)
	var cz := clampf(lz, -bus_hl, bus_hl)
	var dx := lx - cx
	var dz := lz - cz
	var d2 := dx * dx + dz * dz
	if d2 >= pole_r * pole_r:
		return Vector2.ZERO
	if d2 > 1e-8:
		var d := sqrt(d2)
		var pen := pole_r - d + 0.03
		return (bus_rt * (-dx / d) + bus_fwd * (-dz / d)) * pen
	var px := bus_hw - absf(lx)
	var pz := bus_hl - absf(lz)
	if px < pz:
		var sx := -1.0 if lx >= 0.0 else 1.0
		return bus_rt * (sx * (px + pole_r + 0.03))
	var sz := -1.0 if lz >= 0.0 else 1.0
	return bus_fwd * (sz * (pz + pole_r + 0.03))


static func _push_obb_out_of_obb(
	c1: Vector2, r1: Vector2, f1: Vector2, hw1: float, hl1: float,
	c2: Vector2, r2: Vector2, f2: Vector2, hw2: float, hl2: float
) -> Vector2:
	var d := c1 - c2
	var min_ov := 1e12
	var best_ax := Vector2.ZERO
	for ax: Vector2 in [r1, f1, r2, f2]:
		var p1 := absf(r1.dot(ax)) * hw1 + absf(f1.dot(ax)) * hl1
		var p2 := absf(r2.dot(ax)) * hw2 + absf(f2.dot(ax)) * hl2
		var dist := d.dot(ax)
		var ov := (p1 + p2) - absf(dist)
		if ov <= 0.0:
			return Vector2.ZERO
		if ov < min_ov:
			min_ov = ov
			best_ax = ax if dist >= 0.0 else -ax
	return best_ax * (min_ov + 0.03)


static func _push_out_of_polygon(p: Vector2, poly: PackedVector2Array, radius: float) -> Vector2:
	var n := poly.size()
	if n < 3:
		return Vector2.ZERO
	var inside := Geometry2D.is_point_in_polygon(p, poly)
	var best_d2 := 1e18
	var best_proj := p
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var ab := b - a
		var l2 := ab.length_squared()
		if l2 < 1e-8:
			continue
		var u := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var proj := a + ab * u
		var d2 := p.distance_squared_to(proj)
		if d2 < best_d2:
			best_d2 = d2
			best_proj = proj
	var dist := sqrt(best_d2)
	if inside:
		var out_dir := (best_proj - p)
		if out_dir.length_squared() < 1e-8:
			out_dir = Vector2(1.0, 0.0)
		else:
			out_dir = out_dir.normalized()
		return out_dir * (dist + radius + 0.06)
	elif dist < radius:
		var out_dir := (p - best_proj)
		if out_dir.length_squared() < 1e-8:
			out_dir = Vector2(1.0, 0.0)
		else:
			out_dir = out_dir.normalized()
		return out_dir * (radius - dist + 0.02)
	return Vector2.ZERO


static func _push_out_of_obb(p: Vector2, c: Vector2, rt: Vector2, fwd: Vector2, hw: float, hl: float, radius: float) -> Vector2:
	var rel := p - c
	var lx := rel.dot(rt)
	var lz := rel.dot(fwd)
	var ex := hw + radius
	var ez := hl + radius
	if absf(lx) >= ex or absf(lz) >= ez:
		return Vector2.ZERO
	var pen_x := ex - absf(lx)
	var pen_z := ez - absf(lz)
	if pen_x < pen_z:
		var sx := 1.0 if lx >= 0.0 else -1.0
		return rt * (sx * (pen_x + 0.02))
	else:
		var sz := 1.0 if lz >= 0.0 else -1.0
		return fwd * (sz * (pen_z + 0.02))
