class_name BusBuilder
extends RefCounted

const WHEEL_RADIUS := 0.49
const WHEEL_WIDTH := 0.28
const FLOOR_Y := 0.38


static func build_bus(
	spec: Dictionary,
	route_badge: String = "E",
	dest_text: String = "DOWNTOWN SEATTLE",
	badge_color: Color = Color(0.95, 0.62, 0.10)
) -> Dictionary:
	var root := Node3D.new()
	root.name = "BusVehicle"

	var sections_count := clampi(int(spec.get("sections", 1)), 1, 2)
	var front_len := float(spec.get("section_len", 12.2))
	var rear_len := float(spec.get("rear_section_len", 7.6)) if sections_count == 2 else 0.0
	var width := float(spec.get("width", 2.58))
	var body_h := float(spec.get("height", 3.18))
	var double_decker := bool(spec.get("double_decker", false))
	var trolley := bool(spec.get("trolley", false))
	var vintage := bool(spec.get("vintage", false))
	var bike_rack := bool(spec.get("bike_rack", false))
	var nose_kind := str(spec.get("nose", "xcelsior"))
	var roof_kind := str(spec.get("roof", "hvac_pod"))
	var doors_front_sec := int(spec.get("doors_front_sec", 2))
	var doors_rear_sec := int(spec.get("doors_rear_sec", 1 if sections_count == 2 else 0))

	var b_arr: Array = spec.get("body_color", [0.95, 0.96, 0.97])
	var a_arr: Array = spec.get("accent_color", [0.92, 0.72, 0.12])
	var s2_arr: Array = spec.get("stripe2_color", [0.08, 0.42, 0.52])
	var r_arr: Array = spec.get("roof_color", [0.88, 0.90, 0.92])
	var st_arr: Array = spec.get("seat_color", [0.14, 0.40, 0.58])

	var body_col := Color(float(b_arr[0]), float(b_arr[1]), float(b_arr[2]))
	var accent_col := Color(float(a_arr[0]), float(a_arr[1]), float(a_arr[2]))
	var stripe2_col := Color(float(s2_arr[0]), float(s2_arr[1]), float(s2_arr[2]))
	var roof_col := Color(float(r_arr[0]), float(r_arr[1]), float(r_arr[2]))
	var seat_col := Color(float(st_arr[0]), float(st_arr[1]), float(st_arr[2]))

	var body_sh := load("res://shaders/bus_body_pbr.gdshader") as Shader
	var cab_sh := load("res://shaders/bus_cab_pbr.gdshader") as Shader
	var glass_sh := load("res://shaders/bus_glass_pbr.gdshader") as Shader
	var lamp_sh := load("res://shaders/bus_lamp_pbr.gdshader") as Shader

	# 6-Set PBR Texture Workflow (Body_Main, Cockpit_Dash, Interior_Trim, Wheels_Chassis, Glass_Lights, Floor_Tile)
	var body_maps := BusPBRTextures.get_body_panel_maps()
	var seat_maps := BusPBRTextures.get_seat_fabric_maps(seat_col)
	var floor_maps := BusPBRTextures.get_floor_tile_maps()
	var tire_side_maps := BusPBRTextures.get_tire_sidewall_maps()
	var tire_tread_maps := BusPBRTextures.get_tire_tread_maps()

	# Set 1: Body_Main (Clearcoat Metallic Paint + Panel Seam Normal + ORM)
	var mat_body := _shader_body(body_sh, body_col, 0.22 if not vintage else 0.14, 0.20 if not vintage else 0.30, 0.92 if not vintage else 0.68, 0.38, body_maps)
	var mat_accent := _shader_body(body_sh, accent_col, 0.26 if not vintage else 0.16, 0.19, 0.94, 0.24, body_maps)
	var mat_stripe2 := _shader_body(body_sh, stripe2_col, 0.28 if not vintage else 0.58, 0.22, 0.88, 0.20, body_maps)
	var mat_roof := _shader_body(body_sh, roof_col, 0.34, 0.42, 0.30, 0.45, body_maps)

	var mat_dark := ShaderMaterial.new()
	mat_dark.shader = cab_sh
	mat_dark.set_shader_parameter("base_color", Color(0.13, 0.14, 0.16))
	mat_dark.set_shader_parameter("is_wood", 0.0)
	mat_dark.set_shader_parameter("rough_val", 0.56)
	mat_dark.set_shader_parameter("metal_val", 0.20)

	var mat_wood := ShaderMaterial.new()
	mat_wood.shader = cab_sh
	mat_wood.set_shader_parameter("base_color", Color(0.46, 0.27, 0.14))
	mat_wood.set_shader_parameter("is_wood", 1.0)

	# Set 6: Floor_Tile (Seamless Anti-Slip Transit Vinyl Flooring: Albedo + Normal + ORM)
	var mat_floor := _make_orm_mat(
		Color(0.92, 0.93, 0.94) if not vintage else Color(0.36, 0.26, 0.19),
		floor_maps["albedo"] as Texture2D if not vintage else null,
		floor_maps["normal"] as Texture2D if not vintage else null,
		floor_maps["orm"] as Texture2D if not vintage else null,
		0.78, 0.0, Vector3(4.5, 13.0, 1.0)
	)

	var mat_ceiling := _make_mat(Color(0.88, 0.89, 0.91) if not vintage else Color(0.86, 0.81, 0.70), 0.72, 0.04)
	mat_ceiling.emission_enabled = true
	mat_ceiling.emission = Color(0.94, 0.93, 0.90) if not vintage else Color(0.94, 0.85, 0.68)
	mat_ceiling.emission_energy_multiplier = 0.16

	var mat_lining := _make_mat(Color(0.82, 0.83, 0.85) if not vintage else Color(0.64, 0.48, 0.30), 0.58, 0.04)
	var mat_rubber := _make_mat(Color(0.125, 0.130, 0.138), 0.88, 0.0)

	# Set 4: Wheels_Chassis (Radial Tire Sidewall with Lettering + Tread Grooves + Alloy Rim + Brake Rotor)
	var mat_tire := _make_orm_mat(Color(0.94, 0.94, 0.94), tire_tread_maps["albedo"] as Texture2D, tire_tread_maps["normal"] as Texture2D, tire_tread_maps["orm"] as Texture2D, 0.88, 0.0, Vector3(1.0, 2.0, 1.0))
	var mat_tire_side := _make_orm_mat(Color(0.94, 0.94, 0.94), tire_side_maps["albedo"] as Texture2D, tire_side_maps["normal"] as Texture2D, tire_side_maps["orm"] as Texture2D, 0.86, 0.0, Vector3.ONE)
	var mat_rim := _make_mat(Color(0.78, 0.81, 0.85), 0.20, 0.92)
	var mat_chrome := _make_mat(Color(0.88, 0.90, 0.93), 0.12, 1.0)
	var mat_rotor := _make_mat(Color(0.56, 0.58, 0.62), 0.34, 0.90)
	var mat_caliper := _make_mat(Color(0.66, 0.16, 0.14), 0.42, 0.35)
	var mat_brass := _make_mat(Color(0.86, 0.69, 0.26), 0.22, 0.95)
	var mat_yellow := _make_mat(Color(0.93, 0.76, 0.14), 0.42, 0.06)
	var mat_safety_red := _make_mat(Color(0.86, 0.16, 0.14), 0.36, 0.05)
	var mat_bellows := _make_mat(Color(0.16, 0.17, 0.18), 0.84, 0.02)

	# Set 3: Interior_Trim (Woven Moquette Upholstery: Albedo + Normal + ORM)
	var mat_seat := _make_orm_mat(Color(0.94, 0.94, 0.94), seat_maps["albedo"] as Texture2D, seat_maps["normal"] as Texture2D, seat_maps["orm"] as Texture2D, 0.88, 0.0, Vector3(2.4, 2.4, 1.0))

	var mat_cabin_lcd := StandardMaterial3D.new()
	mat_cabin_lcd.albedo_texture = CabTextureGen.get_cabin_lcd_tex()
	mat_cabin_lcd.emission_enabled = true
	mat_cabin_lcd.emission = Color(0.95, 0.98, 1.0)
	mat_cabin_lcd.emission_texture = CabTextureGen.get_cabin_lcd_tex()
	mat_cabin_lcd.emission_energy_multiplier = 1.25
	mat_cabin_lcd.roughness = 0.22

	# Set 5: Glass_Lights (Ceramic Frit Border + Wiper Sweep Arc + Parabolic LED Lamp Reflectors)
	var mat_glass := ShaderMaterial.new()
	mat_glass.shader = glass_sh
	mat_glass.set_shader_parameter("tint_color", Color(0.08, 0.14, 0.19))
	mat_glass.set_shader_parameter("base_alpha", 0.34)
	mat_glass.set_shader_parameter("is_windshield", 0.0)
	mat_glass.set_shader_parameter("frit_width", 0.045)

	var mat_cab_glass := ShaderMaterial.new()
	mat_cab_glass.shader = glass_sh
	mat_cab_glass.set_shader_parameter("tint_color", Color(0.09, 0.16, 0.22))
	mat_cab_glass.set_shader_parameter("base_alpha", 0.14)
	mat_cab_glass.set_shader_parameter("is_windshield", 1.0)
	mat_cab_glass.set_shader_parameter("frit_width", 0.042)

	var mat_part_glass := ShaderMaterial.new()
	mat_part_glass.shader = glass_sh
	mat_part_glass.set_shader_parameter("tint_color", Color(0.38, 0.52, 0.58))
	mat_part_glass.set_shader_parameter("base_alpha", 0.28)
	mat_part_glass.set_shader_parameter("is_windshield", 0.0)
	mat_part_glass.set_shader_parameter("frit_width", 0.025)

	var mat_headlight := _lamp_mat(lamp_sh, Color(1.0, 0.96, 0.86), 2.8, 4.0, 2.0)
	var mat_taillight := _lamp_mat(lamp_sh, Color(1.0, 0.12, 0.10), 1.6, 4.0, 2.0)
	var mat_brake := _lamp_mat(lamp_sh, Color(1.0, 0.08, 0.06), 0.35, 5.0, 2.0)
	var mat_turn_l := _lamp_mat(lamp_sh, Color(1.0, 0.64, 0.06), 0.0, 3.0, 2.0)
	var mat_turn_r := _lamp_mat(lamp_sh, Color(1.0, 0.64, 0.06), 0.0, 3.0, 2.0)
	var mat_marker_amber := _emit_mat(Color(0.94, 0.66, 0.12), Color(1.0, 0.68, 0.14), 1.4)
	var mat_marker_red := _emit_mat(Color(0.92, 0.14, 0.12), Color(1.0, 0.16, 0.12), 1.4)
	var mat_cove_light := _emit_mat(Color(0.94, 0.94, 0.90), Color(1.0, 0.95, 0.86), 1.05)
	var mat_door_led := _emit_mat(Color(0.12, 0.35, 0.18), Color(0.18, 0.96, 0.48), 0.0)
	var mat_stop_btn := _emit_mat(Color(0.88, 0.16, 0.12), Color(1.0, 0.24, 0.14), 0.80)

	var led_tex := CabTextureGen.get_led_headsign_tex(route_badge, dest_text, badge_color)
	var mat_led_sign := StandardMaterial3D.new()
	mat_led_sign.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_led_sign.albedo_texture = led_tex

	var pole_mat: Material = mat_brass if vintage else mat_yellow

	var section_nodes: Array[Node3D] = []
	var gangway_nodes: Array[Node3D] = []
	var door_leaves: Array[Dictionary] = []
	var ramp_node: Node3D = null
	var wheel_spinners: Array[Node3D] = []
	var front_wheel_pivots: Array[Node3D] = []
	var trolley_poles: Array[Node3D] = []
	var onboard_pax_nodes: Array[Node3D] = []
	var onboard_pax_rigs: Array[Dictionary] = []
	var door_world_anchors: Array[Node3D] = []
	var door_portals: Array[Dictionary] = []
	var interior_lights: Array[OmniLight3D] = []
	var head_spot: SpotLight3D = null
	var cab_anchor: Node3D = null
	var interior_anchor: Node3D = null
	var rear_door_cam_anchor: Node3D = null
	var steering_wheel: Node3D = null
	var cab_controls: Dictionary = {}
	var nav_screen_mat: StandardMaterial3D = null
	var door_cctv_mat: StandardMaterial3D = null
	var cab_style := "vintage" if vintage else ("double_decker" if double_decker else ("sleek_ev" if nose_kind == "sleek" else "xcelsior"))

	for idx in range(sections_count):
		var is_front := (idx == 0)
		var is_rear := (idx == sections_count - 1)
		var sec_len := front_len if is_front else rear_len
		var hw := width * 0.5
		var hl := sec_len * 0.5

		var sec := Node3D.new()
		sec.name = "BusSection_%d" % idx
		root.add_child(sec)
		section_nodes.append(sec)

		# Lower deck ceiling & roof height
		var lower_roof_y := 2.34 if double_decker else (body_h - 0.14)
		var win_bot_y := 1.06
		var win_top_y := 2.18 if double_decker else (lower_roof_y - 0.24)
		var win_h := win_top_y - win_bot_y
		var win_mid_y := (win_bot_y + win_top_y) * 0.5

		# Determine axle Z positions along this section
		var axle_zs: Array[float] = []
		if is_front and sections_count == 1:
			axle_zs.append(-hl + 2.35) # Steerable front axle
			if double_decker and sec_len >= 11.8:
				axle_zs.append(hl - 3.65) # Drive axle
				axle_zs.append(hl - 2.25) # Tag rear axle (3-axle Enviro500)
			else:
				axle_zs.append(hl - 2.95) # Rear drive axle
		elif is_front and sections_count == 2:
			axle_zs.append(-hl + 2.25) # Steerable front axle
			axle_zs.append(hl - 1.95)  # Middle drive axle
		else:
			axle_zs.append(hl - 2.55)  # Articulated trailer rear axle

		# Determine right-side (+X) doorway Z centers
		var door_zs: Array[float] = []
		var door_half_w := 0.56 # 1.12m clear double-leaf bus doorway
		if is_front:
			if nose_kind == "half_cab":
				# Classic 1956 Routemaster: rear boarding platform at +hl - 0.85
				door_zs.append(hl - 0.95)
			else:
				# Front boarding door directly behind front bumper
				door_zs.append(-hl + 1.08)
				if doors_front_sec >= 2:
					# Mid exit door safely between front and rear axles
					door_zs.append(0.35 if sections_count == 1 else 0.20)
		elif doors_rear_sec >= 1:
			door_zs.append(-0.35)

		# 1. Floor deck & lower chassis frame
		var deck_front_z := -hl + (0.28 if is_front else 0.10)
		var deck_rear_z := hl - (0.26 if is_rear else 0.10)
		var deck_len := deck_rear_z - deck_front_z
		var deck_mid_z := (deck_front_z + deck_rear_z) * 0.5
		_add_box(sec, Vector3(width - 0.14, 0.10, deck_len), Vector3(0.0, FLOOR_Y - 0.05, deck_mid_z), mat_dark)
		_add_box(sec, Vector3(width - 0.18, 0.03, deck_len - 0.08), Vector3(0.0, FLOOR_Y + 0.015, deck_mid_z), mat_floor)

		# Wheelchair priority zone blue pad near front/mid cabin on modern buses
		if is_front and not vintage:
			var mat_ada := _make_mat(Color(0.14, 0.42, 0.78), 0.72, 0.02)
			_add_box(sec, Vector3(0.76, 0.008, 1.35), Vector3(-hw + 0.52, FLOOR_Y + 0.032, -hl + 3.45), mat_ada)

		# Raised rear engine step deck on rear section
		if is_rear and not vintage and not double_decker:
			var step_z0 := axle_zs[axle_zs.size() - 1] - 0.75
			var step_len := (hl - 0.32) - step_z0
			if step_len > 1.2:
				_add_box(sec, Vector3(width - 0.22, 0.24, step_len), Vector3(0.0, FLOOR_Y + 0.14, step_z0 + step_len * 0.5), mat_floor)
				_add_box(sec, Vector3(width - 0.24, 0.03, 0.08), Vector3(0.0, FLOOR_Y + 0.26, step_z0), mat_yellow)

		# 2. Wheel wells, 36-seg spinning rubber tires (with sidewall lettering), 10 lug bolts, valve stems, brake rotors & visible air suspension!
		for ax_i in range(axle_zs.size()):
			var az := axle_zs[ax_i]
			var is_steerable := (is_front and ax_i == 0)
			var is_dual := (not is_steerable and not (double_decker and ax_i == 2))
			_build_bus_axle(
				sec, az, width, is_steerable, is_dual, vintage,
				mat_tire, mat_tire_side, mat_rim, mat_dark, mat_chrome, mat_rotor, mat_caliper, mat_brass,
				wheel_spinners, front_wheel_pivots
			)
			# Interior wheel-arch bench boxes inside the cabin
			for w_side: float in [-1.0, 1.0]:
				var wb := _add_box(sec, Vector3(0.54, 0.44, 1.24), Vector3(w_side * (hw - 0.34), FLOOR_Y + 0.22, az), mat_dark)
				wb.visibility_range_end = 100.0

		# Visible rear stainless exhaust pipe (diesel/hybrid) or high-voltage conduit under chassis
		if is_rear and not bool(spec.get("electric", false)) and not trolley:
			var exh := _add_cyl(sec, 0.048, 1.15, Vector3(-hw + 0.42, 0.30, hl - 0.85), mat_chrome, Vector3(90.0, 0.0, 0.0), 14)
			exh.visibility_range_end = 40.0
			var tip := _add_cyl(sec, 0.056, 0.22, Vector3(-hw + 0.42, 0.29, hl - 0.26), mat_chrome, Vector3(90.0, 0.0, 0.0), 16)
			tip.visibility_range_end = 40.0

		# 3. Side Walls, Livery Stripes, Wheel-Arch Cutouts, Windows & Right-Side Curb Doors!
		var z_wall_f := -hl + (1.56 if (is_front and nose_kind != "half_cab") else (1.80 if is_front else 0.14))
		var z_wall_r := hl - (0.36 if is_rear else 0.14)

		# Build continuous lower waist + livery + panoramic windows on LEFT (-X) side (always solid, no doors)
		_build_side_wall_spans(
			sec, -1.0, hw,
			[Vector2(-hl + (0.48 if (is_front and nose_kind != "half_cab") else (1.75 if is_front else 0.14)), z_wall_r)],
			axle_zs, win_bot_y, win_top_y, lower_roof_y, vintage,
			mat_body, mat_accent, mat_stripe2, mat_lining, mat_dark, mat_rubber, mat_glass, mat_wood
		)

		# Build segmented RIGHT (+X) side wall with real open portals for each bus doorway!
		var right_spans: Array[Vector2] = []
		var cursor_z := -hl + (0.42 if (is_front and nose_kind != "half_cab") else (1.75 if is_front else 0.14))
		var sorted_doors := door_zs.duplicate()
		sorted_doors.sort()
		for dz: float in sorted_doors:
			if dz - door_half_w > cursor_z + 0.16:
				right_spans.append(Vector2(cursor_z, dz - door_half_w))
			cursor_z = dz + door_half_w
		if z_wall_r > cursor_z + 0.16:
			right_spans.append(Vector2(cursor_z, z_wall_r))

		_build_side_wall_spans(
			sec, 1.0, hw, right_spans, axle_zs, win_bot_y, win_top_y, lower_roof_y, vintage,
			mat_body, mat_accent, mat_stripe2, mat_lining, mat_dark, mat_rubber, mat_glass, mat_wood
		)

		# Upper cantrail fascia band above lower-deck windows & doors
		var cantrail_len := sec_len - (0.56 if is_front else 0.24) - (0.32 if is_rear else 0.0)
		var cantrail_z := (0.14 if is_front else 0.0) - (0.12 if is_rear else 0.0)
		for cr_s: float in [-1.0, 1.0]:
			_add_box(sec, Vector3(0.09, 0.24, cantrail_len), Vector3(cr_s * (hw - 0.045), lower_roof_y - 0.10, cantrail_z), mat_body)
			_add_box(sec, Vector3(0.10, 0.06, cantrail_len), Vector3(cr_s * (hw - 0.042), lower_roof_y - 0.20, cantrail_z), mat_accent)

		# Build Animated Curbside (+X) Bus Doors, Thresholds, Boarding Portals & ADA Wheelchair Ramp!
		for d_idx in range(sorted_doors.size()):
			var dz: float = float(sorted_doors[d_idx])
			var is_first_door := (is_front and d_idx == 0)
			# Yellow safety step threshold
			_add_box(sec, Vector3(0.18, 0.032, door_half_w * 2.0), Vector3(hw - 0.10, FLOOR_Y + 0.02, dz), mat_yellow)
			# Doorway portal frames + overhead green boarding LED strip
			for d_edge: float in [dz - door_half_w, dz + door_half_w]:
				_add_box(sec, Vector3(0.09, (lower_roof_y - 0.24) - FLOOR_Y, 0.07), Vector3(hw - 0.04, (FLOOR_Y + lower_roof_y - 0.24) * 0.5, d_edge), mat_dark)
			_add_box(sec, Vector3(0.04, 0.045, door_half_w * 1.9), Vector3(hw + 0.01, lower_roof_y - 0.22, dz), mat_door_led)

			# Boarding world anchors for PassengerSim
			var d_anc := Node3D.new()
			d_anc.position = Vector3(hw + 0.18, FLOOR_Y - 0.04, dz)
			sec.add_child(d_anc)
			door_world_anchors.append(d_anc)

			# Mount overhead Rear/Middle Door CCTV Camera Anchor looking down at the doorway & curb!
			if (not is_first_door) or (sorted_doors.size() == 1 and is_rear):
				var dcam := Node3D.new()
				dcam.name = "RearDoorCamAnchor"
				dcam.position = Vector3(hw - 1.12, lower_roof_y - 0.24, dz - 0.65)
				sec.add_child(dcam)
				dcam.look_at_from_position(dcam.position, Vector3(hw + 0.55, FLOOR_Y + 0.45, dz + 0.15), Vector3.UP)
				rear_door_cam_anchor = dcam

			var d_inner := Node3D.new()
			d_inner.position = Vector3(hw - 0.58, FLOOR_Y + 0.02, dz)
			sec.add_child(d_inner)

			var d_aisle := Node3D.new()
			d_aisle.position = Vector3(0.0, FLOOR_Y + 0.02, dz + (0.65 if d_idx == 0 else -0.55))
			sec.add_child(d_aisle)

			door_portals.append({
				"outer": d_anc,
				"inner": d_inner,
				"aisle": d_aisle,
				"side": 1.0,
			})

			# Open rear platform on 1956 Routemaster has brass pole instead of closing door
			if nose_kind == "half_cab":
				_add_cyl(sec, 0.024, lower_roof_y - FLOOR_Y - 0.1, Vector3(hw - 0.14, (FLOOR_Y + lower_roof_y) * 0.5, dz), mat_brass, Vector3.ZERO)
			else:
				var door_h := (lower_roof_y - 0.26) - (FLOOR_Y - 0.06)
				var door_cy := (FLOOR_Y - 0.06) + door_h * 0.5
				for leaf_dir: float in [-1.0, 1.0]:
					var leaf := Node3D.new()
					var closed_z := dz + leaf_dir * (door_half_w * 0.5)
					leaf.position = Vector3(hw - 0.015, door_cy, closed_z)
					sec.add_child(leaf)
					# Full-height transit bus glass door with black frame & livery kick panel
					_add_box(leaf, Vector3(0.045, door_h, door_half_w - 0.02), Vector3.ZERO, mat_dark if not vintage else mat_accent)
					_add_box(leaf, Vector3(0.052, door_h * 0.72, door_half_w - 0.14), Vector3(0.0, 0.12, 0.0), mat_glass)
					_add_box(leaf, Vector3(0.050, door_h * 0.22, door_half_w - 0.06), Vector3(0.0, -door_h * 0.36, 0.0), mat_accent)
					# Yellow safety grab rail inside door leaf
					_add_box(leaf, Vector3(0.032, 0.032, door_half_w - 0.18), Vector3(-0.045, -0.14, 0.0), pole_mat)
					door_leaves.append({
						"node": leaf,
						"sec": sec,
						"door_z": dz,
						"base_x": hw - 0.015,
						"side": 1.0,
						"closed_z": closed_z,
						"dir": leaf_dir,
						"is_front_door": is_first_door,
						"vintage": vintage,
					})

			# Retractable ADA Wheelchair Ramp at the front boarding door on modern low-floor buses
			if is_first_door and not vintage and ramp_node == null:
				ramp_node = Node3D.new()
				ramp_node.name = "WheelchairRamp"
				ramp_node.position = Vector3(hw - 0.18, FLOOR_Y - 0.01, dz)
				sec.add_child(ramp_node)
				_add_box(ramp_node, Vector3(0.62, 0.028, door_half_w * 1.72), Vector3.ZERO, mat_dark)
				_add_box(ramp_node, Vector3(0.06, 0.032, door_half_w * 1.72), Vector3(0.29, 0.0, 0.0), mat_yellow)
				_add_box(ramp_node, Vector3(0.58, 0.030, 0.045), Vector3(0.0, 0.008, -door_half_w * 0.84), mat_yellow)
				_add_box(ramp_node, Vector3(0.58, 0.030, 0.045), Vector3(0.0, 0.008, door_half_w * 0.84), mat_yellow)

			# Interior doorway glass modesty screens + 16-seg yellow stanchions + red STOP bell buttons!
			for d_edge_off: float in [dz - door_half_w - 0.08, dz + door_half_w + 0.08]:
				if d_edge_off > -hl + 0.65 and d_edge_off < hl - 0.55:
					_add_box(sec, Vector3(0.48, 0.96, 0.028), Vector3(hw - 0.34, FLOOR_Y + 0.68, d_edge_off), mat_part_glass).visibility_range_end = 40.0
					_add_box(sec, Vector3(0.50, 0.035, 0.04), Vector3(hw - 0.34, FLOOR_Y + 1.18, d_edge_off), pole_mat).visibility_range_end = 40.0
					_add_cyl(sec, 0.020, lower_roof_y - FLOOR_Y - 0.12, Vector3(hw - 0.58, (FLOOR_Y + lower_roof_y) * 0.5, d_edge_off), pole_mat, Vector3.ZERO, 16).visibility_range_end = 40.0
					# Stanchion floor & ceiling mounting flanges (LOD 0: 0..15m)
					_add_cyl(sec, 0.042, 0.024, Vector3(hw - 0.58, FLOOR_Y + 0.04, d_edge_off), mat_chrome, Vector3.ZERO, 12).visibility_range_end = 15.0
					_add_box(sec, Vector3(0.048, 0.095, 0.042), Vector3(hw - 0.60, FLOOR_Y + 1.04, d_edge_off), mat_yellow).visibility_range_end = 15.0
					_add_box(sec, Vector3(0.026, 0.036, 0.048), Vector3(hw - 0.612, FLOOR_Y + 1.04, d_edge_off), mat_stop_btn).visibility_range_end = 15.0

		# Emergency Safety Hammers (安全锤) mounted on interior window pillars (LOD 0: 0..15m)!
		for ham_side: float in [-1.0, 1.0]:
			for ham_z: float in [-hl * 0.35, hl * 0.32]:
				if absf(ham_z) < hl - 1.2:
					var hx := ham_side * (hw - 0.11)
					var hy := win_bot_y + 0.52
					_add_box(sec, Vector3(0.025, 0.18, 0.045), Vector3(hx, hy, ham_z), mat_dark).visibility_range_end = 15.0
					_add_cyl(sec, 0.011, 0.15, Vector3(hx - ham_side * 0.018, hy - 0.01, ham_z), mat_safety_red, Vector3.ZERO, 10).visibility_range_end = 15.0
					_add_box(sec, Vector3(0.020, 0.024, 0.088), Vector3(hx - ham_side * 0.018, hy + 0.058, ham_z), mat_chrome).visibility_range_end = 15.0

		# Side curbside LED route indicator beside front door
		if is_front and not vintage:
			_add_box(sec, Vector3(0.04, 0.22, 1.16), Vector3(hw - 0.01, win_top_y - 0.14, -hl + 2.45), mat_dark)
			_add_quad(sec, Vector2(1.10, 0.18), Vector3(hw + 0.016, win_top_y - 0.14, -hl + 2.45), Vector3(0.0, 90.0, 0.0), mat_led_sign)

		# 4. Lower-Deck Ceiling, Cove Lights, Handrails, Hanging Straps, Seats & Passengers
		_add_box(sec, Vector3(width - 0.16, 0.04, deck_len - 0.20), Vector3(0.0, lower_roof_y - 0.06, deck_mid_z), mat_ceiling)
		for side_l: float in [-0.52, 0.52]:
			_add_box(sec, Vector3(0.16, 0.025, deck_len - 1.2), Vector3(side_l, lower_roof_y - 0.085, deck_mid_z), mat_cove_light)

		# Interior overhead Next-Stop Passenger Information LCD Display
		if is_front:
			var lcd_z := -hl + 2.65
			_add_box(sec, Vector3(0.84, 0.22, 0.065), Vector3(0.06, lower_roof_y - 0.26, lcd_z), mat_dark)
			_add_quad(sec, Vector2(0.78, 0.18), Vector3(0.06, lower_roof_y - 0.26, lcd_z + 0.036), Vector3.ZERO, mat_cabin_lcd)

		# Overhead longitudinal 16-segment grab rails & hanging straps (LOD 0: straps cull at 15m, rails at 40m!)
		var rail_y := lower_roof_y - 0.34
		var rail_z0 := -hl + (2.4 if is_front else 0.45)
		var rail_z1 := hl - (0.95 if is_rear else 0.45)
		for rail_s: float in [-0.42, 0.42]:
			_add_cyl(sec, 0.017, rail_z1 - rail_z0, Vector3(rail_s, rail_y, (rail_z0 + rail_z1) * 0.5), pole_mat, Vector3(90.0, 0.0, 0.0), 16).visibility_range_end = 40.0
			var sz_st := rail_z0 + 0.55
			while sz_st < rail_z1 - 0.45:
				_add_box(sec, Vector3(0.012, 0.14, 0.026), Vector3(rail_s, rail_y - 0.08, sz_st), mat_dark).visibility_range_end = 15.0
				var ring := MeshInstance3D.new()
				ring.mesh = _get_strap_ring_mesh()
				ring.material_override = mat_yellow if not vintage else mat_brass
				ring.position = Vector3(rail_s, rail_y - 0.18, sz_st)
				ring.rotation_degrees = Vector3(0.0, 0.0, 90.0)
				ring.visibility_range_end = 15.0
				ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sec.add_child(ring)
				sz_st += 0.96

		# Lower-Deck Contoured Seats & Onboard Passengers
		var seat_z := -hl + (2.55 if is_front else 0.65)
		var seat_z_end := hl - (0.90 if is_rear else 0.55)
		var row_i := 0
		while seat_z < seat_z_end:
			var near_door_r := false
			for dz: float in sorted_doors:
				if absf(seat_z - dz) < door_half_w + 0.42:
					near_door_r = true
					break
			var floor_off := 0.24 if (is_rear and not vintage and not double_decker and seat_z > axle_zs[axle_zs.size() - 1] - 0.70) else 0.0
			for side_s: float in [-1.0, 1.0]:
				if side_s > 0.0 and near_door_r:
					continue
				# Skip wheelchair bay on front-left of modern bus
				if is_front and not vintage and side_s < 0.0 and seat_z < -hl + 4.15:
					continue
				# Skip stairwell area on left-middle of double-decker
				if double_decker and side_s < 0.0 and seat_z > -1.4 and seat_z < 0.9:
					continue
				var sx := side_s * (hw - 0.44)
				_add_bus_seat(sec, sx, FLOOR_Y + floor_off, seat_z, side_s, vintage, mat_dark, mat_seat, mat_wood, mat_yellow, mat_rim, mat_brass)
				if (row_i + idx) % 3 != 2:
					var pax_rig := _build_seated_passenger(onboard_pax_rigs.size(), sx, FLOOR_Y + floor_off + 0.42, seat_z, side_s)
					var pax_n: Node3D = pax_rig["root"]
					pax_n.visible = false
					sec.add_child(pax_n)
					onboard_pax_nodes.append(pax_n)
					onboard_pax_rigs.append(pax_rig)
			seat_z += 0.88
			row_i += 1

		# Standing aisle passengers (lower deck)
		if not double_decker:
			for sk: int in [1, 3, 5]:
				var st_z := rail_z0 + 0.55 + float(sk) * 0.96
				if st_z > rail_z0 + 0.45 and st_z < rail_z1 - 0.75:
					var st_x := 0.22 if (onboard_pax_rigs.size() % 2 == 0) else -0.22
					var spax := _build_standing_passenger(onboard_pax_rigs.size(), st_x, FLOOR_Y + 0.02, st_z)
					var sp_n: Node3D = spax["root"]
					sp_n.visible = false
					sec.add_child(sp_n)
					var ins_at := mini(onboard_pax_rigs.size(), maxi(2, idx * 3 + 2))
					onboard_pax_nodes.insert(ins_at, sp_n)
					onboard_pax_rigs.insert(ins_at, spax)

		# 5. Double-Decker Second Floor (Full Upper Deck Cabin + Staircase + Panoramic Upper Windshield!)
		if double_decker:
			_build_double_decker_upper_cabin(
				sec, width, sec_len, lower_roof_y, body_h, vintage, nose_kind,
				mat_body, mat_accent, mat_stripe2, mat_roof, mat_floor, mat_ceiling, mat_lining,
				mat_dark, mat_rubber, mat_glass, mat_cab_glass, mat_seat, mat_wood,
				mat_yellow, mat_rim, mat_brass, mat_cove_light, mat_led_sign,
				onboard_pax_nodes, onboard_pax_rigs
			)
			# Place Interior Passenger Camera on the Upper Deck front-center for panoramic Seattle skyline view!
			if interior_anchor == null:
				interior_anchor = Node3D.new()
				interior_anchor.name = "InteriorPassengerCamAnchor"
				interior_anchor.position = Vector3(0.0, lower_roof_y + 1.24, -hl + 3.2)
				sec.add_child(interior_anchor)
		else:
			# Roof slab + rooftop equipment (HVAC / BRT shroud / Battery packs / Trolleybus boxes)
			_add_box(sec, Vector3(width - 0.06, 0.16, sec_len - 0.24), Vector3(0.0, body_h - 0.08, 0.0), mat_roof)
			_build_roof_equipment(sec, width, sec_len, body_h, roof_kind, vintage, mat_roof, mat_body, mat_accent, mat_dark, mat_cove_light)

			if interior_anchor == null and is_front:
				interior_anchor = Node3D.new()
				interior_anchor.name = "InteriorPassengerCamAnchor"
				interior_anchor.position = Vector3(0.02, FLOOR_Y + 1.50, hl - 1.55)
				sec.add_child(interior_anchor)

		# 6. Twin Articulated Trolleybus Roof Poles (Seattle XT40 / XT60!)
		if trolley and is_rear:
			_build_trolley_poles(sec, width, sec_len, body_h, mat_dark, mat_rim, mat_accent, trolley_poles)

		# 7. Front Bus Nose, Windshield, Left-Hand Driver Cockpit, Steering Wheel, Big Nav Screen, Rear-Door CCTV & Pedals!
		if is_front:
			var cab_parts := _build_front_nose_and_cockpit(
				sec, width, hl, lower_roof_y, body_h, double_decker, nose_kind, cab_style, vintage, bike_rack,
				mat_body, mat_accent, mat_stripe2, mat_dark, mat_wood, mat_rim, mat_chrome, mat_brass, mat_rubber,
				mat_cab_glass, mat_part_glass, mat_seat, mat_yellow,
				mat_headlight, mat_turn_l, mat_turn_r, mat_marker_amber, mat_led_sign
			)
			head_spot = cab_parts["head_spot"]
			cab_anchor = cab_parts["cab_anchor"]
			steering_wheel = cab_parts["steering_wheel"]
			cab_controls = cab_parts["cab_controls"]
			nav_screen_mat = cab_parts["nav_screen_mat"]
			door_cctv_mat = cab_parts["door_cctv_mat"]
		else:
			# Sealed perimeter portal frame at front of rear trailer section (flush weld to dynamic accordion bellows!)
			for p_s: float in [-1.0, 1.0]:
				_add_box(sec, Vector3(0.24, body_h - 0.36, 0.16), Vector3(p_s * (hw - 0.12), 0.36 + (body_h - 0.36) * 0.5, -hl + 0.08), mat_dark)
			_add_box(sec, Vector3(width - 0.04, 0.26, 0.16), Vector3(0.0, body_h - 0.13, -hl + 0.08), mat_dark)
			_add_box(sec, Vector3(width - 0.08, 0.12, 0.16), Vector3(0.0, FLOOR_Y - 0.04, -hl + 0.08), mat_dark)

		# 8. Rear Engine Cap, Rear LED Route Number, Taillights, Brake Lights, Blinkers, Exhaust & Marker Lights!
		if is_rear:
			_build_rear_end(
				sec, width, hl, body_h, double_decker, vintage, trolley, nose_kind,
				mat_body, mat_accent, mat_stripe2, mat_dark, mat_chrome, mat_glass,
				mat_taillight, mat_brake, mat_turn_l, mat_turn_r, mat_marker_red, mat_led_sign
			)
		else:
			# Sealed perimeter portal frame at back of front tractor section (flush weld to dynamic accordion bellows!)
			for p_s: float in [-1.0, 1.0]:
				_add_box(sec, Vector3(0.24, body_h - 0.36, 0.16), Vector3(p_s * (hw - 0.12), 0.36 + (body_h - 0.36) * 0.5, hl - 0.08), mat_dark)
			_add_box(sec, Vector3(width - 0.04, 0.26, 0.16), Vector3(0.0, body_h - 0.13, hl - 0.08), mat_dark)
			_add_box(sec, Vector3(width - 0.08, 0.12, 0.16), Vector3(0.0, FLOOR_Y - 0.04, hl - 0.08), mat_dark)

		# Warm interior cabin lighting
		var ilight := OmniLight3D.new()
		ilight.light_color = Color(1.0, 0.94, 0.84)
		ilight.light_energy = 0.22
		ilight.omni_range = 8.5
		ilight.distance_fade_enabled = true
		ilight.distance_fade_begin = 75.0
		ilight.distance_fade_length = 25.0
		ilight.position = Vector3(0.0, lower_roof_y - 0.25, 0.0)
		sec.add_child(ilight)
		interior_lights.append(ilight)

		if double_decker:
			var ulight := OmniLight3D.new()
			ulight.light_color = Color(1.0, 0.94, 0.84)
			ulight.light_energy = 0.22
			ulight.omni_range = 8.5
			ulight.distance_fade_enabled = true
			ulight.distance_fade_begin = 75.0
			ulight.distance_fade_length = 25.0
			ulight.position = Vector3(0.0, body_h - 0.28, 0.0)
			sec.add_child(ulight)
			interior_lights.append(ulight)

		# 10. Strict LOD 3 (100m+ Distant AI Single-Material Opaque-Glass Shell < 400 tris!)
		_build_lod3_shell(sec, width, sec_len, body_h, body_col, accent_col, roof_col)

	# 9. Articulated Bus Dynamic Fan-Folding Accordion Bellows + Rotating Steel Turntable Disc!
	var bellows_ext_mesh: ImmediateMesh = null
	var bellows_int_mesh: ImmediateMesh = null
	if sections_count == 2:
		var gw := Node3D.new()
		gw.name = "ArticulationTurntable"
		root.add_child(gw)
		# Full circular rotating steel/rubber turntable floor spanning cleanly beneath both front & rear decks!
		var tt_r := width * 0.48
		_add_cyl(gw, tt_r, 0.08, Vector3(0.0, FLOOR_Y - 0.02, 0.0), mat_dark, Vector3.ZERO, 32)
		_add_cyl(gw, tt_r - 0.06, 0.04, Vector3(0.0, FLOOR_Y + 0.012, 0.0), mat_floor, Vector3.ZERO, 32)
		# Yellow safety perimeter curb ring & curved turntable interior side guardrails
		for g_s: float in [-1.0, 1.0]:
			_add_box(gw, Vector3(0.06, 0.72, 0.78), Vector3(g_s * (width * 0.44), FLOOR_Y + 0.40, 0.0), mat_dark)
			_add_cyl(gw, 0.018, 0.78, Vector3(g_s * (width * 0.41), FLOOR_Y + 0.88, 0.0), pole_mat, Vector3(90.0, 0.0, 0.0), 12)
		gangway_nodes.append(gw)

		# Dynamic Deforming Accordion Bellows (rebuilt smoothly every frame in bus local space to weld front & rear portals!)
		var mat_bellows_ext := StandardMaterial3D.new()
		mat_bellows_ext.vertex_color_use_as_albedo = true
		mat_bellows_ext.roughness = 0.84
		mat_bellows_ext.metallic = 0.04
		mat_bellows_ext.cull_mode = BaseMaterial3D.CULL_DISABLED

		var mat_bellows_int := StandardMaterial3D.new()
		mat_bellows_int.vertex_color_use_as_albedo = true
		mat_bellows_int.roughness = 0.72
		mat_bellows_int.metallic = 0.02
		mat_bellows_int.cull_mode = BaseMaterial3D.CULL_DISABLED

		bellows_ext_mesh = ImmediateMesh.new()
		var b_ext_mi := MeshInstance3D.new()
		b_ext_mi.name = "ArticulationBellowsExt"
		b_ext_mi.mesh = bellows_ext_mesh
		b_ext_mi.material_override = mat_bellows_ext
		b_ext_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		b_ext_mi.visibility_range_end = 420.0
		root.add_child(b_ext_mi)

		bellows_int_mesh = ImmediateMesh.new()
		var b_int_mi := MeshInstance3D.new()
		b_int_mi.name = "ArticulationBellowsInt"
		b_int_mi.mesh = bellows_int_mesh
		b_int_mi.material_override = mat_bellows_int
		b_int_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b_int_mi.visibility_range_end = 100.0
		root.add_child(b_int_mi)

	var binfo := {
		"root": root,
		"sections": section_nodes,
		"gangways": gangway_nodes,
		"bellows_ext_mesh": bellows_ext_mesh,
		"bellows_int_mesh": bellows_int_mesh,
		"doors": door_leaves,
		"ramp_node": ramp_node,
		"door_led_mat": mat_door_led,
		"door_anchors": door_world_anchors,
		"door_portals": door_portals,
		"wheel_spinners": wheel_spinners,
		"front_wheel_pivots": front_wheel_pivots,
		"steering_wheel": steering_wheel,
		"trolley_poles": trolley_poles,
		"onboard_pax": onboard_pax_nodes,
		"onboard_rigs": onboard_pax_rigs,
		"interior_lights": interior_lights,
		"head_spot": head_spot,
		"front_lamp_mat": mat_headlight,
		"rear_lamp_mat": mat_taillight,
		"brake_mat": mat_brake,
		"turn_l_mat": mat_turn_l,
		"turn_r_mat": mat_turn_r,
		"led_sign_mat": mat_led_sign,
		"nav_screen_mat": nav_screen_mat,
		"door_cctv_mat": door_cctv_mat,
		"cab_style": cab_style,
		"cab_anchor": cab_anchor,
		"interior_anchor": interior_anchor,
		"rear_door_cam_anchor": rear_door_cam_anchor,
		"cab_controls": cab_controls,
		"front_len": front_len,
		"rear_len": rear_len,
		"sections_count": sections_count,
		"width": width,
		"height": body_h,
		"double_decker": double_decker,
		"wheel_angle": 0.0,
		"pax_culled": false,
		# Low-poly UCX collision specification (< 500 tris: convex body box + independent wheel cylinders, 1:1 meters!)
		"ucx_hull": {
			"body_size": Vector3(width, body_h, front_len + (rear_len + 0.92 if sections_count == 2 else 0.0)),
			"body_tris": 12 * sections_count,
			"wheel_count": wheel_spinners.size(),
			"wheel_tris": wheel_spinners.size() * 24,
			"total_tris": 12 * sections_count + wheel_spinners.size() * 24,
			"lod_tiers": [15.0, 40.0, 100.0, 850.0],
			"texture_sets": ["Body_Main", "Cockpit_Dash", "Interior_Trim", "Wheels_Chassis", "Glass_Lights", "Floor_Tile"],
		},
	}
	_merge_static_bus_meshes(binfo)
	return binfo


