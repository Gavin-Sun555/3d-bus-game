class_name BusLaneBuilder
extends RefCounted

const CLEAR_CELL := 30.0
const LAMP_CLEARANCE_M := 2.4
const TREE_CLEARANCE_M := 2.8

enum LaneStyle {
	RED_BUS_LANE = 0,   # 红色公交专用道 (Seattle RapidRide / 3rd Ave)
	GREEN_BUS_LANE = 1, # 绿色公交优先道
	BRT_CURBED = 2,     # 独立路缘 BRT 廊道
	TROLLEY_WIRE = 3,   # 无轨电车双线架空网
}

const LANE_STYLE_NAMES := [
	"红色公交专用道",
	"绿色公交优先道",
	"独立路缘 BRT 廊道",
	"无轨电车架空双线",
]
const LANE_STYLE_NAMES_EN := [
	"Red Bus-Only Lane",
	"Green Bus Priority Lane",
	"Curbed BRT Corridor",
	"Trolleybus Overhead Wires",
]


static func style_name(idx: int) -> String:
	var i := clampi(idx, 0, LANE_STYLE_NAMES.size() - 1)
	return LANE_STYLE_NAMES_EN[i] if L10n.is_en() else LANE_STYLE_NAMES[i]


static func create_smooth_curve(raw_pts: Array, closed: bool = false) -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.8
	var pts: Array[Vector3] = []
	for p in raw_pts:
		if p is Vector3:
			pts.append(p)
		elif p is Vector2:
			pts.append(Vector3((p as Vector2).x, 0.0, (p as Vector2).y))
		elif p is Array:
			var a := p as Array
			if a.size() >= 3:
				pts.append(Vector3(float(a[0]), float(a[1]), float(a[2])))
			elif a.size() >= 2:
				pts.append(Vector3(float(a[0]), 0.0, float(a[1])))
	if pts.size() < 2:
		return curve
	var n := pts.size()
	for i in range(n):
		var p_curr := pts[i]
		var p_prev := pts[(i - 1 + n) % n] if closed else pts[maxi(0, i - 1)]
		var p_next := pts[(i + 1) % n] if closed else pts[mini(n - 1, i + 1)]
		var tan_v := (p_next - p_prev) * 0.20
		var d_prev := p_curr.distance_to(p_prev)
		var d_next := p_curr.distance_to(p_next)
		var max_h := minf(d_prev, d_next) * 0.34
		if tan_v.length() > max_h and tan_v.length() > 0.001:
			tan_v = tan_v.normalized() * max_h
		var in_h := -tan_v if (closed or i > 0) else Vector3.ZERO
		var out_h := tan_v if (closed or i < n - 1) else Vector3.ZERO
		curve.add_point(p_curr, in_h, out_h)
	if closed and n >= 3:
		curve.add_point(pts[0], curve.get_point_in(0), Vector3.ZERO)
	return curve


static func sample_track_frame(curve: Curve3D, s: float, total_len: float, closed: bool = false) -> Transform3D:
	if curve == null or total_len <= 0.01:
		return Transform3D.IDENTITY
	var sc := fposmod(s, total_len) if closed else clampf(s, 0.0, total_len)
	var p := curve.sample_baked(sc)
	var ds := minf(0.85, total_len * 0.15)
	var s0 := fposmod(sc - ds, total_len) if closed else clampf(sc - ds, 0.0, total_len)
	var s1 := fposmod(sc + ds, total_len) if closed else clampf(sc + ds, 0.0, total_len)
	var p0 := curve.sample_baked(s0)
	var p1 := curve.sample_baked(s1)
	var fwd := p1 - p0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP)
	if right.length_squared() < 1e-6:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	var up := right.cross(fwd).normalized()
	return Transform3D(Basis(right, up, -fwd), p)


static func track_clearance_dist(clear_idx: Dictionary, xz: Vector2) -> float:
	if clear_idx.is_empty():
		return 999.0
	var grid: Dictionary = clear_idx.get("grid", {})
	var ck := Vector2i(int(floor(xz.x / CLEAR_CELL)), int(floor(xz.y / CLEAR_CELL)))
	var best_d2 := 999.0 * 999.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for seg in grid.get(ck + Vector2i(dx, dz), []):
				var a: Vector2 = seg[0]
				var b: Vector2 = seg[1]
				var d2 := _pt_seg_dist2(xz, a, b)
				if d2 < best_d2:
					best_d2 = d2
	return sqrt(best_d2)


static func bay_blend(bay: Dictionary, along: float) -> float:
	var half_l := float(bay.get("half", 12.0))
	var taper := maxf(0.5, float(bay.get("taper", 6.0)))
	var aa := absf(along)
	if aa <= half_l:
		return 1.0
	if aa >= half_l + taper:
		return 0.0
	var t := 1.0 - (aa - half_l) / taper
	return t * t * (3.0 - 2.0 * t)


