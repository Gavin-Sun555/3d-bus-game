class_name BusNavDisplay
extends Node

const NAV_W := 320
const NAV_H := 200

var _img: Image
var nav_tex: ImageTexture

var _door_vp: SubViewport
var _door_cam: Camera3D
var door_tex: Texture2D

var _accum := 0.0
var _last_style := ""
var _last_bus_id := -1


func _ready() -> void:
	_img = Image.create(NAV_W, NAV_H, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0.04, 0.07, 0.12))
	nav_tex = ImageTexture.create_from_image(_img)

	# Real 3D Rear-Door CCTV SubViewport Camera (shares main 3D world; disabled safely in headless mode!)
	if DisplayServer.get_name() != "headless":
		_door_vp = SubViewport.new()
		_door_vp.name = "RearDoorCCTVViewport"
		_door_vp.size = Vector2i(384, 240)
		_door_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_door_vp.msaa_3d = Viewport.MSAA_2X
		add_child(_door_vp)

		_door_cam = Camera3D.new()
		_door_cam.fov = 74.0
		_door_cam.near = 0.12
		_door_cam.far = 45.0
		_door_vp.add_child(_door_cam)
		door_tex = _door_vp.get_texture()
	else:
		door_tex = CabTextureGen.get_cctv_tex()


func update_for_bus(dt: float, b: Dictionary, graph: NetworkGraph, in_cab_or_hud: bool) -> void:
	if b.is_empty() or graph == null:
		if _door_vp != null:
			_door_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return

	var binfo: Dictionary = b["bus_info"]
	var nav_mat: StandardMaterial3D = binfo.get("nav_screen_mat")
	var cctv_mat: StandardMaterial3D = binfo.get("door_cctv_mat")
	if nav_mat != null and nav_mat.albedo_texture != nav_tex:
		nav_mat.albedo_texture = nav_tex
	if cctv_mat != null and door_tex != null and cctv_mat.albedo_texture != door_tex:
		cctv_mat.albedo_texture = door_tex

	# Sync live Rear-Door 3D CCTV Camera whenever bus is near a stop, doors open, or driver is in Cab view!
	var docking_active := (
		bool(b.get("doors_target_open", false))
		or float(b.get("door_ratio", 0.0)) > 0.05
		or str(b.get("dock_status", "")) in ["approach", "aligned", "docked"]
	)
	if _door_vp != null and _door_cam != null:
		var anc: Node3D = binfo.get("rear_door_cam_anchor")
		if is_instance_valid(anc) and (docking_active or in_cab_or_hud):
			_door_vp.world_3d = get_viewport().world_3d
			_door_cam.global_transform = anc.global_transform
			_door_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		else:
			_door_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED

	_accum += dt
	if _accum < 0.12:
		return
	_accum = 0.0
	_render_nav_screen(b, graph, docking_active)