static func _build_lod3_shell(
	sec: Node3D,
	width: float,
	sec_len: float,
	body_h: float,
	body_col: Color,
	accent_col: Color,
	roof_col: Color
) -> void:
	# Single-material ultra-lightweight distant LOD 3 shell (100m..850m) with opaque dark reflective glass (< 120 tris!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var hl := sec_len * 0.5
	var glass_c := Color(0.12, 0.16, 0.21)
	var bc := Color(clampf(body_col.r, 0.12, 0.94), clampf(body_col.g, 0.12, 0.94), clampf(body_col.b, 0.12, 0.94))
	var ac := Color(clampf(accent_col.r, 0.12, 0.94), clampf(accent_col.g, 0.12, 0.94), clampf(accent_col.b, 0.12, 0.94))
	var rc := Color(clampf(roof_col.r, 0.12, 0.94), clampf(roof_col.g, 0.12, 0.94), clampf(roof_col.b, 0.12, 0.94))
	# Lower painted hull, opaque window band, and roof cap merged into 1 draw call!
	_emit_lod3_box(st, Vector3(0.0, 0.72, 0.0), Vector3(width, 0.76, sec_len), bc)
	_emit_lod3_box(st, Vector3(0.0, 0.74, 0.0), Vector3(width + 0.02, 0.22, sec_len - 0.1), ac)
	_emit_lod3_box(st, Vector3(0.0, 1.10 + (body_h - 1.38) * 0.5, 0.0), Vector3(width - 0.02, body_h - 1.38, sec_len - 0.04), glass_c)
	_emit_lod3_box(st, Vector3(0.0, body_h - 0.14, 0.0), Vector3(width, 0.28, sec_len), rc)
	st.generate_normals()

	var mat_lod3 := StandardMaterial3D.new()
	mat_lod3.vertex_color_use_as_albedo = true
	mat_lod3.roughness = 0.26
	mat_lod3.metallic = 0.28
	var mi := MeshInstance3D.new()
	mi.name = "BusLOD3Shell"
	mi.mesh = st.commit()
	mi.material_override = mat_lod3
	mi.visibility_range_begin = 100.0
	mi.visibility_range_end = 850.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	sec.add_child(mi)


