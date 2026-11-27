class_name BusStopBuilder
extends RefCounted

enum StopStyle {
	STANDARD = 0,     # 标准路侧公交站 (Metro 站牌 + 玻璃候车亭)
	RAPIDRIDE_BRT = 1,# 西雅图 RapidRide BRT 快速公交站 (标志性红黑拱棚 + 电子站牌 + ORCA)
	HUB_DUAL = 2,     # 双泊位大型公交枢纽站 (支持 18m 铰接车 / 双车同时停靠)
}

const STOP_STYLE_NAMES := ["标准公交站", "RapidRide BRT 站", "双泊位枢纽站"]
const STOP_STYLE_NAMES_EN := ["Standard Bus Stop", "RapidRide BRT Station", "Dual-Berth Hub Stop"]


static func style_name(idx: int) -> String:
	var i := clampi(idx, 0, STOP_STYLE_NAMES.size() - 1)
	return STOP_STYLE_NAMES_EN[i] if L10n.is_en() else STOP_STYLE_NAMES[i]


static func build_bus_stop(
	parent: Node3D,
	st_data: Dictionary,
	cjk_font: Font,
	station_lights: Array[OmniLight3D]
) -> Dictionary:
	var sid := int(st_data.get("id", 1))
	var st_name := L10n.station_display_name(str(st_data.get("name", L10n.t("公交站", "Bus Stop"))))
	var style := clampi(int(st_data.get("style", StopStyle.RAPIDRIDE_BRT)), 0, 2)
	var pos: Vector3 = st_data.get("pos", Vector3.ZERO)
	var fwd: Vector3 = (st_data.get("fwd", Vector3.FORWARD) as Vector3).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	var side := 1.0 if int(st_data.get("side", 1)) >= 0 else -1.0
	var road_half_w := float(st_data.get("road_half_w", 6.0))

	# Curb edge sits right on the outer edge of the road
	var curb_world := pos + right * (side * (road_half_w + 0.15))
	if Terrain.active:
		curb_world.y = Terrain.surface(curb_world.x, curb_world.z)
	var tf := Transform3D(Basis(right, up, -fwd), curb_world)

	var st_node := Node3D.new()
	st_node.name = "BusStop_%d" % sid
	st_node.transform = tf
	parent.add_child(st_node)

	var plat_len := 14.0 if style == StopStyle.STANDARD else (22.0 if style == StopStyle.RAPIDRIDE_BRT else 32.0)
	var plat_w := 2.4 if style == StopStyle.STANDARD else 2.85
	var plat_h := 0.22
	var plat_cx := side * (plat_w * 0.5)
	var outer_x := side * plat_w

	var mats := _stop_mats(style)

	# 1. Raised granite/concrete sidewalk boarding pad + tactile yellow warning strip + red-yellow curb paint
	_box(st_node, Vector3(plat_w, plat_h, plat_len), Vector3(plat_cx, plat_h * 0.5, 0.0), mats["paver"])
	_box(st_node, Vector3(0.24, 0.018, plat_len - 0.5), Vector3(side * 0.34, plat_h + 0.009, 0.0), mats["tactile"])
	_box(st_node, Vector3(0.14, plat_h + 0.01, plat_len), Vector3(side * 0.07, plat_h * 0.5, 0.0), mats["curb_paint"])

	# Painted white "BUS STOP" curb bay box on the adjacent asphalt lane
	var bay_cx := -side * 1.65
	_box(st_node, Vector3(3.0, 0.025, plat_len), Vector3(bay_cx, 0.03, 0.0), mats["asphalt_bay"])
	for ez: float in [-plat_len * 0.5, plat_len * 0.5]:
		_box(st_node, Vector3(3.0, 0.032, 0.18), Vector3(bay_cx, 0.034, ez), mats["white"])

	# 2. Shelter Canopy (Classic Seattle RapidRide Red Arch / Metro Charcoal Glass Shelter)
	var sh_len := 5.6 if style == StopStyle.STANDARD else (12.5 if style == StopStyle.RAPIDRIDE_BRT else 19.0)
	var sh_half := sh_len * 0.5
	var roof_y := plat_h + 2.75
	var roof_w := 2.25
	var roof_cx := outer_x - side * (roof_w * 0.5 - 0.05)
	var col_x := outer_x - side * 0.28

	var n_cols := 2 if style == StopStyle.STANDARD else (4 if style == StopStyle.RAPIDRIDE_BRT else 6)
	for ci in range(n_cols):
		var cz := lerpf(-sh_half + 0.45, sh_half - 0.45, float(ci) / float(maxi(1, n_cols - 1)))
		_cyl(st_node, 0.072, 2.75, Vector3(col_x, plat_h + 1.375, cz), mats["steel_dark"])
		_box(st_node, Vector3(roof_w - 0.2, 0.09, 0.10), Vector3(roof_cx, roof_y - 0.10, cz), mats["steel_dark"])

	_box(st_node, Vector3(roof_w, 0.14, sh_len + 0.35), Vector3(roof_cx, roof_y, 0.0), mats["roof_top"])
	_box(st_node, Vector3(roof_w - 0.1, 0.02, sh_len + 0.25), Vector3(roof_cx, roof_y - 0.075, 0.0), mats["soffit"])
	# Iconic bright fascia band (RapidRide Crimson / Metro Gold-Teal)
	_box(st_node, Vector3(0.06, 0.28, sh_len + 0.38), Vector3(roof_cx - side * (roof_w * 0.5), roof_y - 0.02, 0.0), mats["accent"])
	_box(st_node, Vector3(0.10, 0.02, sh_len - 0.6), Vector3(roof_cx, roof_y - 0.09, 0.0), mats["led"])

	# Back glass windscreen + benches + trash bin
	var wall_x := outer_x - side * 0.18
	_box(st_node, Vector3(0.028, 2.15, sh_len - 0.3), Vector3(wall_x, plat_h + 1.22, 0.0), mats["glass"])
	_box(st_node, Vector3(0.06, 0.06, sh_len - 0.2), Vector3(wall_x, plat_h + 2.30, 0.0), mats["steel_dark"])
	_box(st_node, Vector3(0.06, 0.06, sh_len - 0.2), Vector3(wall_x, plat_h + 0.16, 0.0), mats["steel_dark"])

	# Wooden/composite benches under shelter
	var bench_n := 1 if style == StopStyle.STANDARD else (2 if style == StopStyle.RAPIDRIDE_BRT else 3)
	for bi in range(bench_n):
		var bz := 0.0 if bench_n == 1 else lerpf(-sh_half + 2.4, sh_half - 2.4, float(bi) / float(bench_n - 1))
		_box(st_node, Vector3(0.46, 0.06, 2.2), Vector3(outer_x - side * 0.56, plat_h + 0.46, bz), mats["wood"])
		_box(st_node, Vector3(0.06, 0.42, 2.2), Vector3(outer_x - side * 0.36, plat_h + 0.70, bz), mats["wood"])
		for bl: float in [-0.85, 0.85]:
			_box(st_node, Vector3(0.40, 0.44, 0.06), Vector3(outer_x - side * 0.56, plat_h + 0.22, bz + bl), mats["steel_dark"])

	# 3. Iconic Seattle Bus Stop Flag Pole / RapidRide Real-Time LED Totem + ORCA Tap Pillar!
	var totem_z := -(sh_half + 1.35)
	var totem_x := side * 0.65
	if style == StopStyle.STANDARD:
		_cyl(st_node, 0.045, 3.1, Vector3(totem_x, plat_h + 1.55, totem_z), mats["steel_dark"])
		_box(st_node, Vector3(0.05, 0.62, 0.42), Vector3(totem_x, plat_h + 2.75, totem_z), mats["accent"])
		_label(st_node, "BUS", Vector3(totem_x - side * 0.035, plat_h + 2.75, totem_z), -side * 90.0, 64, 0.004, Color.WHITE, null)
	else:
		# Tall RapidRide / Hub Real-Time Arrival Totem with amber LED clock
		_box(st_node, Vector3(0.24, 3.55, 0.62), Vector3(totem_x, plat_h + 1.775, totem_z), mats["accent"])
		_box(st_node, Vector3(0.26, 0.56, 0.52), Vector3(totem_x, plat_h + 3.05, totem_z), mats["white"])
		_label(st_node, "BUS", Vector3(totem_x - side * 0.14, plat_h + 3.05, totem_z), -side * 90.0, 80, 0.0036, Color(0.76, 0.12, 0.14), null)
		_box(st_node, Vector3(0.26, 0.34, 0.52), Vector3(totem_x, plat_h + 2.38, totem_z), mats["cis_screen"])
		_label(st_node, "NEXT 2m", Vector3(totem_x - side * 0.14, plat_h + 2.38, totem_z), -side * 90.0, 36, 0.0034, Color(1.0, 0.72, 0.18), null)

		# Off-board ORCA Smart Card Reader Pillar
		var orca_z := sh_half + 1.25
		_cyl(st_node, 0.06, 1.05, Vector3(totem_x, plat_h + 0.525, orca_z), mats["steel_dark"])
		_box(st_node, Vector3(0.20, 0.28, 0.18), Vector3(totem_x, plat_h + 1.14, orca_z), mats["orca_blue"])
		_box(st_node, Vector3(0.14, 0.12, 0.19), Vector3(totem_x, plat_h + 1.18, orca_z), mats["tap_green"])

	# 4. Crisp 3D Floating Stop Name Sign + Waiting Passenger Counter
	var lbl := Label3D.new()
	lbl.text = st_name
	if cjk_font != null:
		lbl.font = cjk_font
	lbl.font_size = 64
	lbl.pixel_size = 0.0070
	lbl.modulate = Color(0.98, 0.99, 1.0)
	lbl.outline_modulate = Color(0.06, 0.11, 0.18)
	lbl.outline_size = 18
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.visibility_range_end = 460.0
	lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lbl.position = Vector3(plat_cx, plat_h + 3.85, 0.0)
	st_node.add_child(lbl)

	var wait_lbl := Label3D.new()
	wait_lbl.text = ""
	if cjk_font != null:
		wait_lbl.font = cjk_font
	wait_lbl.font_size = 48
	wait_lbl.pixel_size = 0.0066
	wait_lbl.modulate = Color(0.46, 0.94, 0.70)
	wait_lbl.outline_modulate = Color(0.05, 0.09, 0.14)
	wait_lbl.outline_size = 14
	wait_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	wait_lbl.visibility_range_end = 340.0
	wait_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wait_lbl.position = Vector3(plat_cx, plat_h + 3.35, 0.0)
	st_node.add_child(wait_lbl)

	# Warm under-canopy night light
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.93, 0.80)
	light.light_energy = 0.0
	light.visible = false
	light.omni_range = 14.0
	light.distance_fade_enabled = true
	light.distance_fade_begin = 90.0
	light.distance_fade_length = 30.0
	light.position = Vector3(roof_cx, plat_h + 2.55, 0.0)
	st_node.add_child(light)
	station_lights.append(light)

	# Precompute world-space waiting passenger slots safely behind the yellow tactile edge
	var waiting_slots: Array[Vector3] = []
	var slot_cols := maxi(6, int(round(plat_len / 1.9)))
	var slot_span := plat_len * 0.5 - 1.6
	for row_i in range(2):
		var wx_local := side * (0.85 + float(row_i) * 0.65)
		for col_i in range(slot_cols):
			var wz_local := lerpf(-slot_span, slot_span, float(col_i) / float(maxi(1, slot_cols - 1)))
			var wp := tf * Vector3(wx_local, plat_h + 0.02, wz_local)
			if Terrain.active:
				wp.y = Terrain.surface(wp.x, wp.z) + plat_h + 0.02
			waiting_slots.append(wp)

	var entry_pt := tf * Vector3(side * (plat_w * 0.65), plat_h, plat_len * 0.5 + 1.5)
	var exit_pt := tf * Vector3(side * (plat_w * 0.65), plat_h, -plat_len * 0.5 - 1.5)
	if Terrain.active:
		entry_pt.y = Terrain.surface(entry_pt.x, entry_pt.z)
		exit_pt.y = Terrain.surface(exit_pt.x, exit_pt.z)

	return {
		"id": sid,
		"node": st_node,
		"pos": curb_world,
		"fwd": fwd,
		"side": side,
		"plat_top": plat_h,
		"plat_half_len": plat_len * 0.5,
		"waiting_slots": waiting_slots,
		"entry_point": entry_pt,
		"exit_point": exit_pt,
		"name_label": lbl,
		"wait_label": wait_lbl,
	}