func _render_nav_screen(b: Dictionary, graph: NetworkGraph, docking_active: bool) -> void:
	var binfo: Dictionary = b["bus_info"]
	var style := str(binfo.get("cab_style", "xcelsior"))
	var sec0: Node3D = (binfo["sections"] as Array)[0]
	if not is_instance_valid(sec0):
		return

	# Model-specific GPS screen theme palette!
	var bg_col := Color(0.04, 0.07, 0.12)
	var street_col := Color(0.24, 0.32, 0.44)
	var panel_col := Color(0.06, 0.10, 0.17)
	var border_col := Color(0.22, 0.42, 0.64)
	var route_col: Color = b.get("line_color", Color(0.18, 0.80, 0.96))
	if style == "sleek_ev":
		bg_col = Color(0.028, 0.060, 0.078)
		street_col = Color(0.18, 0.32, 0.38)
		panel_col = Color(0.04, 0.10, 0.13)
		border_col = Color(0.16, 0.76, 0.84)
		route_col = Color(0.16, 0.92, 0.72)
	elif style == "double_decker":
		bg_col = Color(0.045, 0.072, 0.14)
		street_col = Color(0.24, 0.33, 0.48)
		border_col = Color(0.28, 0.56, 0.88)
		route_col = Color(0.24, 0.76, 1.0)
	elif style == "vintage":
		bg_col = Color(0.11, 0.095, 0.075)
		street_col = Color(0.34, 0.29, 0.23)
		panel_col = Color(0.16, 0.13, 0.10)
		border_col = Color(0.76, 0.58, 0.26)
		route_col = Color(0.96, 0.74, 0.22)

	_img.fill(bg_col)

	var map_w := 214
	var cx := 107.0
	var cy := 118.0
	var scale_px := 0.75 # 0.75 px per meter (~285m view across map)

	var bus_pos3 := sec0.global_position
	var bus_fwd3 := (-sec0.global_transform.basis.z).normalized()
	var bus_xz := Vector2(bus_pos3.x, bus_pos3.z)
	var fwd2 := Vector2(bus_fwd3.x, bus_fwd3.z)
	if fwd2.length_squared() < 1e-4:
		fwd2 = Vector2(0, -1)
	else:
		fwd2 = fwd2.normalized()
	var rt2 := Vector2(-fwd2.y, fwd2.x)

	# 1. Draw nearby Seattle streets (heading-up radar!)
	var ck := Vector2i(int(floor(bus_xz.x / NetworkGraph.GRID_CELL_M)), int(floor(bus_xz.y / NetworkGraph.GRID_CELL_M)))
	var seen_e := {}
	for dx in range(-3, 4):
		for dz in range(-3, 4):
			for eid_raw in graph._edge_grid.get(ck + Vector2i(dx, dz), []):
				var eid := int(eid_raw)
				if seen_e.has(eid):
					continue
				seen_e[eid] = true
				var ed: Dictionary = graph.edges[eid]
				var pts: Array = ed["pts"]
				var is_bl := graph.built_bus_lanes.has(eid)
				var col_s := Color(0.56, 0.22, 0.24) if is_bl else street_col
				for pi in range(pts.size() - 1):
					var p0 := _world_to_map(pts[pi] as Vector2, bus_xz, fwd2, rt2, cx, cy, scale_px)
					var p1 := _world_to_map(pts[pi + 1] as Vector2, bus_xz, fwd2, rt2, cx, cy, scale_px)
					if (p0.x < -12 and p1.x < -12) or (p0.x > map_w + 12 and p1.x > map_w + 12):
						continue
					if (p0.y < -12 and p1.y < -12) or (p0.y > NAV_H + 12 and p1.y > NAV_H + 12):
						continue
					_draw_line_clip(p0, p1, col_s, 2 if is_bl else 1, map_w - 2)

	var is_rerouting := bool(b.get("gps_rerouting", false))
	var gps_path: Array = b.get("gps_path", [])

	# 2. Draw highlighted planned bus route ribbon (dimmed when actively rerouting!)
	var curve: Curve3D = b.get("curve")
	var rlen := float(b.get("route_len", 1.0))
	var s_now := float(b.get("s", 0.0))
	if curve != null and rlen > 5.0:
		var prev_mp := Vector2.ZERO
		var has_prev := false
		var off := -90.0
		while off <= 260.0:
			var sc := fposmod(s_now + off, rlen)
			var wp3 := curve.sample_baked(sc)
			var mp := _world_to_map(Vector2(wp3.x, wp3.z), bus_xz, fwd2, rt2, cx, cy, scale_px)
			if has_prev:
				var seg_col := route_col.darkened(0.55) if is_rerouting else (route_col if off >= 0.0 else route_col.darkened(0.45))
				_draw_line_clip(prev_mp, mp, seg_col, 2 if is_rerouting else (3 if off >= 0.0 else 2), map_w - 2)
			prev_mp = mp
			has_prev = true
			off += 10.0

	# 2b. When off-route, draw bright recalculated turn-by-turn GPS path straight to the next stop!
	if is_rerouting and gps_path.size() >= 2:
		var rr_glow := Color(0.14, 0.98, 0.66)
		var rr_core := Color(0.84, 1.0, 0.92)
		for gi in range(gps_path.size() - 1):
			var gp0 := _world_to_map(gps_path[gi] as Vector2, bus_xz, fwd2, rt2, cx, cy, scale_px)
			var gp1 := _world_to_map(gps_path[gi + 1] as Vector2, bus_xz, fwd2, rt2, cx, cy, scale_px)
			_draw_line_clip(gp0, gp1, rr_glow, 4, map_w - 2)
			_draw_line_clip(gp0, gp1, rr_core, 2, map_w - 2)

	# 3. Draw Bus Stop pins along the route (pulsing gold-green on next stop + off-screen edge beacon!)
	var next_sid := int(b.get("next_stop_id", -1))
	for st_item: Dictionary in b.get("stops", []):
		var sid := int(st_item["station_id"])
		if not graph.stations.has(sid):
			continue
		var sp3: Vector3 = graph.stations[sid]["pos"]
		var mp := _world_to_map(Vector2(sp3.x, sp3.z), bus_xz, fwd2, rt2, cx, cy, scale_px)
		var is_next := (sid == next_sid)
		if mp.x >= 4 and mp.x < map_w - 4 and mp.y >= 26 and mp.y < NAV_H - 4:
			_fill_circle(mp.x, mp.y, 6.5 if is_next else 4.0, Color(0.18, 0.96, 0.54) if is_next else Color(0.95, 0.78, 0.22))
			_fill_circle(mp.x, mp.y, 2.5, Color(0.05, 0.08, 0.12))
		elif is_next:
			# Edge beacon pointing toward next stop when it is farther than the radar view!
			var dir_e := (mp - Vector2(cx, cy)).normalized()
			var bx := clampf(cx + dir_e.x * 96.0, 8.0, float(map_w - 9))
			var by := clampf(cy + dir_e.y * 80.0, 30.0, float(NAV_H - 8))
			_fill_circle(bx, by, 5.5, Color(0.98, 0.78, 0.16))
			_fill_circle(bx, by, 2.5, Color(0.06, 0.10, 0.14))

	# 4. Draw Bus Directional Chevron at center (cx, cy)
	_fill_circle(cx, cy, 7.0, Color(0.10, 0.55, 0.98))
	_fill_rect(int(cx) - 2, int(cy) - 8, 5, 7, Color(1.0, 0.98, 0.92))
	_fill_rect(int(cx) - 4, int(cy) - 4, 9, 4, Color(1.0, 0.98, 0.92))

	# Top Map Header Banner (Route Badge + Next Stop / Reroute Turn Instruction!)
	var hdr_bg := Color(0.28, 0.16, 0.04) if is_rerouting else panel_col
	var hdr_bd := Color(0.98, 0.68, 0.16) if is_rerouting else border_col
	_fill_rect(0, 0, map_w, 24, hdr_bg)
	_fill_rect(0, 23, map_w, 2, hdr_bd)
	_fill_rect(4, 3, 38, 18, Color(0.98, 0.68, 0.16) if is_rerouting else route_col)
	var badge := str(b.get("badge", "1")).to_upper().substr(0, 3)
	CabTextureGen._draw_text(_img, badge, 9, 6, 2, Color(0.04, 0.05, 0.07))
	var dist_m := int(round(float(b.get("next_stop_dist", 0.0))))
	var turn_h := int(b.get("turn_hint", 0))
	var turn_d := int(round(float(b.get("turn_hint_dist", 0.0))))
	var nav_str := ""
	if turn_h == 2:
		nav_str = "U-TURN %dM" % mini(999, dist_m)
	elif turn_h < 0:
		nav_str = "LEFT %dM" % mini(999, turn_d if turn_d > 0 else dist_m)
	elif turn_h > 0:
		nav_str = "RIGHT %dM" % mini(999, turn_d if turn_d > 0 else dist_m)
	elif is_rerouting:
		nav_str = "RE-NAV %dM" % mini(999, dist_m)
	else:
		nav_str = "NEXT %dM" % mini(999, dist_m)
	CabTextureGen._draw_text(_img, nav_str, 48, 6, 2, Color(1.0, 0.94, 0.72) if is_rerouting else Color(0.94, 0.98, 1.0))

	# 5. Right-Hand Telemetry Sidebar (Speed Limit Sign, Live Speed, Gear & Docking/Door Status!)
	_fill_rect(map_w, 0, NAV_W - map_w, NAV_H, panel_col)
	_fill_rect(map_w, 0, 2, NAV_H, border_col)

	var lim_kmh := int(b.get("speed_limit_kmh", 45))
	var kmh := int(round(absf(float(b.get("speed_mps", 0.0))) * 3.6))
	var overspeed := (kmh > lim_kmh + 3)

	# Classic Speed Limit Sign (Red Ring for EV/Euro, Crisp White-Black/Red Box for US!)
	var sx := map_w + 14
	var sy := 10
	if style == "sleek_ev" or style == "double_decker":
		_fill_circle(float(sx + 38), float(sy + 30), 28.0, Color(0.92, 0.16, 0.16))
		_fill_circle(float(sx + 38), float(sy + 30), 22.0, Color(0.97, 0.97, 0.98))
		CabTextureGen._draw_text(_img, "%02d" % lim_kmh, sx + 22, sy + 20, 3, Color(0.08, 0.09, 0.11))
	else:
		_fill_rect(sx + 4, sy, 68, 56, Color(0.96, 0.97, 0.98))
		_draw_rect_outline(sx + 6, sy + 2, 64, 52, Color(0.92, 0.16, 0.16) if overspeed else Color(0.10, 0.12, 0.14), 3)
		CabTextureGen._draw_text(_img, "LIMIT", sx + 16, sy + 8, 1, Color(0.14, 0.16, 0.18))
		CabTextureGen._draw_text(_img, "%02d" % lim_kmh, sx + 20, sy + 24, 3, Color(0.86, 0.12, 0.12) if overspeed else Color(0.08, 0.10, 0.12))

	# Live Speed Readout + Gear Pill
	var spd_col := Color(1.0, 0.30, 0.24) if overspeed else Color(0.40, 0.96, 0.98)
	CabTextureGen._draw_text(_img, "%02d" % kmh, map_w + 14, 78, 3, spd_col)
	CabTextureGen._draw_text(_img, "KM/H", map_w + 56, 86, 1, Color(0.68, 0.78, 0.88))

	var gear_txt := BusSim.gear_label(int(b.get("gear", 1)))
	var mode_txt := "MAN" if bool(b.get("free_mode", false)) else "AI"
	_fill_rect(map_w + 10, 108, 32, 22, Color(0.12, 0.56, 0.36) if gear_txt == "D" else Color(0.84, 0.38, 0.12))
	CabTextureGen._draw_text(_img, gear_txt, map_w + 20, 112, 2, Color(1.0, 1.0, 1.0))
	_fill_rect(map_w + 46, 108, 52, 22, Color(0.14, 0.30, 0.52))
	CabTextureGen._draw_text(_img, mode_txt, map_w + 54, 112, 2, Color(0.94, 0.98, 1.0))

	# Bottom Right Status: Docking / Rear Door Boarding Activity!
	var dock_st := str(b.get("dock_status", ""))
	var door_st := str(b.get("rear_door_state", "closed"))
	if docking_active:
		var box_c := Color(0.10, 0.48, 0.28) if door_st == "ready" else (Color(0.82, 0.50, 0.10) if door_st in ["alighting", "boarding"] else Color(0.14, 0.42, 0.72))
		_fill_rect(map_w + 6, 138, NAV_W - map_w - 12, 56, box_c)
		var l1 := "DOORS" if float(b.get("door_ratio", 0.0)) > 0.1 else "STOP"
		var l2 := "ALIGHT" if door_st == "alighting" else ("BOARD" if door_st == "boarding" else ("READY" if door_st == "ready" else "DOCK"))
		CabTextureGen._draw_text(_img, l1, map_w + 14, 145, 2, Color(1.0, 1.0, 1.0))
		CabTextureGen._draw_text(_img, l2, map_w + 14, 168, 2, Color(0.98, 0.96, 0.78))
	else:
		var sig := str(b.get("signal_state", "GO"))
		_fill_rect(map_w + 6, 142, NAV_W - map_w - 12, 48, Color(0.62, 0.12, 0.12) if sig == "STOP" else Color(0.08, 0.34, 0.24))
		CabTextureGen._draw_text(_img, "SIG " + sig, map_w + 14, 158, 2, Color(0.96, 0.98, 1.0))

	nav_tex.update(_img)