static func _emit_lod3_box(st: SurfaceTool, pos: Vector3, sz: Vector3, col: Color) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var arr := bm.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for idx in idxs:
		st.set_color(col)
		st.set_normal(norms[idx])
		st.add_vertex(verts[idx] + pos)


static func _build_bus_axle(
	sec: Node3D,
	z_pos: float,
	width: float,
	is_steerable: bool,
	is_dual: bool,
	vintage: bool,
	mat_tire: Material,
	mat_tire_side: Material,
	mat_rim: Material,
	mat_dark: Material,
	mat_chrome: Material,
	mat_rotor: Material,
	mat_caliper: Material,
	mat_brass: Material,
	wheel_spinners: Array[Node3D],
	front_wheel_pivots: Array[Node3D]
) -> void:
	var hw := width * 0.5
	# Visible Chassis & Suspension (LOD 0-1: 0..40m): heavy axle beam, air-spring bellows, shocks & trailing links!
	var axle_m := _add_cyl(sec, 0.068, width - 0.56, Vector3(0.0, WHEEL_RADIUS, z_pos), mat_dark, Vector3(0.0, 0.0, 90.0), 14)
	axle_m.visibility_range_end = 40.0
	for s: float in [-1.0, 1.0]:
		# Air-spring suspension bellow + upper/lower mounts + hydraulic shock absorber + trailing arm
		var bag := _add_cyl(sec, 0.125, 0.24, Vector3(s * (hw - 0.56), WHEEL_RADIUS + 0.16, z_pos), mat_dark, Vector3.ZERO, 16)
		bag.visibility_range_end = 40.0
		var shk := _add_cyl(sec, 0.032, 0.34, Vector3(s * (hw - 0.46), WHEEL_RADIUS + 0.18, z_pos + 0.18), mat_chrome, Vector3(14.0, 0.0, 0.0), 10)
		shk.visibility_range_end = 40.0
		var arm := _add_box(sec, Vector3(0.07, 0.06, 0.72), Vector3(s * (hw - 0.52), WHEEL_RADIUS - 0.06, z_pos + 0.26), mat_dark)
		arm.visibility_range_end = 40.0

		var steer_piv := Node3D.new()
		steer_piv.name = "WheelPivot_%s_%.1f" % ["R" if s > 0 else "L", z_pos]
		var wx := s * (hw - (0.20 if not is_dual else 0.30))
		steer_piv.position = Vector3(wx, WHEEL_RADIUS, z_pos)
		sec.add_child(steer_piv)
		if is_steerable:
			front_wheel_pivots.append(steer_piv)

		# Inner Ventilated Brake Disc Rotor & Brake Caliper mounted to steering knuckle (LOD 0: 0..15m!)
		var tire_w := WHEEL_WIDTH * (1.75 if is_dual else 1.0)
		var rotor := _add_cyl(steer_piv, WHEEL_RADIUS * 0.44, 0.038, Vector3(-s * (tire_w * 0.22), 0.0, 0.0), mat_rotor, Vector3(0.0, 0.0, 90.0), 24)
		rotor.visibility_range_end = 15.0
		var calip := _add_box(steer_piv, Vector3(0.11, 0.16, 0.14), Vector3(-s * (tire_w * 0.22), 0.05, -WHEEL_RADIUS * 0.36), mat_caliper)
		calip.visibility_range_end = 15.0

		var spin_node := Node3D.new()
		spin_node.name = "WheelSpin"
		steer_piv.add_child(spin_node)
		wheel_spinners.append(spin_node)

		# LOD 0-1 (0..40m): 36-segment sculpted tire tread + textured sidewall with Michelin lettering + 32-seg deep-dish alloy rim!
		var tread_mi := _add_cyl(spin_node, WHEEL_RADIUS, tire_w, Vector3.ZERO, mat_tire, Vector3(0.0, 0.0, 90.0), 36)
		tread_mi.visibility_range_end = 40.0
		# Textured radial sidewall discs on outer & inner tire faces (displays crisp "MICHELIN X INCITY 275/70 R22.5"!)
		var sw_mesh := _get_sidewall_disc_mesh(WHEEL_RADIUS * 0.56, WHEEL_RADIUS, 36)
		for f_sgn: float in [-1.0, 1.0]:
			var sw_mi := MeshInstance3D.new()
			sw_mi.mesh = sw_mesh
			sw_mi.material_override = mat_tire_side
			sw_mi.position = Vector3(f_sgn * (tire_w * 0.5 + 0.004), 0.0, 0.0)
			sw_mi.rotation_degrees = Vector3(0.0, 90.0 if f_sgn > 0.0 else -90.0, 0.0)
			sw_mi.visibility_range_end = 40.0
			sw_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			spin_node.add_child(sw_mi)

		# 32-segment deep-dish alloy rim + outer lip + center hub
		var rim_outer := _add_cyl(spin_node, WHEEL_RADIUS * 0.57, tire_w + 0.02, Vector3.ZERO, mat_chrome if vintage else mat_rim, Vector3(0.0, 0.0, 90.0), 32)
		rim_outer.visibility_range_end = 40.0
		var rim_dish := _add_cyl(spin_node, WHEEL_RADIUS * 0.48, tire_w + 0.032, Vector3.ZERO, mat_dark, Vector3(0.0, 0.0, 90.0), 28)
		rim_dish.visibility_range_end = 40.0
		var rim_hub := _add_cyl(spin_node, WHEEL_RADIUS * 0.22, tire_w + 0.062, Vector3.ZERO, mat_chrome if vintage else mat_rim, Vector3(0.0, 0.0, 90.0), 20)
		rim_hub.visibility_range_end = 40.0
		# Ventilated alloy wheel spokes (5 spokes)
		for sp_k in range(5):
			var sp_ang := float(sp_k) * (TAU / 5.0)
			var sp_bar := _add_box(spin_node, Vector3(tire_w + 0.045, 0.048, WHEEL_RADIUS * 0.44), Vector3(0.0, sin(sp_ang) * WHEEL_RADIUS * 0.28, cos(sp_ang) * WHEEL_RADIUS * 0.28), mat_chrome if vintage else mat_rim)
			sp_bar.rotation.x = -sp_ang
			sp_bar.visibility_range_end = 40.0

		# LOD 0 ONLY (0..15m): 10 physical 3D metallic lug nuts/bolts + 3D brass valve stem (气门嘴)!
		var outer_face_x := s * (tire_w * 0.5 + 0.028)
		for b_i in range(10):
			var ba := float(b_i) * (TAU / 10.0)
			var br := WHEEL_RADIUS * 0.30
			var lug := _add_cyl(spin_node, 0.014, 0.032, Vector3(outer_face_x, sin(ba) * br, cos(ba) * br), mat_chrome, Vector3(0.0, 0.0, 90.0), 6)
			lug.visibility_range_end = 15.0
		var valve := _add_cyl(spin_node, 0.007, 0.048, Vector3(outer_face_x, WHEEL_RADIUS * 0.50, 0.0), mat_brass, Vector3(0.0, 0.0, 72.0), 8)
		valve.visibility_range_end = 15.0

		# LOD 2 (40..100m): Lightweight 24-segment cylinder wheel seamlessly taking over at 40m!
		var lod2_w := _add_cyl(spin_node, WHEEL_RADIUS, tire_w, Vector3.ZERO, mat_tire, Vector3(0.0, 0.0, 90.0), 24)
		lod2_w.visibility_range_begin = 40.0
		lod2_w.visibility_range_end = 100.0

		# Smooth 24-segment curved semicircular rubber wheel-arch fender flare + dark recessed wheel-well backing (zero gap!)
		var ww_back := _add_box(sec, Vector3(0.10, 0.68, 1.24), Vector3(s * (hw - 0.14), WHEEL_RADIUS + 0.24, z_pos), mat_dark)
		ww_back.visibility_range_end = 100.0
		_build_curved_wheel_arch(sec, s * (hw + 0.006), WHEEL_RADIUS, z_pos, 0.59, mat_tire, mat_dark, s)


static func _build_curved_wheel_arch(
	sec: Node3D,
	x_pos: float,
	cy: float,
	cz: float,
	rad: float,
	mat_flare: Material,
	mat_liner: Material,
	side: float
) -> void:
	var segs := 18
	for k in range(segs):
		var a0 := lerpf(0.0, PI, float(k) / float(segs))
		var a1 := lerpf(0.0, PI, float(k + 1) / float(segs))
		var am := (a0 + a1) * 0.5
		var seg_l := rad * (a1 - a0) + 0.025
		var py := cy + sin(am) * rad
		var pz := cz - cos(am) * rad
		var fl := _add_box(sec, Vector3(0.058, 0.068, seg_l), Vector3(x_pos, py, pz), mat_flare)
		fl.rotation.x = am - PI * 0.5
		fl.visibility_range_end = 100.0
		var ln := _add_box(sec, Vector3(0.24, 0.042, seg_l), Vector3(x_pos - side * 0.13, py - 0.02, pz), mat_liner)
		ln.rotation.x = am - PI * 0.5
		ln.visibility_range_end = 40.0