static func _pt_seg_dist2(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return p.distance_squared_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


static func build_bus_lanes(parent: Node3D, graph: NetworkGraph) -> Dictionary:
	var red_st := SurfaceTool.new(); red_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var green_st := SurfaceTool.new(); green_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mark_st := SurfaceTool.new(); mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var curb_st := SurfaceTool.new(); curb_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wire_st := SurfaceTool.new(); wire_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pole_st := SurfaceTool.new(); pole_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var has_red := false
	var has_green := false
	var has_mark := false
	var has_curb := false
	var has_wire := false
	var has_pole := false
	var trolley_poles: Array[Dictionary] = []

	for eid_raw in graph.built_bus_lanes.keys():
		var eid := int(eid_raw)
		if not graph.edges.has(eid):
			continue
		var style := int(graph.built_bus_lanes[eid])
		var ed: Dictionary = graph.edges[eid]
		var pts: Array = ed["pts"]
		if pts.size() < 2:
			continue
		var road_w := float(ed.get("width", 12.0))
		var lf := int(ed.get("lanes_f", 1))
		var lb := int(ed.get("lanes_b", 1))
		var two_way := (lf > 0 and lb > 0)
		var lane_w := clampf(road_w / float(maxi(2, lf + lb)), 2.9, 3.6)

		var sides: Array[float] = [-1.0, 1.0]
		if not two_way:
			sides = [1.0]
		var lat_dist := maxf(1.6, road_w * 0.5 - lane_w * 0.5 - 0.12)

		var raw3: Array = []
		for p2 in pts:
			var v2 := p2 as Vector2
			raw3.append(Vector3(v2.x, 0.0, v2.y))
		var curve := create_smooth_curve(raw3, false)
		var clen := curve.get_baked_length()
		if clen < 2.0:
			continue
		var steps := maxi(4, int(ceil(clen / 3.0)))
		var ds := clen / float(steps)

		for s_dir: float in sides:
			var offset_x := s_dir * lat_dist
			var lane_half := lane_w * 0.46
			var prev_l := Vector3.ZERO
			var prev_r := Vector3.ZERO
			var prev_w1 := Vector3.ZERO
			var prev_w2 := Vector3.ZERO
			var accum_d := 0.0

			for i in range(steps + 1):
				var sc := float(i) * ds
				var tf := sample_track_frame(curve, sc, clen, false)
				var p_c := tf.origin + tf.basis.x * offset_x
				var p_l := p_c - tf.basis.x * lane_half
				var p_r := p_c + tf.basis.x * lane_half
				var y_l := (Terrain.surface(p_l.x, p_l.z) if Terrain.active else 0.0) + 0.048
				var y_r := (Terrain.surface(p_r.x, p_r.z) if Terrain.active else 0.0) + 0.048
				var y_c := (Terrain.surface(p_c.x, p_c.z) if Terrain.active else 0.0)
				p_l.y = y_l
				p_r.y = y_r

				if i > 0:
					if style == LaneStyle.RED_BUS_LANE or style == LaneStyle.BRT_CURBED:
						_add_quad(red_st, prev_l, prev_r, p_r, p_l, Vector3.UP)
						has_red = true
						# Crisp white solid separator line on inner edge of bus lane
						var in_sgn := -s_dir
						var line_p0 := prev_l if in_sgn < 0.0 else prev_r
						var line_p1 := p_l if in_sgn < 0.0 else p_r
						var line_in := tf.basis.x * (in_sgn * 0.16)
						_add_quad(mark_st, line_p0 + Vector3(0, 0.008, 0), line_p0 - line_in + Vector3(0, 0.008, 0), line_p1 - line_in + Vector3(0, 0.008, 0), line_p1 + Vector3(0, 0.008, 0), Vector3.UP)
						has_mark = true
					elif style == LaneStyle.GREEN_BUS_LANE:
						_add_quad(green_st, prev_l, prev_r, p_r, p_l, Vector3.UP)
						has_green = true

					# Painted white Transit Diamond marking every ~18m
					if (style == LaneStyle.RED_BUS_LANE or style == LaneStyle.GREEN_BUS_LANE or style == LaneStyle.BRT_CURBED) and int(accum_d / 18.0) != int((accum_d + ds) / 18.0):
						var dc := Vector3(p_c.x, y_c + 0.056, p_c.z)
						var fwd_d := (-tf.basis.z) * s_dir
						var rt_d := tf.basis.x * 0.72
						var d_top := dc + fwd_d * 1.45
						var d_bot := dc - fwd_d * 1.45
						var d_l := dc - rt_d
						var d_r := dc + rt_d
						_add_tri(mark_st, d_top, d_r, d_bot, Vector3.UP)
						_add_tri(mark_st, d_top, d_bot, d_l, Vector3.UP)
						has_mark = true

					# Low physical BRT separator curb along inner edge
					if style == LaneStyle.BRT_CURBED:
						var in_sgn2 := -s_dir
						var cb0 := (prev_l if in_sgn2 < 0.0 else prev_r) + Vector3(0, 0.08, 0)
						var cb1 := (p_l if in_sgn2 < 0.0 else p_r) + Vector3(0, 0.08, 0)
						_add_beam_seg(curb_st, cb0, cb1, 0.22, 0.16)
						has_curb = true

					# Overhead Twin DC Trolleybus Contact Wires (60cm apart at y = 5.55m!)
					if style == LaneStyle.TROLLEY_WIRE:
						var wy := y_c + 5.55
						var w1 := Vector3(p_c.x, wy, p_c.z) - tf.basis.x * 0.30
						var w2 := Vector3(p_c.x, wy, p_c.z) + tf.basis.x * 0.30
						_add_beam_seg(wire_st, prev_w1, w1, 0.036, 0.036)
						_add_beam_seg(wire_st, prev_w2, w2, 0.036, 0.036)
						has_wire = true

						# Street-side support pole & cantilever arm every ~28m
						if i == 1 or int(accum_d / 28.0) != int((accum_d + ds) / 28.0):
							var pole_base := p_c + tf.basis.x * (s_dir * (lane_w * 0.5 + 0.65))
							pole_base.y = Terrain.surface(pole_base.x, pole_base.z) if Terrain.active else 0.0
							var pole_top := pole_base + Vector3(0.0, 6.15, 0.0)
							_add_beam_seg(pole_st, pole_base, pole_top, 0.14, 0.14)
							var arm_end := Vector3(p_c.x, wy + 0.18, p_c.z) - tf.basis.x * (s_dir * 0.42)
							var arm_start := pole_base + Vector3(0.0, 5.75, 0.0)
							_add_beam_seg(pole_st, arm_start, arm_end, 0.075, 0.075)
							trolley_poles.append({"pos": Vector2(pole_base.x, pole_base.z), "r": 0.22, "kind": "trolley_pole"})
							has_pole = true

				prev_l = p_l
				prev_r = p_r
				var wy0 := y_c + 5.55
				prev_w1 = Vector3(p_c.x, wy0, p_c.z) - tf.basis.x * 0.30
				prev_w2 = Vector3(p_c.x, wy0, p_c.z) + tf.basis.x * 0.30
				accum_d += ds

	var holder := Node3D.new()
	holder.name = "BusLanesAndWires"
	parent.add_child(holder)

	if has_red:
		_commit_layer(holder, "RedBusLanes", red_st, _make_lane_mat(Color(0.64, 0.16, 0.15, 0.92), 0.78), false)
	if has_green:
		_commit_layer(holder, "GreenBusLanes", green_st, _make_lane_mat(Color(0.11, 0.46, 0.34, 0.90), 0.78), false)
	if has_mark:
		_commit_layer(holder, "BusLaneMarkings", mark_st, _make_lane_mat(Color(0.94, 0.95, 0.96, 0.95), 0.68), false)
	if has_curb:
		_commit_layer(holder, "BRTCurbs", curb_st, _make_lane_mat(Color(0.76, 0.77, 0.78, 1.0), 0.84), true)
	if has_wire:
		_commit_layer(holder, "TrolleyWires", wire_st, _make_lane_mat(Color(0.10, 0.11, 0.13, 1.0), 0.45, 0.75), false)
	if has_pole:
		_commit_layer(holder, "TrolleyPoles", pole_st, _make_lane_mat(Color(0.22, 0.25, 0.28, 1.0), 0.48, 0.65), true)

	return {"node": holder, "trolley_poles": trolley_poles}


static func _commit_layer(parent: Node3D, nm: String, st: SurfaceTool, mat: Material, shadow: bool) -> void:
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _make_lane_mat(col: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if col.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, nrm: Vector3) -> void:
	_add_tri(st, a, b, c, nrm)
	_add_tri(st, a, c, d, nrm)


static func _add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nrm: Vector3) -> void:
	st.set_normal(nrm); st.add_vertex(a)
	st.set_normal(nrm); st.add_vertex(b)
	st.set_normal(nrm); st.add_vertex(c)


static func _add_beam_seg(st: SurfaceTool, p0: Vector3, p1: Vector3, w: float, h: float) -> void:
	var dir := p1 - p0
	if dir.length_squared() < 1e-6:
		return
	var d := dir.normalized()
	var up := Vector3.UP if absf(d.y) < 0.92 else Vector3.RIGHT
	var rt := d.cross(up).normalized() * (w * 0.5)
	var u2 := rt.normalized().cross(d).normalized() * (h * 0.5)
	var a0 := p0 - rt - u2; var a1 := p0 + rt - u2; var a2 := p0 + rt + u2; var a3 := p0 - rt + u2
	var b0 := p1 - rt - u2; var b1 := p1 + rt - u2; var b2 := p1 + rt + u2; var b3 := p1 - rt + u2
	_add_quad(st, a3, a2, b2, b3, u2.normalized())
	_add_quad(st, a0, b0, b1, a1, -u2.normalized())
	_add_quad(st, a1, b1, b2, a2, rt.normalized())
	_add_quad(st, a0, a3, b3, b0, -rt.normalized())