static func _world_to_map(p: Vector2, origin: Vector2, fwd: Vector2, rt: Vector2, cx: float, cy: float, sc: float) -> Vector2:
	var d := p - origin
	var x_rel := d.dot(rt)
	var y_rel := d.dot(fwd)
	return Vector2(cx + x_rel * sc, cy - y_rel * sc)


func _draw_line_clip(a: Vector2, b: Vector2, col: Color, thick: int, max_x: int) -> void:
	var steps := maxi(1, int(ceil(a.distance_to(b))))
	for i in range(steps + 1):
		var p := a.lerp(b, float(i) / float(steps))
		var ix := int(p.x)
		var iy := int(p.y)
		if ix < 1 or ix >= max_x or iy < 25 or iy >= NAV_H - 1:
			continue
		for dy in range(-(thick / 2), (thick + 1) / 2):
			for dx in range(-(thick / 2), (thick + 1) / 2):
				var px := ix + dx
				var py := iy + dy
				if px >= 0 and px < max_x and py >= 24 and py < NAV_H:
					_img.set_pixel(px, py, col)


func _fill_rect(x0: int, y0: int, rw: int, rh: int, col: Color) -> void:
	var x1 := mini(NAV_W, x0 + rw)
	var y1 := mini(NAV_H, y0 + rh)
	for y in range(maxi(0, y0), y1):
		for x in range(maxi(0, x0), x1):
			_img.set_pixel(x, y, col)


func _draw_rect_outline(x0: int, y0: int, rw: int, rh: int, col: Color, t: int) -> void:
	_fill_rect(x0, y0, rw, t, col)
	_fill_rect(x0, y0 + rh - t, rw, t, col)
	_fill_rect(x0, y0, t, rh, col)
	_fill_rect(x0 + rw - t, y0, t, rh, col)


func _fill_circle(cx: float, cy: float, r: float, col: Color) -> void:
	var r2 := r * r
	for y in range(maxi(0, int(cy - r)), mini(NAV_H, int(cy + r + 1.0))):
		for x in range(maxi(0, int(cx - r)), mini(NAV_W, int(cx + r + 1.0))):
			var dx := float(x) - cx
			var dy := float(y) - cy
			if dx * dx + dy * dy <= r2:
				_img.set_pixel(x, y, col)