static func _build_side_wall_spans(
	sec: Node3D,
	side: float,
	hw: float,
	spans: Array[Vector2],
	axle_zs: Array[float],
	win_bot_y: float,
	win_top_y: float,
	lower_roof_y: float,
	vintage: bool,
	mat_body: Material,
	mat_accent: Material,
	mat_stripe2: Material,
	mat_lining: Material,
	mat_dark: Material,
	mat_rubber: Material,
	mat_glass: Material,
	mat_wood: Material
) -> void:
	var win_h := win_top_y - win_bot_y
	var win_mid_y := (win_bot_y + win_top_y) * 0.5
	var arch_half_z := 0.62

	for sp: Vector2 in spans:
		var span_len := sp.y - sp.x
		if span_len < 0.18:
			continue
		var span_mid := (sp.x + sp.y) * 0.5

		# Sub-split the lower skirt around wheel arches so tires are never buried inside body panels!
		var skirt_subs: Array[Vector2] = [sp]
		for az: float in axle_zs:
			var next_subs: Array[Vector2] = []
			for sub: Vector2 in skirt_subs:
				var a0 := az - arch_half_z
				var a1 := az + arch_half_z
				if a1 <= sub.x or a0 >= sub.y:
					next_subs.append(sub)
				else:
					if a0 > sub.x + 0.08:
						next_subs.append(Vector2(sub.x, a0))
					if a1 < sub.y - 0.08:
						next_subs.append(Vector2(a1, sub.y))
			skirt_subs = next_subs

		# Lower body skirt (y = 0.30 .. win_bot_y) cleanly skipping wheel arches
		for ssub: Vector2 in skirt_subs:
			var sl := ssub.y - ssub.x
			var sm := (ssub.x + ssub.y) * 0.5
			var sk_h := win_bot_y - 0.30
			var sk_y := 0.30 + sk_h * 0.5
			_add_box(sec, Vector3(0.08, sk_h, sl), Vector3(side * (hw - 0.04), sk_y, sm), mat_body)
			# Lower accent livery band + secondary dynamic stripe
			_add_box(sec, Vector3(0.092, 0.22, sl), Vector3(side * (hw - 0.038), 0.72, sm), mat_accent)
			_add_box(sec, Vector3(0.094, 0.085, sl), Vector3(side * (hw - 0.037), 0.54, sm), mat_stripe2)
			# Rubber rub rail along lower sill
			_add_box(sec, Vector3(0.096, 0.055, sl), Vector3(side * (hw - 0.036), 0.36, sm), mat_rubber)

		# Thin body header directly above wheel arches (y = 1.00 .. win_bot_y)
		for az: float in axle_zs:
			var ax0 := maxf(sp.x, az - arch_half_z)
			var ax1 := minf(sp.y, az + arch_half_z)
			if ax1 > ax0 + 0.05:
				var al := ax1 - ax0
				var am := (ax0 + ax1) * 0.5
				_add_box(sec, Vector3(0.085, maxf(0.08, win_bot_y - 0.99), al), Vector3(side * (hw - 0.04), (win_bot_y + 0.99) * 0.5, am), mat_body)
				_add_box(sec, Vector3(0.096, 0.045, al), Vector3(side * (hw - 0.036), 1.01, am), mat_rubber)

		# Interior lower wall lining & dark kick plate
		_add_box(sec, Vector3(0.02, 0.58, span_len - 0.04), Vector3(side * (hw - 0.095), FLOOR_Y + 0.34, span_mid), mat_lining)
		_add_box(sec, Vector3(0.06, 0.038, span_len), Vector3(side * (hw - 0.08), win_bot_y + 0.01, span_mid), mat_rubber)
		_add_box(sec, Vector3(0.06, 0.038, span_len), Vector3(side * (hw - 0.08), win_top_y - 0.01, span_mid), mat_rubber)

		# Panoramic side transit windows
		_add_box(sec, Vector3(0.035, win_h, span_len), Vector3(side * (hw - 0.04), win_mid_y, span_mid), mat_glass)

		# Window mullions (vintage slanted chrome/wood vs sleek modern dark)
		var mul_n := maxi(1, int(round(span_len / (1.05 if vintage else 1.55))))
		for m_i in range(mul_n + 1):
			var mz := lerpf(sp.x, sp.y, float(m_i) / float(mul_n))
			var pil := _add_box(
				sec,
				Vector3(0.072, win_h + 0.02, 0.075),
				Vector3(side * (hw - 0.038), win_mid_y, mz),
				mat_wood if vintage else mat_dark
			)
			if vintage:
				pil.rotation.x = deg_to_rad(-8.0) # Classic GM Fishbowl slanted window pillars!


static func _build_double_decker_upper_cabin(
	sec: Node3D,
	width: float,
	sec_len: float,
	lower_roof_y: float,
	body_h: float,
	vintage: bool,
	nose_kind: String,
	mat_body: Material,
	mat_accent: Material,
	mat_stripe2: Material,
	mat_roof: Material,
	mat_floor: Material,
	mat_ceiling: Material,
	mat_lining: Material,
	mat_dark: Material,
	mat_rubber: Material,
	mat_glass: Material,
	mat_cab_glass: Material,
	mat_seat: Material,
	mat_wood: Material,
	mat_yellow: Material,
	mat_rim: Material,
	mat_brass: Material,
	mat_cove_light: Material,
	mat_led_sign: Material,
	onboard_pax_nodes: Array[Node3D],
	onboard_pax_rigs: Array[Dictionary]
) -> void:
	var hw := width * 0.5
	var hl := sec_len * 0.5
	var u_floor_y := lower_roof_y + 0.06
	var u_win_bot := u_floor_y + 0.62
	var u_win_top := body_h - 0.24
	var u_win_h := u_win_top - u_win_bot
	var u_win_mid := (u_win_bot + u_win_top) * 0.5

	# Upper deck floor slab + central aisle
	_add_box(sec, Vector3(width - 0.10, 0.10, sec_len - 0.36), Vector3(0.0, u_floor_y - 0.04, 0.0), mat_body)
	_add_box(sec, Vector3(width - 0.18, 0.025, sec_len - 0.44), Vector3(0.0, u_floor_y + 0.02, 0.0), mat_floor)

	# Upper deck side walls & panoramic upper windows
	var u_len := sec_len - 0.52
	for s: float in [-1.0, 1.0]:
		_add_box(sec, Vector3(0.08, 0.62, u_len), Vector3(s * (hw - 0.04), u_floor_y + 0.31, 0.0), mat_body)
		_add_box(sec, Vector3(0.095, 0.18, u_len), Vector3(s * (hw - 0.038), u_floor_y + 0.22, 0.0), mat_accent)
		_add_box(sec, Vector3(0.096, 0.07, u_len), Vector3(s * (hw - 0.037), u_floor_y + 0.06, 0.0), mat_stripe2)
		_add_box(sec, Vector3(0.035, u_win_h, u_len), Vector3(s * (hw - 0.04), u_win_mid, 0.0), mat_glass)
		_add_box(sec, Vector3(0.09, 0.20, u_len), Vector3(s * (hw - 0.045), body_h - 0.14, 0.0), mat_body)
		_add_box(sec, Vector3(0.02, 0.52, u_len - 0.08), Vector3(s * (hw - 0.095), u_floor_y + 0.30, 0.0), mat_lining)
		var mul_n := maxi(4, int(round(u_len / 1.45)))
		for mi in range(mul_n + 1):
			var mz := lerpf(-u_len * 0.5, u_len * 0.5, float(mi) / float(mul_n))
			_add_box(sec, Vector3(0.07, u_win_h + 0.02, 0.07), Vector3(s * (hw - 0.038), u_win_mid, mz), mat_wood if vintage else mat_dark)

	# Upper deck iconic panoramic front windshield + brow + destination matrix
	var fz := -hl + 0.26
	_add_box(sec, Vector3(width - 0.06, 0.58, 0.14), Vector3(0.0, u_floor_y + 0.29, fz), mat_body)
	_add_box(sec, Vector3(width - 0.02, 0.24, 0.16), Vector3(0.0, u_floor_y + 0.16, fz - 0.02), mat_accent)
	var u_ws := _add_box(sec, Vector3(width - 0.22, u_win_h, 0.04), Vector3(0.0, u_win_mid, fz + 0.04), mat_cab_glass)
	u_ws.rotation.x = deg_to_rad(6.0)
	_add_box(sec, Vector3(width - 0.08, 0.22, 0.18), Vector3(0.0, body_h - 0.13, fz + 0.06), mat_body)
	# Upper front LED headsign between lower & upper windshields!
	_add_box(sec, Vector3(width * 0.68, 0.28, 0.09), Vector3(0.0, u_floor_y + 0.16, fz - 0.09), mat_dark)
	_add_quad(sec, Vector2(width * 0.62, 0.22), Vector3(0.0, u_floor_y + 0.16, fz - 0.138), Vector3(0.0, 180.0, 0.0), mat_led_sign)

	# Upper deck roof, ceiling & cove lights
	_add_box(sec, Vector3(width - 0.06, 0.14, sec_len - 0.28), Vector3(0.0, body_h - 0.04, 0.0), mat_roof)
	_add_box(sec, Vector3(width - 0.20, 0.03, sec_len - 0.44), Vector3(0.0, body_h - 0.13, 0.0), mat_ceiling)
	for sl: float in [-0.46, 0.46]:
		_add_box(sec, Vector3(0.14, 0.02, sec_len - 1.2), Vector3(sl, body_h - 0.15, 0.0), mat_cove_light)

	# Interior Stairwell connecting lower & upper decks on left side
	for st_k in range(7):
		var frac := float(st_k) / 6.0
		var sy := lerpf(FLOOR_Y + 0.16, u_floor_y - 0.06, frac)
		var sz_step := lerpf(0.75, -1.15, frac)
		_add_box(sec, Vector3(0.68, 0.05, 0.26), Vector3(-hw + 0.44, sy, sz_step), mat_dark)
		_add_box(sec, Vector3(0.66, 0.015, 0.04), Vector3(-hw + 0.44, sy + 0.03, sz_step + 0.11), mat_yellow)

	# Upper deck seats + seated passengers (especially front-row panoramic sightseers!)
	var usz := -hl + 1.05
	var urow := 0
	while usz < hl - 0.85:
		for s: float in [-1.0, 1.0]:
			if s < 0.0 and usz > -1.35 and usz < 0.90:
				continue # Stairwell opening
			var sx := s * (hw - 0.46)
			_add_bus_seat(sec, sx, u_floor_y + 0.02, usz, s, vintage, mat_dark, mat_seat, mat_wood, mat_yellow, mat_rim, mat_brass)
			if urow == 0 or (urow % 3 == 1):
				var pax := _build_seated_passenger(onboard_pax_rigs.size(), sx, u_floor_y + 0.44, usz, s)
				var pn: Node3D = pax["root"]
				pn.visible = false
				sec.add_child(pn)
				onboard_pax_nodes.append(pn)
				onboard_pax_rigs.append(pax)
		usz += 0.86
		urow += 1