static func _stop_mats(style: int) -> Dictionary:
	var accent_col := Color(0.09, 0.38, 0.68) if style == StopStyle.STANDARD else (Color(0.76, 0.13, 0.15) if style == StopStyle.RAPIDRIDE_BRT else Color(0.10, 0.52, 0.44))
	return {
		"paver": _m(Color(0.74, 0.75, 0.76), 0.86, 0.0),
		"tactile": _m(Color(0.94, 0.78, 0.14), 0.72, 0.0),
		"curb_paint": _m(Color(0.86, 0.22, 0.16) if style == StopStyle.RAPIDRIDE_BRT else Color(0.92, 0.74, 0.14), 0.78, 0.0),
		"asphalt_bay": _m(Color(0.56, 0.16, 0.16, 0.85) if style == StopStyle.RAPIDRIDE_BRT else Color(0.24, 0.26, 0.30, 0.70), 0.84, 0.0, true),
		"white": _m(Color(0.95, 0.96, 0.97), 0.70, 0.0),
		"steel_dark": _m(Color(0.15, 0.17, 0.20), 0.42, 0.72),
		"roof_top": _m(Color(0.26, 0.29, 0.33), 0.50, 0.45),
		"soffit": _m(Color(0.86, 0.87, 0.88), 0.65, 0.10),
		"accent": _m(accent_col, 0.32, 0.25),
		"wood": _m(Color(0.52, 0.34, 0.18), 0.72, 0.0),
		"glass": _m(Color(0.24, 0.38, 0.46, 0.34), 0.12, 0.10, true),
		"led": _emit(Color(0.98, 0.96, 0.90), Color(1.0, 0.95, 0.84), 1.3),
		"cis_screen": _m(Color(0.05, 0.06, 0.08), 0.30, 0.1),
		"orca_blue": _m(Color(0.08, 0.42, 0.68), 0.35, 0.2),
		"tap_green": _emit(Color(0.14, 0.78, 0.44), Color(0.18, 0.96, 0.52), 1.2),
	}


static func _m(col: Color, rough: float, metal: float, alpha: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func _emit(alb: Color, em: Color, energy: float) -> StandardMaterial3D:
	var m := _m(alb, 0.25, 0.0)
	m.emission_enabled = true
	m.emission = em
	m.emission_energy_multiplier = energy
	return m


static func _box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.visibility_range_end = 500.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 12
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.visibility_range_end = 420.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _label(parent: Node3D, txt: String, pos: Vector3, rot_y: float, fsz: int, px: float, col: Color, font: Font) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	if font != null:
		l.font = font
	l.font_size = fsz
	l.pixel_size = px
	l.modulate = col
	l.position = pos
	l.rotation_degrees = Vector3(0.0, rot_y, 0.0)
	l.visibility_range_end = 220.0
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(l)
	return l