static func _build_front_nose_and_cockpit(
	sec: Node3D,
	width: float,
	hl: float,
	lower_roof_y: float,
	body_h: float,
	double_decker: bool,
	nose_kind: String,
	cab_style: String,
	vintage: bool,
	bike_rack: bool,
	mat_body: Material,
	mat_accent: Material,
	mat_stripe2: Material,
	mat_dark: Material,
	mat_wood: Material,
	mat_steel: Material,
	mat_chrome: Material,
	mat_brass: Material,
	mat_rubber: Material,
	mat_cab_glass: Material,
	mat_part_glass: Material,
	mat_seat: Material,
	mat_yellow: Material,
	mat_headlight: Material,
	mat_turn_l: Material,
	mat_turn_r: Material,
	mat_marker_amber: Material,
	mat_led_sign: Material
) -> Dictionary:
	var hw := width * 0.5
	var fz := -hl
	var slope_deg := 10.0 if nose_kind == "sleek" else (7.0 if nose_kind in ["xcelsior", "enviro"] else (3.0 if nose_kind == "classic_us" else 4.0))

	# Heavy impact-absorbing transit front bumper
	_add_box(sec, Vector3(width + 0.04, 0.28, 0.26), Vector3(0.0, 0.42, fz + 0.04), mat_rubber if not vintage else mat_chrome)

	if nose_kind == "half_cab":
		# 1956 AEC Routemaster iconic protruding engine hood + vertical chrome radiator grille!
		_add_box(sec, Vector3(width * 0.46, 0.92, 1.38), Vector3(hw - width * 0.25, 0.96, fz + 0.72), mat_body)
		_add_box(sec, Vector3(width * 0.40, 0.72, 0.08), Vector3(hw - width * 0.25, 0.96, fz + 0.02), mat_chrome)
		for slat_i in range(-3, 4):
			_add_box(sec, Vector3(0.03, 0.66, 0.10), Vector3(hw - width * 0.25 + float(slat_i) * 0.10, 0.96, fz + 0.01), mat_dark)
		# Half-cab driver box on left side
		_add_box(sec, Vector3(width * 0.48, 0.88, 1.24), Vector3(-hw + width * 0.26, 0.94, fz + 0.92), mat_body)
		_add_box(sec, Vector3(width * 0.44, 0.92, 0.04), Vector3(-hw + width * 0.26, 1.78, fz + 0.34), mat_cab_glass)
	else:
		# Lower front mask / fiberglass nose panel
		var mask_h := 0.86
		var nose_mask := _add_box(sec, Vector3(width - 0.04, mask_h, 0.38), Vector3(0.0, 0.92, fz + 0.22), mat_body)
		nose_mask.rotation.x = deg_to_rad(slope_deg * 0.35)
		_add_box(sec, Vector3(width + 0.01, 0.22, 0.36), Vector3(0.0, 0.84, fz + 0.20), mat_accent)
		_add_box(sec, Vector3(width * 0.56, 0.12, 0.06), Vector3(0.0, 0.64, fz + 0.02), mat_dark)

		# Sloped panoramic bus windshield + left/right A-pillars
		var ws_bot := 1.28
		var ws_top := lower_roof_y - 0.26
		var ws_h := ws_top - ws_bot
		var ws_cy := (ws_bot + ws_top) * 0.5
		var ws := _add_box(sec, Vector3(width - 0.20, ws_h, 0.04), Vector3(0.0, ws_cy, fz + 0.20), mat_cab_glass)
		ws.rotation.x = deg_to_rad(slope_deg)
		if nose_kind == "fishbowl":
			# Signature 6-pane curved GM New Look center divider mullions
			for mx: float in [-0.42, 0.0, 0.42]:
				_add_box(sec, Vector3(0.045, ws_h, 0.06), Vector3(mx, ws_cy, fz + 0.19), mat_chrome)
		for side: float in [-1.0, 1.0]:
			var pil := _add_box(sec, Vector3(0.11, ws_h + 0.12, 0.14), Vector3(side * (hw - 0.065), ws_cy, fz + 0.24), mat_dark)
			pil.rotation.x = deg_to_rad(slope_deg)

		# Front roof brow header + glowing amber LED Route Headsign (on single-deckers; double-deckers have it mid-brow)
		if not double_decker:
			_add_box(sec, Vector3(width - 0.06, 0.42, 0.34), Vector3(0.0, body_h - 0.26, fz + 0.28), mat_body)
			_add_box(sec, Vector3(width * 0.72, 0.30, 0.10), Vector3(0.0, body_h - 0.24, fz + 0.10), mat_dark)
			_add_quad(sec, Vector2(width * 0.66, 0.24), Vector3(0.0, body_h - 0.24, fz + 0.048), Vector3(0.0, 180.0, 0.0), mat_led_sign)

	# Roofline Amber Clearance Marker Lights (5 iconic North American transit lights)
	var mkr_y := body_h - 0.04
	for mx_f: float in [-0.95, -0.22, 0.0, 0.22, 0.95]:
		_add_box(sec, Vector3(0.08, 0.045, 0.045), Vector3(mx_f * (hw - 0.14), mkr_y, fz + 0.18), mat_marker_amber)

	# Headlights & Amber Turn Signals
	for side: float in [-1.0, 1.0]:
		var hx := side * (hw - 0.30)
		if vintage:
			_add_cyl(sec, 0.10, 0.08, Vector3(hx, 0.76, fz + 0.01), mat_chrome, Vector3(90.0, 0.0, 0.0))
			_add_cyl(sec, 0.085, 0.09, Vector3(hx, 0.76, fz - 0.005), mat_headlight, Vector3(90.0, 0.0, 0.0))
			_add_cyl(sec, 0.055, 0.08, Vector3(hx - side * 0.18, 0.76, fz + 0.01), mat_turn_r if side > 0 else mat_turn_l, Vector3(90.0, 0.0, 0.0))
		else:
			# Modern sculpted twin LED headlamp cluster + amber turn blinker
			_add_box(sec, Vector3(0.36, 0.14, 0.06), Vector3(hx, 0.76, fz + 0.02), mat_dark)
			_add_box(sec, Vector3(0.22, 0.10, 0.07), Vector3(hx - side * 0.05, 0.76, fz + 0.015), mat_headlight)
			_add_box(sec, Vector3(0.10, 0.10, 0.07), Vector3(hx + side * 0.11, 0.76, fz + 0.015), mat_turn_r if side > 0 else mat_turn_l)
			# Side amber repeater blinker near front wheel
			_add_box(sec, Vector3(0.035, 0.055, 0.12), Vector3(side * (hw + 0.005), 0.78, fz + 1.45), mat_turn_r if side > 0 else mat_turn_l)

	# Iconic Seattle King County Metro / RapidRide Fold-Down Front 2-Bike Rack!
	if bike_rack:
		var rack := Node3D.new()
		rack.name = "FrontBikeRack"
		rack.position = Vector3(0.0, 0.48, fz - 0.18)
		sec.add_child(rack)
		_add_box(rack, Vector3(1.76, 0.04, 0.04), Vector3(0.0, 0.0, 0.0), mat_dark)
		_add_box(rack, Vector3(1.76, 0.04, 0.04), Vector3(0.0, 0.0, -0.26), mat_dark)
		for bx: float in [-0.78, -0.18, 0.18, 0.78]:
			_add_box(rack, Vector3(0.04, 0.04, 0.30), Vector3(bx, 0.0, -0.13), mat_dark)
		# Support pivot bars & yellow safety handle
		for bx2: float in [-0.55, 0.55]:
			_add_box(rack, Vector3(0.045, 0.14, 0.16), Vector3(bx2, -0.04, 0.10), mat_steel)
		_add_box(rack, Vector3(0.32, 0.045, 0.045), Vector3(0.0, 0.08, -0.28), mat_yellow)

	# Signature Exterior Bus Wing Mirrors (long forward-swept right mirror + tall left mirror with reflective panes!)
	_add_box(sec, Vector3(0.24, 0.035, 0.035), Vector3(-(hw + 0.12), 2.02, fz + 0.56), mat_dark)
	_add_box(sec, Vector3(0.06, 0.40, 0.17), Vector3(-(hw + 0.22), 1.88, fz + 0.52), mat_dark)
	_add_box(sec, Vector3(0.065, 0.34, 0.13), Vector3(-(hw + 0.22), 1.88, fz + 0.545), mat_chrome)
	_add_box(sec, Vector3(0.26, 0.035, 0.24), Vector3(hw + 0.12, 2.08, fz + 0.06), mat_dark)
	_add_box(sec, Vector3(0.07, 0.44, 0.19), Vector3(hw + 0.24, 1.92, fz - 0.06), mat_dark)
	_add_box(sec, Vector3(0.075, 0.38, 0.15), Vector3(hw + 0.24, 1.92, fz - 0.035), mat_chrome)

	# Dual Animated Windshield Wipers
	var wiper_l_piv := Node3D.new()
	wiper_l_piv.position = Vector3(-0.44, 1.30, fz + 0.15)
	sec.add_child(wiper_l_piv)
	var wl_blade := _add_box(wiper_l_piv, Vector3(0.62, 0.024, 0.022), Vector3(0.24, 0.10, 0.0), mat_dark)
	wl_blade.rotation.z = deg_to_rad(14.0)

	var wiper_r_piv := Node3D.new()
	wiper_r_piv.position = Vector3(0.14, 1.30, fz + 0.15)
	sec.add_child(wiper_r_piv)
	var wr_blade := _add_box(wiper_r_piv, Vector3(0.62, 0.024, 0.022), Vector3(0.24, 0.10, 0.0), mat_dark)
	wr_blade.rotation.z = deg_to_rad(14.0)

	# =========================================================================
	# LEFT-HAND DRIVE BUS COCKPIT (4 Distinct Model-Specific Designs!)
	#   "xcelsior"      : Wrap-around North American transit console + angled big Nav + Overhead Rear-Door CCTV
	#   "sleek_ev"      : Panoramic floating EV dual-glass cockpit with ultra-wide integrated Nav & Door CCTV
	#   "double_decker" : Elevated deck console + right Nav + Wide Dual-Feed Overhead Rear-Door & Upper-Deck Monitor
	#   "vintage"       : Mahogany/brass 3-dial analog dash + thin Bakelite wheel + retrofitted A-pillar Nav tablet
	# =========================================================================
	var drv_x := -hw + 0.62
	var dash_z := fz + 0.58

	var mat_dash_trim: Material = mat_wood if cab_style == "vintage" else (mat_steel if cab_style == "sleek_ev" else mat_rubber)
	var mat_btn_grn := _emit_mat(Color(0.08, 0.42, 0.18), Color(0.16, 0.92, 0.42), 1.0)
	var mat_btn_red := _emit_mat(Color(0.58, 0.10, 0.10), Color(0.96, 0.22, 0.14), 1.1)
	var mat_btn_amb := _emit_mat(Color(0.54, 0.38, 0.06), Color(0.96, 0.74, 0.16), 1.0)
	var mat_btn_cyn := _emit_mat(Color(0.06, 0.34, 0.56), Color(0.18, 0.80, 1.0), 1.1)
	var mat_visor := _make_mat(Color(0.04, 0.07, 0.10, 0.68), 0.16, 0.0)
	mat_visor.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Pull-down tinted driver sun visor + interior A-pillar stainless grab handle
	_add_box(sec, Vector3(0.84, 0.032, 0.048), Vector3(drv_x + 0.08, lower_roof_y - 0.30, fz + 0.32), mat_dark)
	_add_box(sec, Vector3(0.78, 0.16, 0.012), Vector3(drv_x + 0.08, lower_roof_y - 0.39, fz + 0.33), mat_visor)
	_add_cyl(sec, 0.015, 0.54, Vector3(-hw + 0.14, FLOOR_Y + 1.48, fz + 0.42), mat_brass if vintage else mat_steel, Vector3(slope_deg, 0.0, 0.0))

	# Main 3-piece ergonomic wrap-around bus dashboard + padded armrest lip + left switch wing!
	_add_box(sec, Vector3(1.26, 0.54, 0.54), Vector3(drv_x + 0.09, FLOOR_Y + 0.54, dash_z), mat_dark)
	_add_box(sec, Vector3(1.30, 0.042, 0.58), Vector3(drv_x + 0.09, FLOOR_Y + 0.82, dash_z + 0.02), mat_dash_trim)
	_add_cyl(sec, 0.022, 1.18, Vector3(drv_x + 0.08, FLOOR_Y + 0.83, dash_z + 0.30), mat_rubber, Vector3(0.0, 0.0, 90.0))
	# Left-hand side switch console beside driver's left elbow (Doors, Kneel, Gear D/N/R, Hazard, Cupholder!)
	_add_box(sec, Vector3(0.24, 0.48, 0.78), Vector3(-hw + 0.18, FLOOR_Y + 0.58, dash_z + 0.54), mat_dark)
	_add_box(sec, Vector3(0.23, 0.03, 0.76), Vector3(-hw + 0.18, FLOOR_Y + 0.83, dash_z + 0.54), mat_dash_trim)
	# Glowing independent 3D bus rocker switches, knurled rotary knobs & air parking-brake valve (LOD 0: 0..15m!)
	var sw_cols: Array[Material] = [mat_btn_grn, mat_btn_grn, mat_btn_amb, mat_btn_cyn, mat_btn_cyn, mat_btn_red, mat_btn_amb, mat_btn_grn]
	for s_i in range(sw_cols.size()):
		var sw_z := dash_z + 0.18 + float(s_i) * 0.064
		var sw_base := _add_box(sec, Vector3(0.054, 0.014, 0.046), Vector3(-hw + 0.18, FLOOR_Y + 0.844, sw_z), mat_dark)
		sw_base.visibility_range_end = 15.0
		var sw_cap := _add_box(sec, Vector3(0.040, 0.016, 0.032), Vector3(-hw + 0.18, FLOOR_Y + 0.858, sw_z), sw_cols[s_i])
		sw_cap.rotation.z = deg_to_rad(8.0 if (s_i % 2 == 0) else -8.0)
		sw_cap.visibility_range_end = 15.0
	# 4 independent 3D rotary selector knobs (KEY / D-N-R / LIGHTS / WIPER) + Yellow Air Parking Brake Pull-Knob!
	for k_i in range(4):
		var kx := drv_x - 0.42 + float(k_i) * 0.072
		var kb := _add_cyl(sec, 0.018, 0.022, Vector3(kx, FLOOR_Y + 0.852, dash_z + 0.18), mat_dark, Vector3.ZERO, 16)
		kb.visibility_range_end = 15.0
		var k_ptr := _add_box(sec, Vector3(0.005, 0.008, 0.016), Vector3(kx, FLOOR_Y + 0.865, dash_z + 0.175), mat_chrome)
		k_ptr.visibility_range_end = 15.0
	var pb_stem := _add_cyl(sec, 0.008, 0.036, Vector3(-hw + 0.25, FLOOR_Y + 0.852, dash_z + 0.72), mat_chrome, Vector3.ZERO, 10)
	pb_stem.visibility_range_end = 15.0
	var pb_knob := _add_box(sec, Vector3(0.044, 0.024, 0.044), Vector3(-hw + 0.25, FLOOR_Y + 0.875, dash_z + 0.72), mat_yellow)
	pb_knob.rotation.y = deg_to_rad(45.0)
	pb_knob.visibility_range_end = 15.0
	# Recessed cupholder + driver radio handset on left wing
	_add_cyl(sec, 0.048, 0.025, Vector3(-hw + 0.16, FLOOR_Y + 0.842, dash_z + 0.78), mat_rubber, Vector3.ZERO, 16).visibility_range_end = 15.0
	_add_box(sec, Vector3(0.052, 0.042, 0.14), Vector3(-hw + 0.18, FLOOR_Y + 0.865, dash_z + 0.88), mat_dark).visibility_range_end = 15.0

	# Ambient LED dash accent strip on Sleek EV models (BYD / Yutong / Citaro)
	if cab_style == "sleek_ev":
		_add_box(sec, Vector3(1.24, 0.014, 0.018), Vector3(drv_x + 0.08, FLOOR_Y + 0.80, dash_z + 0.30), mat_btn_cyn)

	# Set 2: Cockpit_Dash — Crisp Anisotropic-Filtered MFD, Nav Screen, Door CCTV & Backlit Switch Panel!
	var nav_screen_mat := StandardMaterial3D.new()
	nav_screen_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	nav_screen_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	nav_screen_mat.albedo_texture = CabTextureGen.get_modern_mfd_tex()

	var door_cctv_mat := StandardMaterial3D.new()
	door_cctv_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	door_cctv_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	door_cctv_mat.albedo_texture = CabTextureGen.get_cctv_tex()

	var mat_mfd := StandardMaterial3D.new()
	mat_mfd.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_mfd.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat_mfd.albedo_texture = CabTextureGen.get_modern_mfd_tex()

	var mat_sw_plate := StandardMaterial3D.new()
	mat_sw_plate.roughness = 0.35
	mat_sw_plate.metallic = 0.15
	mat_sw_plate.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat_sw_plate.albedo_texture = CabTextureGen.get_switch_panel_tex()
	mat_sw_plate.emission_enabled = true
	mat_sw_plate.emission = Color(0.95, 0.97, 1.0)
	mat_sw_plate.emission_texture = CabTextureGen.get_switch_panel_tex()
	mat_sw_plate.emission_energy_multiplier = 0.72
	_add_quad(sec, Vector2(0.28, 0.14), Vector3(drv_x - 0.34, FLOOR_Y + 0.845, dash_z + 0.16), Vector3(-86.0, 0.0, 0.0), mat_sw_plate).visibility_range_end = 15.0

	# Instrument Cluster (Vintage 3 Chrome Analog Dials vs Modern Glass MFD Cluster)
	var mfd_lbl := Label3D.new()
	mfd_lbl.text = "00"
	mfd_lbl.font_size = 20
	mfd_lbl.pixel_size = 0.00068
	mfd_lbl.outline_size = 0
	mfd_lbl.modulate = Color(0.62, 0.96, 1.0)
	mfd_lbl.rotation.x = deg_to_rad(-18.0)
	mfd_lbl.visibility_range_end = 80.0
	mfd_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sec.add_child(mfd_lbl)

	var sig_lbl := Label3D.new()
	sig_lbl.text = "D  GO"
	sig_lbl.font_size = 18
	sig_lbl.pixel_size = 0.00068
	sig_lbl.outline_size = 0
	sig_lbl.modulate = Color(0.30, 0.96, 0.62)
	sig_lbl.rotation.x = deg_to_rad(-18.0)
	sig_lbl.visibility_range_end = 80.0
	sig_lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sec.add_child(sig_lbl)

	var speed_needle := Node3D.new()
	speed_needle.name = "SpeedometerNeedle"
	speed_needle.rotation.x = deg_to_rad(-18.0)
	sec.add_child(speed_needle)
	_add_box(speed_needle, Vector3(0.004, 0.052, 0.003), Vector3(0.0, 0.02, 0.0), _emit_mat(Color(0.9, 0.15, 0.12), Color(1.0, 0.2, 0.12), 1.2))

	if cab_style == "vintage":
		# Vintage 1956/1959: Sculpted steel binnacle + 3 chrome analog dials + Retrofitted A-pillar Nav & Door Tablet!
		_add_box(sec, Vector3(0.56, 0.20, 0.14), Vector3(drv_x, FLOOR_Y + 0.93, dash_z - 0.04), mat_dark)
		var mat_vspd := StandardMaterial3D.new(); mat_vspd.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat_vspd.albedo_texture = CabTextureGen.get_vintage_dial_tex(false)
		var mat_vprs := StandardMaterial3D.new(); mat_vprs.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat_vprs.albedo_texture = CabTextureGen.get_vintage_dial_tex(true)
		for ds in [[drv_x - 0.15, 0.068, mat_vspd], [drv_x + 0.02, 0.060, mat_vprs], [drv_x + 0.17, 0.056, mat_vprs]]:
			_add_cyl(sec, float(ds[1]) + 0.009, 0.028, Vector3(float(ds[0]), FLOOR_Y + 0.935, dash_z + 0.032), mat_chrome, Vector3(72.0, 0.0, 0.0))
			_add_quad(sec, Vector2(float(ds[1]) * 1.9, float(ds[1]) * 1.9), Vector3(float(ds[0]), FLOOR_Y + 0.938, dash_z + 0.048), Vector3(-18.0, 0.0, 0.0), ds[2] as Material)
		mfd_lbl.position = Vector3(drv_x - 0.15, FLOOR_Y + 0.91, dash_z + 0.054)
		sig_lbl.position = Vector3(drv_x + 0.02, FLOOR_Y + 1.00, dash_z + 0.035)
		speed_needle.position = Vector3(drv_x - 0.15, FLOOR_Y + 0.938, dash_z + 0.052)

		# Retrofitted Pillar-Mounted Big GPS Nav Tablet + Overhead Small Door Mirror/Cam Monitor!
		var nav_piv := Node3D.new()
		nav_piv.position = Vector3(drv_x + 0.44, FLOOR_Y + 1.02, dash_z + 0.04)
		nav_piv.rotation_degrees = Vector3(-10.0, -24.0, 0.0)
		sec.add_child(nav_piv)
		_add_cyl(nav_piv, 0.016, 0.18, Vector3(0.0, -0.14, -0.02), mat_chrome, Vector3.ZERO)
		_add_box(nav_piv, Vector3(0.38, 0.25, 0.024), Vector3.ZERO, mat_dark)
		_add_quad(nav_piv, Vector2(0.35, 0.22), Vector3(0.0, 0.0, 0.015), Vector3.ZERO, nav_screen_mat)

		var ov_piv := Node3D.new()
		ov_piv.position = Vector3(drv_x + 0.56, lower_roof_y - 0.34, fz + 0.40)
		ov_piv.rotation_degrees = Vector3(14.0, -20.0, 0.0)
		sec.add_child(ov_piv)
		_add_box(ov_piv, Vector3(0.30, 0.19, 0.028), Vector3.ZERO, mat_dark)
		_add_quad(ov_piv, Vector2(0.27, 0.165), Vector3(0.0, 0.0, 0.017), Vector3.ZERO, door_cctv_mat)

	elif cab_style == "sleek_ev":
		# Modern BYD / Yutong / Citaro EV: Panoramic Floating Dual-Glass Cockpit (Integrated Wide Nav + Door CCTV!)
		_add_box(sec, Vector3(0.46, 0.21, 0.06), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z - 0.01), mat_dark)
		_add_quad(sec, Vector2(0.43, 0.195), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z + 0.025), Vector3(-16.0, 0.0, 0.0), mat_mfd)
		mfd_lbl.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.91, dash_z + 0.036)
		sig_lbl.position = Vector3(drv_x + 0.08, FLOOR_Y + 1.01, dash_z + 0.015)
		speed_needle.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.935, dash_z + 0.032)

		# Sleek Integrated Wide Center-Right Glass Screen (Big GPS Navigation!)
		var nav_piv := Node3D.new()
		nav_piv.position = Vector3(drv_x + 0.46, FLOOR_Y + 0.99, dash_z + 0.05)
		nav_piv.rotation_degrees = Vector3(-12.0, -22.0, 0.0)
		sec.add_child(nav_piv)
		_add_box(nav_piv, Vector3(0.46, 0.27, 0.022), Vector3.ZERO, mat_dark)
		_add_box(nav_piv, Vector3(0.47, 0.012, 0.026), Vector3(0.0, -0.138, 0.0), mat_btn_cyn)
		_add_quad(nav_piv, Vector2(0.435, 0.245), Vector3(0.0, 0.0, 0.014), Vector3.ZERO, nav_screen_mat)

		# Overhead Sleek Frameless Rear-Door Boarding Monitor
		var ov_piv := Node3D.new()
		ov_piv.position = Vector3(drv_x + 0.50, lower_roof_y - 0.34, fz + 0.40)
		ov_piv.rotation_degrees = Vector3(14.0, -18.0, 0.0)
		sec.add_child(ov_piv)
		_add_box(ov_piv, Vector3(0.36, 0.22, 0.024), Vector3.ZERO, mat_dark)
		_add_quad(ov_piv, Vector2(0.335, 0.195), Vector3(0.0, 0.0, 0.015), Vector3.ZERO, door_cctv_mat)

	elif cab_style == "double_decker":
		# Double-Decker (ADL Enviro500 / NB4L): Elevated Console + Right GPS Nav + Wide Dual-Feed Overhead Monitor!
		_add_box(sec, Vector3(0.46, 0.21, 0.12), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z - 0.04), mat_dark)
		_add_quad(sec, Vector2(0.43, 0.195), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z + 0.028), Vector3(-18.0, 0.0, 0.0), mat_mfd)
		mfd_lbl.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.91, dash_z + 0.040)
		sig_lbl.position = Vector3(drv_x + 0.08, FLOOR_Y + 1.01, dash_z + 0.015)
		speed_needle.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.935, dash_z + 0.034)

		var nav_piv := Node3D.new()
		nav_piv.position = Vector3(drv_x + 0.44, FLOOR_Y + 0.98, dash_z + 0.05)
		nav_piv.rotation_degrees = Vector3(-14.0, -24.0, 0.0)
		sec.add_child(nav_piv)
		_add_box(nav_piv, Vector3(0.42, 0.26, 0.028), Vector3.ZERO, mat_dark)
		_add_quad(nav_piv, Vector2(0.39, 0.23), Vector3(0.0, 0.0, 0.017), Vector3.ZERO, nav_screen_mat)

		# Wide Dual-Feed Overhead Monitor (Left: Rear Door Cam, Right: Upper Deck Sightseeing Cam!)
		var ov_piv := Node3D.new()
		ov_piv.position = Vector3(drv_x + 0.48, lower_roof_y - 0.30, fz + 0.38)
		ov_piv.rotation_degrees = Vector3(15.0, -18.0, 0.0)
		sec.add_child(ov_piv)
		_add_box(ov_piv, Vector3(0.48, 0.21, 0.032), Vector3.ZERO, mat_dark)
		_add_quad(ov_piv, Vector2(0.22, 0.18), Vector3(-0.115, 0.0, 0.019), Vector3.ZERO, door_cctv_mat)
		_add_quad(ov_piv, Vector2(0.22, 0.18), Vector3(0.115, 0.0, 0.019), Vector3.ZERO, mat_mfd)

	else:
		# Classic North American Xcelsior / RapidRide / Gillig Transit Cockpit!
		_add_box(sec, Vector3(0.48, 0.22, 0.14), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z - 0.05), mat_dark)
		var hood := _add_box(sec, Vector3(0.50, 0.022, 0.18), Vector3(drv_x - 0.02, FLOOR_Y + 1.05, dash_z - 0.02), mat_rubber)
		hood.rotation.x = deg_to_rad(-8.0)
		_add_quad(sec, Vector2(0.44, 0.20), Vector3(drv_x - 0.02, FLOOR_Y + 0.94, dash_z + 0.028), Vector3(-18.0, 0.0, 0.0), mat_mfd)
		mfd_lbl.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.91, dash_z + 0.040)
		sig_lbl.position = Vector3(drv_x + 0.08, FLOOR_Y + 1.01, dash_z + 0.015)
		speed_needle.position = Vector3(drv_x - 0.13, FLOOR_Y + 0.935, dash_z + 0.034)

		# Large Driver-Facing Rugged Transit GPS Navigation Display on Right Articulated Dash Pedestal!
		var nav_piv := Node3D.new()
		nav_piv.position = Vector3(drv_x + 0.46, FLOOR_Y + 1.00, dash_z + 0.06)
		nav_piv.rotation_degrees = Vector3(-12.0, -24.0, 0.0)
		sec.add_child(nav_piv)
		_add_cyl(nav_piv, 0.020, 0.16, Vector3(0.0, -0.14, -0.02), mat_dark, Vector3.ZERO)
		_add_box(nav_piv, Vector3(0.44, 0.28, 0.030), Vector3.ZERO, mat_dark)
		_add_box(nav_piv, Vector3(0.45, 0.016, 0.032), Vector3(0.0, 0.142, 0.0), mat_accent)
		_add_quad(nav_piv, Vector2(0.405, 0.248), Vector3(0.0, 0.0, 0.018), Vector3.ZERO, nav_screen_mat)

		# Overhead Suspended Rear-Door Boarding CCTV Monitor right above the windshield!
		var ov_piv := Node3D.new()
		ov_piv.position = Vector3(drv_x + 0.52, lower_roof_y - 0.34, fz + 0.40)
		ov_piv.rotation_degrees = Vector3(14.0, -20.0, 0.0)
		sec.add_child(ov_piv)
		_add_cyl(ov_piv, 0.015, 0.14, Vector3(0.0, 0.13, 0.0), mat_dark, Vector3.ZERO)
		_add_box(ov_piv, Vector3(0.36, 0.22, 0.030), Vector3.ZERO, mat_dark)
		_add_quad(ov_piv, Vector2(0.33, 0.195), Vector3(0.0, 0.0, 0.018), Vector3.ZERO, door_cctv_mat)

	# Tilted Steering Column + Turn-Signal/Wiper Stalks + Animated 3D Bus Steering Wheel!
	var col_pos := Vector3(drv_x, FLOOR_Y + 0.72, dash_z + 0.24)
	var st_col := _add_cyl(sec, 0.032, 0.44, col_pos, mat_dark, Vector3(44.0, 0.0, 0.0))
	st_col.name = "SteeringColumn"
	# Left turn-signal stalk & right retarder/wiper stalk
	var stalk_l := _add_cyl(sec, 0.008, 0.16, Vector3(drv_x - 0.11, FLOOR_Y + 0.89, dash_z + 0.31), mat_dark, Vector3(0.0, 0.0, 74.0))
	stalk_l.name = "TurnSignalStalk"
	var stalk_r := _add_cyl(sec, 0.008, 0.15, Vector3(drv_x + 0.10, FLOOR_Y + 0.89, dash_z + 0.31), mat_dark, Vector3(0.0, 0.0, -74.0))
	stalk_r.name = "WiperStalk"

	var wheel_mount := Node3D.new()
	wheel_mount.name = "SteeringWheelMount"
	wheel_mount.position = Vector3(drv_x, FLOOR_Y + 0.96, dash_z + 0.36)
	wheel_mount.rotation.x = deg_to_rad(-36.0)
	sec.add_child(wheel_mount)

	var steering_wheel := Node3D.new()
	steering_wheel.name = "SteeringWheel"
	wheel_mount.add_child(steering_wheel)
	var sw_rim := MeshInstance3D.new()
	sw_rim.mesh = _get_steering_wheel_mesh()
	sw_rim.material_override = mat_wood if vintage else mat_rubber
	sw_rim.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	sw_rim.visibility_range_end = 120.0
	sw_rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steering_wheel.add_child(sw_rim)
	_add_cyl(steering_wheel, 0.068, 0.036, Vector3.ZERO, mat_chrome if vintage else mat_dark, Vector3(90.0, 0.0, 0.0))
	_add_box(steering_wheel, Vector3(0.42, 0.026, 0.024), Vector3(0.0, -0.02, 0.0), mat_chrome if vintage else mat_dark)
	_add_box(steering_wheel, Vector3(0.030, 0.22, 0.024), Vector3(0.0, -0.11, 0.0), mat_chrome if vintage else mat_dark)
	_add_box(steering_wheel, Vector3(0.042, 0.022, 0.032), Vector3(0.0, 0.21, 0.0), mat_yellow) # High-vis top-center alignment marker!

	# Animated Accelerator (Gas) & Brake Foot Pedals on Cab Floor!
	var gas_pedal := Node3D.new()
	gas_pedal.name = "GasPedal"
	gas_pedal.position = Vector3(drv_x + 0.14, FLOOR_Y + 0.08, dash_z + 0.06)
	sec.add_child(gas_pedal)
	_add_box(gas_pedal, Vector3(0.075, 0.19, 0.022), Vector3(0.0, 0.09, 0.0), mat_rubber).rotation.x = deg_to_rad(-28.0)

	var brake_pedal := Node3D.new()
	brake_pedal.name = "BrakePedal"
	brake_pedal.position = Vector3(drv_x - 0.03, FLOOR_Y + 0.08, dash_z + 0.08)
	sec.add_child(brake_pedal)
	_add_box(brake_pedal, Vector3(0.11, 0.14, 0.024), Vector3(0.0, 0.08, 0.0), mat_rubber).rotation.x = deg_to_rad(-22.0)

	# Driver's ergonomic air-ride pedestal seat
	_add_cyl(sec, 0.075, 0.42, Vector3(drv_x, FLOOR_Y + 0.22, dash_z + 0.78), mat_steel, Vector3.ZERO)
	_add_box(sec, Vector3(0.48, 0.10, 0.46), Vector3(drv_x, FLOOR_Y + 0.46, dash_z + 0.78), mat_seat)
	_add_box(sec, Vector3(0.46, 0.56, 0.09), Vector3(drv_x, FLOOR_Y + 0.78, dash_z + 0.98), mat_seat)
	_add_box(sec, Vector3(0.26, 0.15, 0.07), Vector3(drv_x, FLOOR_Y + 1.12, dash_z + 1.00), mat_rubber)

	# Driver safety plexiglass barrier behind driver seat
	_add_box(sec, Vector3(0.76, 1.05, 0.03), Vector3(drv_x, FLOOR_Y + 1.10, dash_z + 1.18), mat_part_glass)
	_add_box(sec, Vector3(0.78, 0.04, 0.045), Vector3(drv_x, FLOOR_Y + 1.63, dash_z + 1.18), mat_yellow)

	# Detailed Coin Farebox (投币箱) & Glowing ORCA Smart Card Reader (刷卡机) right beside front boarding aisle!
	var fb_x := 0.28
	var fb_z := fz + 0.88
	_add_box(sec, Vector3(0.24, 0.88, 0.28), Vector3(fb_x, FLOOR_Y + 0.44, fb_z), mat_dark).visibility_range_end = 40.0
	_add_box(sec, Vector3(0.26, 0.14, 0.30), Vector3(fb_x, FLOOR_Y + 0.92, fb_z), mat_steel).visibility_range_end = 40.0
	# Coin slot chute, bill acceptor bezel & transparent coin inspection window (LOD 0: 0..15m!)
	_add_box(sec, Vector3(0.08, 0.025, 0.10), Vector3(fb_x - 0.05, FLOOR_Y + 1.00, fb_z - 0.04), mat_chrome).visibility_range_end = 15.0
	_add_box(sec, Vector3(0.11, 0.032, 0.025), Vector3(fb_x - 0.04, FLOOR_Y + 0.94, fb_z + 0.155), mat_yellow).visibility_range_end = 15.0
	_add_box(sec, Vector3(0.16, 0.18, 0.020), Vector3(fb_x, FLOOR_Y + 0.74, fb_z + 0.145), mat_part_glass).visibility_range_end = 15.0
	var mat_orca := _emit_mat(Color(0.08, 0.44, 0.68), Color(0.18, 0.84, 0.98), 1.25)
	var orca_pad := _add_box(sec, Vector3(0.16, 0.035, 0.18), Vector3(fb_x + 0.05, FLOOR_Y + 1.00, fb_z + 0.03), mat_orca)
	orca_pad.rotation.z = deg_to_rad(-18.0)
	orca_pad.visibility_range_end = 40.0

	# Overhead wide convex interior mirror above windshield (left of overhead CCTV monitor)
	_add_box(sec, Vector3(0.36, 0.11, 0.04), Vector3(drv_x + 0.04, lower_roof_y - 0.22, fz + 0.40), mat_dark)
	_add_box(sec, Vector3(0.32, 0.085, 0.045), Vector3(drv_x + 0.04, lower_roof_y - 0.22, fz + 0.41), mat_chrome)

	# Headlight SpotLight3D for real night illumination on Seattle streets
	var head_spot := SpotLight3D.new()
	head_spot.name = "HeadlampBeam"
	head_spot.light_color = Color(1.0, 0.96, 0.86)
	head_spot.light_energy = 1.4
	head_spot.spot_range = 76.0
	head_spot.spot_angle = 38.0
	head_spot.position = Vector3(0.0, 0.92, fz - 0.12)
	head_spot.rotation.x = deg_to_rad(-5.0)
	sec.add_child(head_spot)

	# First-Person Driver Seat Camera Anchor (Left-Hand Drive — clearly frames Steering Wheel + MFD + Big Nav Screen + Overhead Rear-Door CCTV + Road!)
	var cab_anchor := Node3D.new()
	cab_anchor.name = "CabCameraAnchor"
	cab_anchor.position = Vector3(drv_x, FLOOR_Y + 1.44, dash_z + 0.82)
	sec.add_child(cab_anchor)

	return {
		"head_spot": head_spot,
		"cab_anchor": cab_anchor,
		"steering_wheel": steering_wheel,
		"nav_screen_mat": nav_screen_mat,
		"door_cctv_mat": door_cctv_mat,
		"cab_controls": {
			"steering_wheel": steering_wheel,
			"gas_pedal": gas_pedal,
			"brake_pedal": brake_pedal,
			"mfd_label": mfd_lbl,
			"sig_label": sig_lbl,
			"speed_needle": speed_needle,
			"wipers": [wiper_l_piv, wiper_r_piv],
		},
	}


static func _build_rear_end(
	sec: Node3D,
	width: float,
	hl: float,
	body_h: float,
	double_decker: bool,
	vintage: bool,
	trolley: bool,
	nose_kind: String,
	mat_body: Material,
	mat_accent: Material,
	mat_stripe2: Material,
	mat_dark: Material,
	mat_chrome: Material,
	mat_glass: Material,
	mat_taillight: Material,
	mat_brake: Material,
	mat_turn_l: Material,
	mat_turn_r: Material,
	mat_marker_red: Material,
	mat_led_sign: Material
) -> void:
	var hw := width * 0.5
	var rz := hl

	# Rear bumper
	_add_box(sec, Vector3(width + 0.02, 0.26, 0.22), Vector3(0.0, 0.42, rz - 0.06), mat_dark if not vintage else mat_chrome)

	# Rear engine door / louver panel (solid on modern buses, open corner on 1956 Routemaster)
	var rear_w := (width * 0.56) if nose_kind == "half_cab" else (width - 0.08)
	var rear_cx := (-width * 0.22) if nose_kind == "half_cab" else 0.0
	_add_box(sec, Vector3(rear_w, body_h - 0.52, 0.22), Vector3(rear_cx, 0.44 + (body_h - 0.52) * 0.5, rz - 0.14), mat_body)
	_add_box(sec, Vector3(rear_w + 0.02, 0.24, 0.23), Vector3(rear_cx, 0.86, rz - 0.14), mat_accent)
	# Engine cooling grille slats
	for gy: float in [0.68, 0.82, 0.96, 1.10]:
		_add_box(sec, Vector3(rear_w * 0.62, 0.045, 0.04), Vector3(rear_cx, gy, rz - 0.015), mat_dark)

	# Rear upper window (on double-deckers & vintage buses)
	if double_decker:
		_add_box(sec, Vector3(width - 0.36, 1.05, 0.04), Vector3(0.0, body_h - 0.86, rz - 0.02), mat_glass)
	elif vintage:
		_add_box(sec, Vector3(width - 0.42, 0.86, 0.04), Vector3(0.0, 1.92, rz - 0.02), mat_glass)

	# Rear LED route number box
	_add_box(sec, Vector3(0.86, 0.24, 0.07), Vector3(0.0, body_h - 0.30, rz - 0.01), mat_dark)
	_add_quad(sec, Vector2(0.78, 0.18), Vector3(0.0, body_h - 0.30, rz + 0.028), Vector3.ZERO, mat_led_sign)

	# High-mount center brake light bar + red roofline clearance markers
	_add_box(sec, Vector3(0.58, 0.065, 0.045), Vector3(0.0, body_h - 0.10, rz - 0.01), mat_brake)
	for mx_f: float in [-0.95, -0.22, 0.0, 0.22, 0.95]:
		_add_box(sec, Vector3(0.08, 0.045, 0.045), Vector3(mx_f * (hw - 0.14), body_h - 0.04, rz - 0.12), mat_marker_red)

	# Vertical stacked transit taillights + brake lights + amber turn blinkers
	for s: float in [-1.0, 1.0]:
		var tx := s * (hw - 0.22)
		_add_box(sec, Vector3(0.16, 0.56, 0.05), Vector3(tx, 1.06, rz - 0.01), mat_dark)
		_add_box(sec, Vector3(0.12, 0.14, 0.06), Vector3(tx, 1.24, rz - 0.005), mat_brake)
		_add_box(sec, Vector3(0.12, 0.14, 0.06), Vector3(tx, 1.06, rz - 0.005), mat_taillight)
		_add_box(sec, Vector3(0.12, 0.12, 0.06), Vector3(tx, 0.88, rz - 0.005), mat_turn_r if s > 0 else mat_turn_l)

	# Trolleybus rear retriever reels (the iconic twin spring-loaded rope drums on Seattle trolleybuses!)
	if trolley:
		for rs: float in [-0.36, 0.36]:
			_add_cyl(sec, 0.14, 0.09, Vector3(rs, 1.48, rz + 0.04), mat_dark, Vector3(90.0, 0.0, 0.0))
			_add_cyl(sec, 0.09, 0.10, Vector3(rs, 1.48, rz + 0.045), mat_accent, Vector3(90.0, 0.0, 0.0))


static func _build_roof_equipment(
	sec: Node3D,
	width: float,
	sec_len: float,
	body_h: float,
	roof_kind: String,
	vintage: bool,
	mat_roof: Material,
	mat_body: Material,
	mat_accent: Material,
	mat_dark: Material,
	mat_cove: Material
) -> void:
	var ry := body_h + 0.04
	if vintage or roof_kind == "vintage_arch":
		_add_box(sec, Vector3(width * 0.72, 0.16, sec_len * 0.82), Vector3(0.0, ry + 0.06, 0.0), mat_roof)
		for vz: float in [-2.8, 0.0, 2.8]:
			if absf(vz) < sec_len * 0.42:
				_add_box(sec, Vector3(0.46, 0.08, 0.46), Vector3(0.0, ry + 0.16, vz), mat_dark)
	elif roof_kind == "brt_shroud":
		# Sleek full-length aerodynamic RapidRide / BRT rooftop fairings
		for s: float in [-1.0, 1.0]:
			_add_box(sec, Vector3(0.11, 0.28, sec_len - 0.65), Vector3(s * (width * 0.45), ry + 0.12, 0.0), mat_accent)
		_add_box(sec, Vector3(width * 0.66, 0.24, minf(3.8, sec_len * 0.48)), Vector3(0.0, ry + 0.10, 0.2), mat_dark)
	elif roof_kind == "battery":
		# Electric bus battery pack modules + sleek front shroud
		_add_box(sec, Vector3(width * 0.76, 0.28, minf(3.2, sec_len * 0.34)), Vector3(0.0, ry + 0.12, -sec_len * 0.16), mat_body)
		_add_box(sec, Vector3(width * 0.70, 0.24, minf(2.6, sec_len * 0.28)), Vector3(0.0, ry + 0.10, sec_len * 0.20), mat_dark)
	elif roof_kind == "trolley_box":
		# Trolleybus traction inverter enclosure + HVAC pod
		_add_box(sec, Vector3(width * 0.68, 0.24, minf(2.6, sec_len * 0.32)), Vector3(0.0, ry + 0.10, -sec_len * 0.12), mat_roof)
		_add_box(sec, Vector3(width * 0.56, 0.20, minf(2.0, sec_len * 0.26)), Vector3(0.0, ry + 0.08, sec_len * 0.22), mat_dark)
	else:
		# Classic North American Thermo King rooftop HVAC pod
		_add_box(sec, Vector3(width * 0.70, 0.24, minf(3.4, sec_len * 0.38)), Vector3(0.0, ry + 0.10, 0.35), mat_roof)
		_add_box(sec, Vector3(width * 0.60, 0.06, minf(2.8, sec_len * 0.32)), Vector3(0.0, ry + 0.24, 0.35), mat_dark)


static func _build_trolley_poles(
	sec: Node3D,
	width: float,
	sec_len: float,
	body_h: float,
	mat_dark: Material,
	mat_steel: Material,
	mat_accent: Material,
	trolley_poles: Array[Node3D]
) -> void:
	# Twin insulated bases on roof + twin long fiberglass poles sweeping backward & upward to 5.45m wire!
	var base_z := -sec_len * 0.12
	var base_y := body_h + 0.22
	_add_box(sec, Vector3(1.10, 0.12, 0.90), Vector3(0.0, base_y - 0.04, base_z), mat_dark)
	for s: float in [-0.30, 0.30]:
		var piv := Node3D.new()
		piv.name = "TrolleyPole_%s" % ("R" if s > 0 else "L")
		piv.position = Vector3(s, base_y + 0.04, base_z)
		sec.add_child(piv)
		trolley_poles.append(piv)
		_add_cyl(piv, 0.08, 0.16, Vector3.ZERO, mat_dark, Vector3.ZERO)
		# Long slender angled pole reaching up +2.15m and backward +4.8m
		var pole_len := 5.25
		var pole := _add_cyl(piv, 0.024, pole_len, Vector3(0.0, 1.08, 2.38), mat_accent, Vector3(65.5, 0.0, 0.0))
		pole.visibility_range_end = 420.0
		# Carbon contact harp / shoe at the tip
		_add_box(piv, Vector3(0.08, 0.07, 0.22), Vector3(0.0, 2.16, 4.76), mat_steel)


static func _add_bus_seat(
	sec: Node3D,
	sx: float,
	base_y: float,
	sz: float,
	side: float,
	vintage: bool,
	mat_dark: Material,
	mat_seat: Material,
	mat_wood: Material,
	mat_yellow: Material,
	mat_steel: Material,
	mat_brass: Material
) -> void:
	if vintage:
		_add_box(sec, Vector3(0.46, 0.06, 0.50), Vector3(sx, base_y + 0.42, sz), mat_wood)
		_add_box(sec, Vector3(0.44, 0.44, 0.06), Vector3(sx, base_y + 0.66, sz + 0.22), mat_wood)
		_add_box(sec, Vector3(0.05, 0.38, 0.36), Vector3(sx, base_y + 0.20, sz), mat_dark)
		_add_cyl(sec, 0.015, 0.16, Vector3(sx - side * 0.20, base_y + 0.90, sz + 0.22), mat_brass, Vector3.ZERO)
	else:
		var shell := MeshInstance3D.new()
		shell.mesh = _get_seat_mesh(false)
		shell.material_override = mat_dark
		shell.position = Vector3(sx, base_y + 0.43, sz)
		shell.visibility_range_end = 150.0
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sec.add_child(shell)
		var cushion := MeshInstance3D.new()
		cushion.mesh = _get_seat_mesh(true)
		cushion.material_override = mat_seat
		cushion.position = Vector3(sx, base_y + 0.43, sz)
		cushion.visibility_range_end = 150.0
		cushion.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sec.add_child(cushion)
		_add_box(sec, Vector3(0.030, 0.12, 0.030), Vector3(sx - side * 0.20, base_y + 1.02, sz + 0.24), mat_yellow)
		_add_box(sec, Vector3(0.12, 0.028, 0.030), Vector3(sx - side * 0.14, base_y + 1.08, sz + 0.24), mat_yellow)
		_add_box(sec, Vector3(0.36, 0.05, 0.07), Vector3(sx, base_y + 0.36, sz), mat_steel)


# =========================================================================
# RUNTIME ANIMATION & UPDATE API
# =========================================================================

static func update_wheels_and_steering(binfo: Dictionary, speed_mps: float, steer_rad: float, dt: float) -> void:
	var d_ang := (speed_mps / WHEEL_RADIUS) * dt
	var cur_a := fmod(float(binfo.get("wheel_angle", 0.0)) - d_ang, TAU)
	binfo["wheel_angle"] = cur_a
	for sp: Node3D in binfo.get("wheel_spinners", []):
		if is_instance_valid(sp):
			sp.rotation.x = cur_a
	var clamped_st := clampf(steer_rad, -0.52, 0.52)
	for piv: Node3D in binfo.get("front_wheel_pivots", []):
		if is_instance_valid(piv):
			piv.rotation.y = clamped_st
	var sw: Node3D = binfo.get("steering_wheel")
	if is_instance_valid(sw):
		sw.rotation.z = clamped_st * 4.5 # Bus steering ratio (~4.5x wheel angle!)


static func update_lights_and_signals(
	binfo: Dictionary,
	braking: bool,
	turn_dir: int, # -1 left, 0 none, +1 right
	blink_on: bool
) -> void:
	_set_lamp_energy(binfo.get("brake_mat") as Material, 3.2 if braking else 0.35)
	_set_lamp_energy(binfo.get("turn_l_mat") as Material, 2.8 if (turn_dir < 0 and blink_on) else 0.0)
	_set_lamp_energy(binfo.get("turn_r_mat") as Material, 2.8 if (turn_dir > 0 and blink_on) else 0.0)


static func _set_lamp_energy(mat: Material, energy: float) -> void:
	if mat == null:
		return
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("emit_energy", energy)
	elif mat is StandardMaterial3D:
		(mat as StandardMaterial3D).emission_energy_multiplier = energy


static func set_headsign(binfo: Dictionary, badge: String, dest: String, badge_col: Color) -> void:
	var m: StandardMaterial3D = binfo.get("led_sign_mat")
	if m != null:
		m.albedo_texture = CabTextureGen.get_led_headsign_tex(badge, dest, badge_col)


static func update_doors(binfo: Dictionary, open_ratio: float, dock_info: Dictionary = {}) -> Dictionary:
	var r := clampf(open_ratio, 0.0, 1.0)
	var doors: Array = binfo.get("doors", [])
	var open_leaves := 0
	for d: Dictionary in doors:
		var node: Node3D = d["node"]
		if not is_instance_valid(node):
			continue
		var side: float = float(d["side"])
		var base_x: float = float(d["base_x"])
		var closed_z: float = float(d["closed_z"])
		var dir: float = float(d["dir"])
		var is_vint: bool = bool(d.get("vintage", false))
		var is_front_d: bool = bool(d.get("is_front_door", false))
		if r > 0.05:
			open_leaves += 1
		if is_vint or is_front_d:
			# Authentic inward-gliding bi-fold transit bus front door!
			node.position.x = base_x - r * 0.14 * side
			node.position.z = closed_z + r * 0.36 * dir
			node.rotation.y = side * dir * deg_to_rad(r * 78.0)
		else:
			# Modern outward-plug sliding center/rear exit door
			var out_shift := minf(r * 3.0, 1.0) * 0.09 * side
			var z_shift := maxf(0.0, (r - 0.14) / 0.86) * 0.52 * dir
			node.position.x = base_x + out_shift
			node.position.z = closed_z + z_shift

	# Deploy wheelchair ramp smoothly when front door opens at a stop
	var ramp: Node3D = binfo.get("ramp_node")
	if is_instance_valid(ramp):
		var ext := clampf(r * 1.6, 0.0, 1.0)
		var hw := float(binfo.get("width", 2.58)) * 0.5
		ramp.position.x = (hw - 0.18) + ext * 0.44
		ramp.rotation.z = deg_to_rad(-ext * 12.0)

	var led_mat: StandardMaterial3D = binfo.get("door_led_mat")
	if led_mat != null:
		led_mat.emission_energy_multiplier = 2.4 if open_leaves > 0 else 0.0

	var total_doors := maxi(1, doors.size() / 2)
	return {
		"open_doorways": open_leaves / 2,
		"total_doorways": total_doors,
	}


# Dynamically deform 3D fan-folding accordion bellows + rotating circular turntable between front & rear sections!
static func update_articulation_bellows(binfo: Dictionary, tf_f: Transform3D, tf_r: Transform3D) -> void:
	var gws: Array = binfo.get("gangways", [])
	var ext_m: ImmediateMesh = binfo.get("bellows_ext_mesh")
	var int_m: ImmediateMesh = binfo.get("bellows_int_mesh")
	if ext_m == null:
		return

	var front_len := float(binfo.get("front_len", 10.6))
	var rear_len := float(binfo.get("rear_len", 7.4))
	var width := float(binfo.get("width", 2.58))
	var body_h := float(binfo.get("height", 3.18))

	var z_f := front_len * 0.5 - 0.06
	var z_r := -rear_len * 0.5 + 0.06
	var p0 := tf_f * Vector3(0.0, 0.0, z_f)
	var p1 := tf_r * Vector3(0.0, 0.0, z_r)
	var t0 := tf_f.basis.z
	var t1 := -tf_r.basis.z
	var chord := maxf(0.25, p0.distance_to(p1))
	var c1 := p0 + t0 * (chord * 0.36)
	var c2 := p1 + t1 * (chord * 0.36)

	var bas_f := tf_f.basis.orthonormalized()
	var bas_r := tf_r.basis.orthonormalized()
	var q_f := bas_f.get_rotation_quaternion()
	var q_r := bas_r.get_rotation_quaternion()

	# Position rotating steel turntable floor disc at exact kingpin center with half-fold orientation!
	if not gws.is_empty():
		var gw_n := gws[0] as Node3D
		if is_instance_valid(gw_n):
			var mid_p := 0.125 * p0 + 0.375 * c1 + 0.375 * c2 + 0.125 * p1
			var mid_b := Basis(q_f.slerp(q_r, 0.5)).orthonormalized()
			gw_n.transform = Transform3D(mid_b, mid_p)

	# 9-point U-shaped exterior cross-section profile (left skirt -> left wall -> roof -> right wall -> right skirt)
	var hw := width * 0.5 - 0.015
	var y_bot := 0.36
	var y_mid := (y_bot + body_h - 0.22) * 0.5
	var y_sh := body_h - 0.22
	var y_top := body_h - 0.02
	var prof_ext: Array[Vector2] = [
		Vector2(-hw, y_bot),
		Vector2(-hw, y_mid),
		Vector2(-hw, y_sh),
		Vector2(-hw + 0.16, y_top),
		Vector2(0.0, y_top + 0.02),
		Vector2(hw - 0.16, y_top),
		Vector2(hw, y_sh),
		Vector2(hw, y_mid),
		Vector2(hw, y_bot),
	]
	var nrm_ext: Array[Vector2] = [
		Vector2(-1.0, 0.0),
		Vector2(-1.0, 0.0),
		Vector2(-0.92, 0.38),
		Vector2(-0.38, 0.92),
		Vector2(0.0, 1.0),
		Vector2(0.38, 0.92),
		Vector2(0.92, 0.38),
		Vector2(1.0, 0.0),
		Vector2(1.0, 0.0),
	]

	var rings := 10 # 5 crisp deep 3D accordion folds (odd = valley, even = crest, endpoints = flush welded collar!)
	var ring_pts_ext: Array = []
	var ring_pts_int: Array = []
	var ring_cols_ext: Array[Color] = []
	var ring_cols_int: Array[Color] = []

	for k in range(rings + 1):
		var u := float(k) / float(rings)
		var omt := 1.0 - u
		var orig := (omt * omt * omt) * p0 + (3.0 * omt * omt * u) * c1 + (3.0 * omt * u * u) * c2 + (u * u * u) * p1
		var bas_k := Basis(q_f.slerp(q_r, u)).orthonormalized()
		var pleat_off := 0.0
		var col_e := Color(0.15, 0.16, 0.175)
		var col_i := Color(0.68, 0.70, 0.73)
		if k > 0 and k < rings:
			if k % 2 == 1:
				pleat_off = -0.075 # Deep recessed rubber fold valley
				col_e = Color(0.10, 0.108, 0.118)
				col_i = Color(0.56, 0.58, 0.62)
			else:
				pleat_off = 0.032 # Proud outer rubber fold ridge
				col_e = Color(0.20, 0.215, 0.235)
				col_i = Color(0.76, 0.78, 0.81)
		ring_cols_ext.append(col_e)
		ring_cols_int.append(col_i)

		var row_e: Array[Vector3] = []
		var row_i: Array[Vector3] = []
		for pi in range(prof_ext.size()):
			var pr := prof_ext[pi]
			var pn := nrm_ext[pi]
			var pe_loc := Vector3(pr.x + pn.x * pleat_off, pr.y + pn.y * pleat_off, 0.0)
			row_e.append(orig + bas_k * pe_loc)
			if int_m != null:
				var pi_loc := Vector3(pr.x - pn.x * (0.14 - pleat_off * 0.45), maxf(FLOOR_Y + 0.02, pr.y - pn.y * (0.14 - pleat_off * 0.45)), 0.0)
				row_i.append(orig + bas_k * pi_loc)
		ring_pts_ext.append(row_e)
		if int_m != null:
			ring_pts_int.append(row_i)

	# Emit exterior pleated rubber shell with real per-quad normals so sunlight highlights every accordion ridge!
	ext_m.clear_surfaces()
	ext_m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var np := prof_ext.size()
	for k in range(rings):
		var r0: Array = ring_pts_ext[k]
		var r1: Array = ring_pts_ext[k + 1]
		var c_a := ring_cols_ext[k]
		var c_b := ring_cols_ext[k + 1]
		for j in range(np - 1):
			var v00: Vector3 = r0[j]
			var v01: Vector3 = r0[j + 1]
			var v11: Vector3 = r1[j + 1]
			var v10: Vector3 = r1[j]
			var fn := (v10 - v00).cross(v01 - v00)
			fn = fn.normalized() if fn.length_squared() > 1e-8 else Vector3.UP
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_a); ext_m.surface_add_vertex(v00)
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_a); ext_m.surface_add_vertex(v01)
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_b); ext_m.surface_add_vertex(v11)
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_a); ext_m.surface_add_vertex(v00)
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_b); ext_m.surface_add_vertex(v11)
			ext_m.surface_set_normal(fn); ext_m.surface_set_color(c_b); ext_m.surface_add_vertex(v10)
	ext_m.surface_end()

	# Emit interior light-grey pleated accordion lining (completely encloses cabin during turns!)
	if int_m != null:
		int_m.clear_surfaces()
		int_m.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in range(rings):
			var r0: Array = ring_pts_int[k]
			var r1: Array = ring_pts_int[k + 1]
			var c_a := ring_cols_int[k]
			var c_b := ring_cols_int[k + 1]
			for j in range(np - 1):
				var v00: Vector3 = r0[j]
				var v01: Vector3 = r0[j + 1]
				var v11: Vector3 = r1[j + 1]
				var v10: Vector3 = r1[j]
				var fn := (v01 - v00).cross(v10 - v00)
				fn = fn.normalized() if fn.length_squared() > 1e-8 else Vector3.DOWN
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_a); int_m.surface_add_vertex(v00)
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_b); int_m.surface_add_vertex(v11)
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_a); int_m.surface_add_vertex(v01)
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_a); int_m.surface_add_vertex(v00)
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_b); int_m.surface_add_vertex(v10)
				int_m.surface_set_normal(fn); int_m.surface_set_color(c_b); int_m.surface_add_vertex(v11)
		int_m.surface_end()


static func set_onboard_passengers_culled(binfo: Dictionary, culled: bool, pax_count: int, capacity: int) -> void:
	if bool(binfo.get("pax_culled", false)) == culled:
		return
	binfo["pax_culled"] = culled
	if culled:
		for rig: Dictionary in binfo.get("onboard_rigs", []):
			var n: Node3D = rig.get("root")
			if is_instance_valid(n):
				n.visible = false
	else:
		update_onboard_passengers(binfo, pax_count, capacity)


static func update_onboard_passengers(binfo: Dictionary, pax_count: int, capacity: int) -> void:
	if bool(binfo.get("pax_culled", false)):
		return
	var rigs: Array = binfo.get("onboard_rigs", [])
	if rigs.is_empty():
		return
	var max_rigs := rigs.size()
	var show_n := 0
	if pax_count <= 0:
		show_n = 0
	elif pax_count <= 10:
		show_n = mini(pax_count, max_rigs)
	else:
		var rest_ratio := clampf(float(pax_count - 10) / float(maxi(1, int(capacity * 0.65) - 10)), 0.0, 1.0)
		show_n = mini(max_rigs, 10 + int(ceil(rest_ratio * float(maxi(0, max_rigs - 10)))))
	for i in range(max_rigs):
		var rig: Dictionary = rigs[i]
		var n: Node3D = rig.get("root")
		if is_instance_valid(n):
			var should_show := (i < show_n)
			if should_show and not n.visible:
				rig["pop_t"] = 0.0
				n.scale = Vector3(0.45, 0.45, 0.45)
			n.visible = should_show


static func animate_onboard_passengers(binfo: Dictionary, time_sec: float, speed_mps: float, accel_mps2: float, dt: float) -> void:
	var rigs: Array = binfo.get("onboard_rigs", [])
	if rigs.is_empty():
		return
	var move_amp := clampf(speed_mps / 9.5, 0.0, 1.0)
	var inertia_pitch := clampf(-accel_mps2 * 0.065, -0.14, 0.14)
	for rig: Dictionary in rigs:
		var root_n: Node3D = rig.get("root")
		if not is_instance_valid(root_n) or not root_n.visible:
			continue
		var pop_t := float(rig.get("pop_t", 1.0))
		if pop_t < 1.0:
			pop_t = minf(1.0, pop_t + dt * 4.5)
			rig["pop_t"] = pop_t
			var s_ease := 1.0 - pow(1.0 - pop_t, 3.0)
			var sc := lerpf(0.45, 1.0, s_ease)
			root_n.scale = Vector3(sc, sc, sc)
		var torso: Node3D = rig.get("torso")
		var head: Node3D = rig.get("head")
		var arm_l: Node3D = rig.get("arm_l")
		var arm_r: Node3D = rig.get("arm_r")
		var seed := float(rig.get("seed", 0.0))
		var side := float(rig.get("side", 1.0))
		var is_standing := bool(rig.get("is_standing", false))
		if is_standing:
			if is_instance_valid(torso):
				torso.rotation.x = inertia_pitch * 1.1 + sin(time_sec * 2.5 + seed) * 0.036 * (0.25 + move_amp)
				torso.rotation.z = sin(time_sec * 3.1 + seed * 1.4) * 0.045 * (0.20 + move_amp)
			if is_instance_valid(head):
				head.rotation.y = sin(time_sec * 0.78 + seed) * 0.42
				head.rotation.x = sin(time_sec * 1.15 + seed * 0.7) * 0.08
			if is_instance_valid(arm_l):
				arm_l.rotation.x = deg_to_rad(-16.0) + sin(time_sec * 2.2 + seed) * 0.09 * (0.3 + move_amp)
		else:
			if is_instance_valid(torso):
				torso.rotation.x = inertia_pitch * 0.55 + sin(time_sec * 1.7 + seed) * 0.024
				torso.rotation.z = sin(time_sec * 2.8 + seed) * 0.020 * move_amp
			if is_instance_valid(head):
				var win_yaw := -side * 0.50 * (0.45 + 0.55 * sin(time_sec * 0.52 + seed))
				head.rotation.y = win_yaw + sin(time_sec * 0.95 + seed * 1.9) * 0.16
				head.rotation.x = (0.14 if bool(rig.get("has_phone", false)) else 0.0) + sin(time_sec * 0.85 + seed) * 0.07
			if is_instance_valid(arm_r) and bool(rig.get("has_phone", false)):
				arm_r.rotation.x = deg_to_rad(-44.0) + sin(time_sec * 2.1 + seed) * 0.05


# Merge static leaf MeshInstance3D parts per section by (material, cast_shadow, lod_tier)
# while preserving every animated wheel, door, ramp, steering wheel, wiper, trolley pole & passenger rig!
static func _merge_static_bus_meshes(binfo: Dictionary) -> void:
	var keep := {}
	for d: Dictionary in binfo.get("doors", []):
		if d.get("node") is Object:
			keep[(d["node"] as Object).get_instance_id()] = true
	if binfo.get("ramp_node") is Object:
		keep[(binfo["ramp_node"] as Object).get_instance_id()] = true
	for pn in binfo.get("onboard_pax", []):
		if pn is Object:
			keep[(pn as Object).get_instance_id()] = true
	for sp in binfo.get("wheel_spinners", []):
		if sp is Object:
			keep[(sp as Object).get_instance_id()] = true
	for fp in binfo.get("front_wheel_pivots", []):
		if fp is Object:
			keep[(fp as Object).get_instance_id()] = true
	for tp in binfo.get("trolley_poles", []):
		if tp is Object:
			keep[(tp as Object).get_instance_id()] = true
	if binfo.get("steering_wheel") is Object:
		keep[(binfo["steering_wheel"] as Object).get_instance_id()] = true
	var cc: Dictionary = binfo.get("cab_controls", {})
	for v in cc.values():
		if v is Object:
			keep[(v as Object).get_instance_id()] = true
		elif v is Array:
			for elem in v:
				if elem is Object:
					keep[(elem as Object).get_instance_id()] = true

	var containers: Array = []
	for sec in binfo.get("sections", []):
		containers.append(sec)
	for gw in binfo.get("gangways", []):
		containers.append(gw)

	for cont: Node3D in containers:
		if not is_instance_valid(cont):
			continue
		var groups := {}
		for ch in cont.get_children():
			if not (ch is MeshInstance3D):
				continue
			var mi := ch as MeshInstance3D
			if mi.mesh == null or mi.get_child_count() > 0 or keep.has(mi.get_instance_id()) or mi.name == "BusLOD3Shell":
				continue
			var mat: Material = mi.material_override
			if mat == null and mi.mesh.get_surface_count() > 0:
				mat = mi.mesh.surface_get_material(0)
			var cast_sh := mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			# Strict 4-Tier Distance LOD buckets: LOD0 (0..15m), LOD1 (0..40m), LOD2 (0..100m -> hands off to LOD3Shell at 100m!)
			var vis_b := mi.visibility_range_begin
			var vis_e := mi.visibility_range_end
			if vis_e <= 0.0 or vis_e > 100.0:
				vis_e = 100.0
			var tier := 0 if vis_e <= 16.0 else (1 if vis_e <= 42.0 else 2)
			var mat_id := mat.get_instance_id() if mat != null else 0
			var gk := "%d_%d_%d_%d" % [mat_id, 1 if cast_sh else 0, tier, int(round(vis_b))]
			if not groups.has(gk):
				groups[gk] = {"mat": mat, "cast_sh": cast_sh, "vis_b": vis_b, "vis": vis_e, "items": []}
			var g: Dictionary = groups[gk]
			(g["items"] as Array).append(mi)
			if vis_e > float(g["vis"]):
				g["vis"] = vis_e

		var b_i := 0
		for gk: String in groups.keys():
			var g: Dictionary = groups[gk]
			var items: Array = g["items"]
			if items.size() <= 1:
				var single_mi := items[0] as MeshInstance3D
				if single_mi.visibility_range_end <= 0.0 or single_mi.visibility_range_end > 100.0:
					single_mi.visibility_range_end = 100.0
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var appended := 0
			for mi: MeshInstance3D in items:
				if mi.mesh.get_surface_count() <= 0:
					continue
				st.append_from(mi.mesh, 0, mi.transform)
				appended += 1
			if appended == 0:
				continue
			var merged := MeshInstance3D.new()
			merged.name = "BusBatch_%d" % b_i
			b_i += 1
			st.generate_tangents()
			merged.mesh = st.commit()
			if g["mat"] != null:
				merged.material_override = g["mat"]
			merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(g["cast_sh"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if float(g["vis_b"]) > 0.0:
				merged.visibility_range_begin = float(g["vis_b"])
			merged.visibility_range_end = float(g["vis"])
			cont.add_child(merged)
			for old_mi: MeshInstance3D in items:
				cont.remove_child(old_mi)
				old_mi.queue_free()


# =========================================================================
# PASSENGER RIGS & PROCEDURAL MESH HELPERS
# =========================================================================

static func _build_seated_passenger(seed_i: int, sx: float, sy: float, sz: float, side: float) -> Dictionary:
	var p := Node3D.new()
	p.position = Vector3(sx, sy, sz)
	var h_sc := 0.94 + float(seed_i % 5) * 0.025
	p.scale = Vector3(h_sc, h_sc, h_sc)
	var coat_pal: Array[Color] = [
		Color(0.14, 0.23, 0.36), Color(0.50, 0.38, 0.25), Color(0.20, 0.29, 0.23),
		Color(0.26, 0.26, 0.30), Color(0.45, 0.18, 0.19), Color(0.35, 0.40, 0.46),
	]
	var skin_pal: Array[Color] = [
		Color(0.87, 0.71, 0.60), Color(0.78, 0.60, 0.47), Color(0.90, 0.76, 0.66), Color(0.56, 0.40, 0.30),
	]
	var hair_pal: Array[Color] = [
		Color(0.11, 0.09, 0.08), Color(0.25, 0.16, 0.10), Color(0.38, 0.28, 0.16), Color(0.17, 0.16, 0.15),
	]
	var pants_pal: Array[Color] = [
		Color(0.20, 0.31, 0.48), Color(0.56, 0.49, 0.38), Color(0.36, 0.38, 0.42),
		Color(0.26, 0.32, 0.24), Color(0.34, 0.44, 0.56), Color(0.42, 0.34, 0.28),
	]
	var arch := seed_i % 4
	var hair_st := (seed_i / 2) % 4
	var wears_skirt := (arch == 2 or (seed_i % 3 == 1))
	var mat_coat := _make_mat(coat_pal[seed_i % coat_pal.size()], 0.84, 0.0)
	var mat_skin := _make_mat(skin_pal[seed_i % skin_pal.size()], 0.62, 0.0)
	var mat_pants := _make_mat(pants_pal[seed_i % pants_pal.size()], 0.86, 0.0)
	var mat_hair := _make_mat(hair_pal[seed_i % hair_pal.size()], 0.76, 0.0)
	var mat_shoe := _make_mat(Color(0.18, 0.16, 0.15), 0.72, 0.0)
	var mat_leg_low: Material = mat_skin if wears_skirt else mat_pants

	var thigh_m := HumanMeshGen.get_thigh_mesh()
	var shin_m := HumanMeshGen.get_shin_mesh()
	var shoe_m := HumanMeshGen.get_shoe_mesh()
	for lx: float in [-0.085, 0.085]:
		_add_mesh_inst(p, thigh_m, Vector3(lx, 0.03, -0.10), Vector3(90.0, 0.0, 0.0), mat_coat if wears_skirt else mat_pants)
		_add_mesh_inst(p, shin_m, Vector3(lx, -0.18, -0.25), Vector3.ZERO, mat_leg_low)
		_add_mesh_inst(p, shoe_m, Vector3(lx, -0.39, -0.27), Vector3.ZERO, mat_shoe)
	if wears_skirt:
		_add_box(p, Vector3(0.32, 0.08, 0.34), Vector3(0.0, 0.06, -0.09), mat_coat)

	var torso := Node3D.new()
	torso.position = Vector3(0.0, 0.26, 0.05)
	p.add_child(torso)
	_add_mesh_inst(torso, HumanMeshGen.get_torso_mesh(arch), Vector3.ZERO, Vector3.ZERO, mat_coat)
	_add_mesh_inst(torso, HumanMeshGen.get_collar_mesh(arch), Vector3.ZERO, Vector3.ZERO, mat_coat)
	_add_mesh_inst(torso, HumanMeshGen.get_neck_mesh(), Vector3(0.0, 0.295, 0.0), Vector3.ZERO, mat_skin)

	var sh_x := 0.166 if arch == 2 else 0.180
	var arm_l := Node3D.new()
	arm_l.position = Vector3(-sh_x, 0.175, 0.0)
	arm_l.rotation.x = deg_to_rad(-28.0)
	torso.add_child(arm_l)
	_add_mesh_inst(arm_l, HumanMeshGen.get_upper_arm_mesh(), Vector3(0.0, -0.12, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_l, HumanMeshGen.get_forearm_mesh(), Vector3(0.0, -0.28, -0.05), Vector3(-25.0, 0.0, 0.0), mat_coat)
	_add_mesh_inst(arm_l, HumanMeshGen.get_hand_mesh(), Vector3(0.0, -0.39, -0.09), Vector3.ZERO, mat_skin)

	var has_phone := (seed_i % 3 == 0)
	var arm_r := Node3D.new()
	arm_r.position = Vector3(sh_x, 0.175, 0.0)
	arm_r.rotation.x = deg_to_rad(-44.0 if has_phone else -26.0)
	torso.add_child(arm_r)
	_add_mesh_inst(arm_r, HumanMeshGen.get_upper_arm_mesh(), Vector3(0.0, -0.12, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_r, HumanMeshGen.get_forearm_mesh(), Vector3(0.0, -0.28, -0.05), Vector3(-25.0, 0.0, 0.0), mat_coat)
	_add_mesh_inst(arm_r, HumanMeshGen.get_hand_mesh(), Vector3(0.0, -0.39, -0.09), Vector3.ZERO, mat_skin)
	if has_phone:
		var mat_phone := _emit_mat(Color(0.12, 0.18, 0.24), Color(0.45, 0.78, 0.98), 1.2)
		_add_box(arm_r, Vector3(0.062, 0.012, 0.105), Vector3(-0.04, -0.39, -0.12), mat_phone)

	var head := HumanMeshGen.build_detailed_head(
		torso, mat_skin, mat_hair, hair_st,
		skin_pal[seed_i % skin_pal.size()], hair_pal[seed_i % hair_pal.size()],
		(seed_i % 4 == 1)
	)
	head.position = Vector3(0.0, 0.40, -0.005)
	return {
		"root": p, "torso": torso, "head": head, "arm_l": arm_l, "arm_r": arm_r,
		"is_standing": false, "has_phone": has_phone, "side": side,
		"seed": float(seed_i) * 1.73, "pop_t": 1.0,
	}


static func _build_standing_passenger(seed_i: int, ax: float, ay: float, az: float) -> Dictionary:
	var p := Node3D.new()
	p.position = Vector3(ax, ay, az)
	p.scale = Vector3(0.95, 0.95, 0.95)
	var coat_pal: Array[Color] = [
		Color(0.16, 0.28, 0.42), Color(0.46, 0.20, 0.19), Color(0.22, 0.32, 0.24),
		Color(0.54, 0.42, 0.28), Color(0.28, 0.26, 0.32),
	]
	var arch := seed_i % 4
	var hair_st := (seed_i + 1) % 4
	var mat_coat := _make_mat(coat_pal[seed_i % coat_pal.size()], 0.84, 0.0)
	var mat_skin := _make_mat(Color(0.85, 0.69, 0.58), 0.62, 0.0)
	var mat_pants := _make_mat(Color(0.24, 0.32, 0.44), 0.86, 0.0)
	var mat_hair := _make_mat(Color(0.13, 0.10, 0.08), 0.76, 0.0)
	var mat_shoe := _make_mat(Color(0.18, 0.16, 0.15), 0.72, 0.0)

	for lx: float in [-0.085, 0.085]:
		_add_mesh_inst(p, HumanMeshGen.get_thigh_mesh(), Vector3(lx, 0.62, 0.0), Vector3.ZERO, mat_pants)
		_add_mesh_inst(p, HumanMeshGen.get_shin_mesh(), Vector3(lx, 0.22, 0.0), Vector3.ZERO, mat_pants)
		_add_mesh_inst(p, HumanMeshGen.get_shoe_mesh(), Vector3(lx, 0.0, -0.02), Vector3.ZERO, mat_shoe)

	var torso := Node3D.new()
	torso.position = Vector3(0.0, 1.08, 0.0)
	p.add_child(torso)
	_add_mesh_inst(torso, HumanMeshGen.get_torso_mesh(arch), Vector3.ZERO, Vector3.ZERO, mat_coat)
	_add_mesh_inst(torso, HumanMeshGen.get_collar_mesh(arch), Vector3.ZERO, Vector3.ZERO, mat_coat)
	_add_mesh_inst(torso, HumanMeshGen.get_neck_mesh(), Vector3(0.0, 0.295, 0.0), Vector3.ZERO, mat_skin)

	var hold_right := (ax >= 0.0)
	var sh_x := 0.175
	var arm_l := Node3D.new()
	arm_l.position = Vector3(-sh_x, 0.175, 0.0)
	arm_l.rotation.x = deg_to_rad(-172.0 if not hold_right else -14.0)
	torso.add_child(arm_l)
	_add_mesh_inst(arm_l, HumanMeshGen.get_upper_arm_mesh(), Vector3(0.0, -0.12, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_l, HumanMeshGen.get_forearm_mesh(), Vector3(0.0, -0.32, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_l, HumanMeshGen.get_hand_mesh(), Vector3(0.0, -0.43, 0.0), Vector3.ZERO, mat_skin)

	var arm_r := Node3D.new()
	arm_r.position = Vector3(sh_x, 0.175, 0.0)
	arm_r.rotation.x = deg_to_rad(-172.0 if hold_right else -14.0)
	torso.add_child(arm_r)
	_add_mesh_inst(arm_r, HumanMeshGen.get_upper_arm_mesh(), Vector3(0.0, -0.12, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_r, HumanMeshGen.get_forearm_mesh(), Vector3(0.0, -0.32, 0.0), Vector3.ZERO, mat_coat)
	_add_mesh_inst(arm_r, HumanMeshGen.get_hand_mesh(), Vector3(0.0, -0.43, 0.0), Vector3.ZERO, mat_skin)

	var head := HumanMeshGen.build_detailed_head(torso, mat_skin, mat_hair, hair_st, Color(0.85, 0.69, 0.58), Color(0.13, 0.10, 0.08), (seed_i % 4 == 2))
	head.position = Vector3(0.0, 0.40, -0.005)
	return {
		"root": p, "torso": torso, "head": head, "arm_l": arm_l, "arm_r": arm_r,
		"is_standing": true, "has_phone": false, "side": signf(ax),
		"seed": float(seed_i) * 2.17, "pop_t": 1.0,
	}


static func _shader_body(sh: Shader, col: Color, met: float, rough: float, cc: float, seam: float, body_maps: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", col)
	m.set_shader_parameter("metallic_val", met)
	m.set_shader_parameter("rough_val", rough)
	m.set_shader_parameter("clearcoat_val", cc)
	m.set_shader_parameter("seam_strength", seam)
	if not body_maps.is_empty():
		m.set_shader_parameter("panel_normal", body_maps["normal"])
		m.set_shader_parameter("panel_orm", body_maps["orm"])
		m.set_shader_parameter("has_panel_maps", 1.0)
	return m


static func _lamp_mat(sh: Shader, col: Color, energy: float, cols: float, rows: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("lamp_color", col)
	m.set_shader_parameter("emit_energy", energy)
	m.set_shader_parameter("led_cols", cols)
	m.set_shader_parameter("led_rows", rows)
	return m


static func _make_orm_mat(
	col: Color,
	albedo_tex: Texture2D,
	normal_tex: Texture2D,
	orm_tex: Texture2D,
	rough: float,
	metal: float,
	uv_sc: Vector3 = Vector3.ONE
) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.uv1_scale = uv_sc
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if albedo_tex != null:
		m.albedo_texture = albedo_tex
	if normal_tex != null:
		m.normal_enabled = true
		m.normal_texture = normal_tex
		m.normal_scale = 0.85
	if orm_tex != null:
		# Packed Linear ORM: R=AO, G=Roughness, B=Metallic!
		m.ao_enabled = true
		m.ao_texture = orm_tex
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness = 1.0
		m.roughness_texture = orm_tex
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic = 1.0
		m.metallic_texture = orm_tex
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	return m


static func _make_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(clampf(col.r, 0.118, 0.941), clampf(col.g, 0.118, 0.941), clampf(col.b, 0.118, 0.941), col.a)
	m.roughness = rough
	m.metallic = metal
	return m


static func _emit_mat(alb: Color, em: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = alb
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = em
	m.emission_energy_multiplier = energy
	return m


static func _add_mesh_inst(parent: Node3D, m: Mesh, pos: Vector3, rot_deg: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.visibility_range_end = 140.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	var max_dim := maxf(sz.x, maxf(sz.y, sz.z))
	var min_dim := minf(sz.x, minf(sz.y, sz.z))
	mi.visibility_range_end = 800.0 if max_dim >= 1.4 else (320.0 if max_dim >= 0.55 else 160.0)
	if max_dim < 1.2 or min_dim <= 0.045:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot_deg: Vector3, segs: int = 14) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = segs
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.visibility_range_end = 450.0 if r >= 0.25 else 180.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _add_quad(parent: Node3D, sz: Vector2, pos: Vector3, rot_deg: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = sz
	qm.material = mat
	mi.mesh = qm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.visibility_range_end = 260.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static var _shape_cache: Dictionary = {}


static func _get_strap_ring_mesh() -> Mesh:
	if not _shape_cache.has("ring"):
		var t := TorusMesh.new()
		t.inner_radius = 0.046
		t.outer_radius = 0.062
		t.rings = 14
		t.ring_segments = 6
		_shape_cache["ring"] = t
	return _shape_cache["ring"]


static func _get_steering_wheel_mesh() -> Mesh:
	if not _shape_cache.has("steering_wheel"):
		var t := TorusMesh.new()
		t.inner_radius = 0.195
		t.outer_radius = 0.232
		# High-priority cockpit spec: >= 32 radial ring segments for perfectly smooth grip!
		t.rings = 36
		t.ring_segments = 16
		_shape_cache["steering_wheel"] = t
	return _shape_cache["steering_wheel"]


static func _get_sidewall_disc_mesh(r_in: float, r_out: float, segs: int = 36) -> Mesh:
	var key := "sw_disc_%d_%.2f_%.2f" % [segs, r_in, r_out]
	if _shape_cache.has(key):
		return _shape_cache[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ratio := r_in / maxf(0.01, r_out)
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var p_i0 := Vector3(c0 * r_in, s0 * r_in, 0.0)
		var p_o0 := Vector3(c0 * r_out, s0 * r_out, 0.0)
		var p_o1 := Vector3(c1 * r_out, s1 * r_out, 0.0)
		var p_i1 := Vector3(c1 * r_in, s1 * r_in, 0.0)
		var uv_i0 := Vector2(0.5 + c0 * 0.5 * ratio, 0.5 + s0 * 0.5 * ratio)
		var uv_o0 := Vector2(0.5 + c0 * 0.5, 0.5 + s0 * 0.5)
		var uv_o1 := Vector2(0.5 + c1 * 0.5, 0.5 + s1 * 0.5)
		var uv_i1 := Vector2(0.5 + c1 * 0.5 * ratio, 0.5 + s1 * 0.5 * ratio)
		for vert_uv in [[p_i0, uv_i0], [p_o1, uv_o1], [p_o0, uv_o0], [p_i0, uv_i0], [p_i1, uv_i1], [p_o1, uv_o1]]:
			st.set_normal(Vector3(0.0, 0.0, 1.0))
			st.set_uv(vert_uv[1] as Vector2)
			st.add_vertex(vert_uv[0] as Vector3)
	st.generate_tangents()
	var mesh := st.commit()
	_shape_cache[key] = mesh
	return mesh


static func _get_seat_mesh(cushion: bool) -> Mesh:
	var key := "seat_c" if cushion else "seat_s"
	if _shape_cache.has(key):
		return _shape_cache[key]
	var prof: Array[Vector2] = [
		Vector2(-0.22, -0.03), Vector2(-0.20, 0.0), Vector2(-0.14, 0.012), Vector2(-0.02, 0.006),
		Vector2(0.10, -0.005), Vector2(0.17, 0.01), Vector2(0.20, 0.07), Vector2(0.22, 0.20),
		Vector2(0.24, 0.36), Vector2(0.255, 0.50), Vector2(0.26, 0.60), Vector2(0.245, 0.64),
	]
	var thick := 0.030
	var half_w := 0.225
	var lift := 0.0
	if cushion:
		prof = prof.slice(1, prof.size() - 1)
		thick = 0.032
		half_w = 0.195
		lift = 0.024
	var n := prof.size()
	var top: Array[Vector2] = []
	var bot: Array[Vector2] = []
	for i in range(n):
		var t := (prof[mini(i + 1, n - 1)] - prof[maxi(i - 1, 0)]).normalized()
		var nrm := Vector2(t.y, -t.x)
		if nrm.y < 0.0 and absf(t.x) > 0.5:
			nrm = -nrm
		if t.y > 0.5 and nrm.x > 0.0:
			nrm = -nrm
		var base := prof[i] + nrm * lift
		top.append(base + nrm * thick)
		bot.append(base)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var xs: Array[float] = [-half_w, half_w]
	var rnd := 0.028
	for i in range(n - 1):
		for pair: Array in [[top, true], [bot, false]]:
			var ln: Array[Vector2] = pair[0]
			var a := ln[i]
			var b := ln[i + 1]
			var p00 := Vector3(xs[0] + rnd, a.y, a.x); var p10 := Vector3(xs[1] - rnd, a.y, a.x)
			var p01 := Vector3(xs[0] + rnd, b.y, b.x); var p11 := Vector3(xs[1] - rnd, b.y, b.x)
			if pair[1]:
				_tri(st, p00, p01, p11); _tri(st, p00, p11, p10)
			else:
				_tri(st, p00, p11, p01); _tri(st, p00, p10, p11)
		for sd in range(2):
			var x_out := xs[sd]
			var x_in := xs[sd] + (rnd if sd == 0 else -rnd)
			var ta := top[i]; var tb := top[i + 1]; var ba := bot[i]; var bb := bot[i + 1]
			var mid_a := (ta + ba) * 0.5; var mid_b := (tb + bb) * 0.5
			var q := [
				[Vector3(x_in, ta.y, ta.x), Vector3(x_in, tb.y, tb.x), Vector3(x_out, mid_b.y, mid_b.x), Vector3(x_out, mid_a.y, mid_a.x)],
				[Vector3(x_out, mid_a.y, mid_a.x), Vector3(x_out, mid_b.y, mid_b.x), Vector3(x_in, bb.y, bb.x), Vector3(x_in, ba.y, ba.x)],
			]
			for quad: Array in q:
				if sd == 0:
					_tri(st, quad[0], quad[1], quad[2]); _tri(st, quad[0], quad[2], quad[3])
				else:
					_tri(st, quad[0], quad[2], quad[1]); _tri(st, quad[0], quad[3], quad[2])
	for e_i: int in [0, n - 1]:
		var tt := top[e_i]; var bb2 := bot[e_i]
		var c := [Vector3(xs[0] + rnd, tt.y, tt.x), Vector3(xs[1] - rnd, tt.y, tt.x), Vector3(xs[1] - rnd, bb2.y, bb2.x), Vector3(xs[0] + rnd, bb2.y, bb2.x)]
		if e_i == 0:
			_tri(st, c[0], c[1], c[2]); _tri(st, c[0], c[2], c[3])
		else:
			_tri(st, c[0], c[2], c[1]); _tri(st, c[0], c[3], c[2])
	st.generate_normals()
	st.generate_tangents()
	st.index()
	var mesh := st.commit()
	_shape_cache[key] = mesh
	return mesh


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_uv(Vector2(a.x * 2.0, a.y * 2.0 + a.z)); st.add_vertex(a)
	st.set_uv(Vector2(b.x * 2.0, b.y * 2.0 + b.z)); st.add_vertex(b)
	st.set_uv(Vector2(c.x * 2.0, c.y * 2.0 + c.z)); st.add_vertex(c)
