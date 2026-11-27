class_name BusPBRTextures
extends RefCounted

# PC-Grade 6-Set PBR Material Texture Generator (Albedo + OpenGL Normal + ORM + Emissive)
# Implements industry-standard Metallic/Roughness workflow:
#   - Albedo : sRGB strictly clamped [30..240] (0.118..0.941) for physically accurate lighting
#   - Normal : Linear OpenGL (+Y green) smooth height-derived normals
#   - ORM    : Linear channel-packed R=AO, G=Roughness, B=Metallic
#   - Mipmaps generated on all sets for crisp 16x Anisotropic Filtering at grazing angles!

static var _cache: Dictionary = {}


static func _finalize_tex(img: Image, gen_mips: bool = true) -> ImageTexture:
	if gen_mips:
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _height_to_normal(heights: PackedFloat32Array, w: int, h: int, strength: float) -> ImageTexture:
	var n_bytes := PackedByteArray()
	n_bytes.resize(w * h * 3)
	var idx := 0
	for y in range(h):
		var ym := (y - 1 + h) % h
		var yp := (y + 1) % h
		for x in range(w):
			var xm := (x - 1 + w) % w
			var xp := (x + 1) % w
			var dx := (heights[y * w + xp] - heights[y * w + xm]) * strength
			var dy := (heights[yp * w + x] - heights[ym * w + x]) * strength
			var inv_l := 1.0 / sqrt(dx * dx + dy * dy + 1.0)
			# OpenGL tangent-space normal (+X right, +Y up, +Z out)
			var nx := -dx * inv_l
			var ny := -dy * inv_l
			var nz := inv_l
			n_bytes[idx] = clampi(int(round((nx * 0.5 + 0.5) * 255.0)), 0, 255)
			n_bytes[idx + 1] = clampi(int(round((ny * 0.5 + 0.5) * 255.0)), 0, 255)
			n_bytes[idx + 2] = clampi(int(round((nz * 0.5 + 0.5) * 255.0)), 0, 255)
			idx += 3
	var n_img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, n_bytes)
	return _finalize_tex(n_img, true)


# =========================================================================
# SET 1: Body_Main — Exterior Panel Seams, Flush Rivets & Access Hatches
# =========================================================================
static func get_body_panel_maps() -> Dictionary:
	if _cache.has("body_panels"):
		return _cache["body_panels"]
	var w := 512
	var h := 512
	var heights := PackedFloat32Array()
	heights.resize(w * h)
	var orm_bytes := PackedByteArray()
	orm_bytes.resize(w * h * 3)

	var p_idx := 0
	for y in range(h):
		var v := float(y) / float(h)
		for x in range(w):
			var u := float(x) / float(w)
			var ht := 0.5
			var ao := 1.0
			var rough := 0.20
			var met := 0.24

			# Crisp vertical aluminum skin panel seams every 128px + horizontal beltline seam
			var gx := minf(float(x % 128), float(128 - (x % 128)))
			var gy := minf(float(y % 256), float(256 - (y % 256)))
			if gx < 2.2:
				var d := 1.0 - gx / 2.2
				ht -= 0.35 * d
				ao -= 0.44 * d
				rough += 0.35 * d
			if gy < 2.0:
				var d := 1.0 - gy / 2.0
				ht -= 0.28 * d
				ao -= 0.36 * d
				rough += 0.28 * d

			# Flush aircraft-style rivets flanking each vertical panel seam
			if gx >= 5.0 and gx <= 9.0:
				var ry := absf(float(y % 32) - 16.0)
				var rx := absf(gx - 7.0)
				var r2 := rx * rx + ry * ry
				if r2 < 4.8:
					var rd := 1.0 - sqrt(r2) / 2.2
					ht += 0.14 * rd
					ao -= 0.12 * rd
					met = 0.55

			# Subtle brushed/orange-peel metallic paint micro-grain
			var g_hash := fposmod(sin(u * 317.3 + v * 521.7) * 43758.5453, 1.0)
			ht += (g_hash - 0.5) * 0.015
			rough += (g_hash - 0.5) * 0.03

			heights[y * w + x] = ht
			orm_bytes[p_idx] = clampi(int(ao * 255.0), 40, 255)
			orm_bytes[p_idx + 1] = clampi(int(rough * 255.0), 22, 235)
			orm_bytes[p_idx + 2] = clampi(int(met * 255.0), 0, 255)
			p_idx += 3

	var orm_img := Image.create_from_data(w, h, false, Image.FORMAT_RGB8, orm_bytes)
	var res := {
		"normal": _height_to_normal(heights, w, h, 3.2),
		"orm": _finalize_tex(orm_img, true),
	}
	_cache["body_panels"] = res
	return res


# =========================================================================
# SET 3: Interior_Trim — Woven Transit Moquette Fabric (Albedo + Normal + ORM)
# =========================================================================
static func get_seat_fabric_maps(base_col: Color) -> Dictionary:
	var key := "seat_%s" % base_col.to_html(false)
	if _cache.has(key):
		return _cache[key]
	var w := 256
	var h := 256
	var alb := PackedByteArray(); alb.resize(w * h * 3)
	var orm := PackedByteArray(); orm.resize(w * h * 3)
	var heights := PackedFloat32Array(); heights.resize(w * h)

	var c_base := Color(clampf(base_col.r, 0.12, 0.92), clampf(base_col.g, 0.12, 0.92), clampf(base_col.b, 0.12, 0.92))
	var c_acc1 := c_base.lightened(0.28)
	var c_acc2 := Color(0.86, 0.72, 0.24).lerp(c_base, 0.45)

	var pi := 0
	for y in range(h):
		for x in range(w):
			# Fine cross-woven plush moquette weave
			var warp := sin(float(x) * 1.57) * 0.5 + 0.5
			var weft := sin(float(y) * 1.57) * 0.5 + 0.5
			var weave := warp * 0.5 + weft * 0.5
			var ht := 0.42 + weave * 0.28
			var ao := 0.80 + weave * 0.20

			# Classic Seattle King County Metro diagonal transit upholstery flecks
			var col := c_base * (0.86 + weave * 0.20)
			var diag1 := (x + y * 2) % 32
			var diag2 := (x * 2 - y + 512) % 48
			if diag1 < 3 and (y % 16) < 8:
				col = c_acc1
				ht += 0.12
			elif diag2 < 2 and (x % 24) < 10:
				col = c_acc2
				ht += 0.10

			heights[y * w + x] = ht
			alb[pi] = clampi(int(col.r * 255.0), 30, 240)
			alb[pi + 1] = clampi(int(col.g * 255.0), 30, 240)
			alb[pi + 2] = clampi(int(col.b * 255.0), 30, 240)
			orm[pi] = clampi(int(ao * 255.0), 60, 255)
			orm[pi + 1] = 224 # ~0.88 plush matte fabric roughness
			orm[pi + 2] = 0   # 0.0 non-metal
			pi += 3

	var res := {
		"albedo": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, alb), true),
		"normal": _height_to_normal(heights, w, h, 2.8),
		"orm": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, orm), true),
	}
	_cache[key] = res
	return res


# =========================================================================
# SET 4: Wheels_Chassis — Radial Tire Sidewall (With Lettering!) & Commercial Tread
# =========================================================================
static func get_tire_sidewall_maps() -> Dictionary:
	if _cache.has("tire_sidewall"):
		return _cache["tire_sidewall"]
	var sz := 512
	var half := float(sz) * 0.5
	var alb := PackedByteArray(); alb.resize(sz * sz * 3)
	var orm := PackedByteArray(); orm.resize(sz * sz * 3)
	var heights := PackedFloat32Array(); heights.resize(sz * sz)

	var label := "MICHELIN X INCITY  275/70 R22.5  "
	var l_len := label.length()

	var pi := 0
	for y in range(sz):
		var dy := (float(y) - half) / half
		for x in range(sz):
			var dx := (float(x) - half) / half
			var r := sqrt(dx * dx + dy * dy)
			var ang := atan2(dy, dx)
			if ang < 0.0:
				ang += TAU

			# Vulcanized charcoal tire rubber (clamped >= 30 sRGB so it never crushes to pure black!)
			var g_col := 0.145
			var ht := 0.50
			var ao := 0.94
			var rough := 0.88
			var met := 0.0

			# Concentric sidewall scuff ribs & rim bead lip
			if r > 0.58 and r < 0.96:
				var rib1 := exp(-pow((r - 0.65) * 48.0, 2.0))
				var rib2 := exp(-pow((r - 0.89) * 42.0, 2.0))
				ht += (rib1 + rib2) * 0.22
				g_col += (rib1 + rib2) * 0.025
				# Shoulder tread notches near outer edge
				if r > 0.90:
					var notch := sin(ang * 44.0) * 0.5 + 0.5
					ht -= notch * 0.25
					ao -= notch * 0.22

				# Crisp radial sidewall lettering ("MICHELIN X INCITY 275/70 R22.5") at r = 0.72..0.82!
				if r >= 0.72 and r <= 0.82:
					var cw_ang := fposmod(TAU - ang, TAU)
					var char_f := (cw_ang / TAU) * float(l_len * 2)
					var ci := int(floor(char_f)) % l_len
					var local_u := fract_f(char_f)
					var local_v := (0.82 - r) / 0.10
					var ch := label.substr(ci, 1)
					if _sample_5x7_char(ch, local_u, local_v):
						g_col = 0.58 # Crisp subtle raised silver-white commercial tire sidewall markings!
						ht += 0.28
						rough = 0.76
			elif r <= 0.58:
				# Inner bead recess AO shadow
				ao = 0.65
				g_col = 0.12

			heights[y * sz + x] = ht
			var c_byte := clampi(int(g_col * 255.0), 30, 240)
			alb[pi] = c_byte
			alb[pi + 1] = c_byte
			alb[pi + 2] = clampi(c_byte + 3, 30, 240)
			orm[pi] = clampi(int(ao * 255.0), 40, 255)
			orm[pi + 1] = clampi(int(rough * 255.0), 30, 245)
			orm[pi + 2] = clampi(int(met * 255.0), 0, 255)
			pi += 3

	var res := {
		"albedo": _finalize_tex(Image.create_from_data(sz, sz, false, Image.FORMAT_RGB8, alb), true),
		"normal": _height_to_normal(heights, sz, sz, 4.0),
		"orm": _finalize_tex(Image.create_from_data(sz, sz, false, Image.FORMAT_RGB8, orm), true),
	}
	_cache["tire_sidewall"] = res
	return res


static func get_tire_tread_maps() -> Dictionary:
	if _cache.has("tire_tread"):
		return _cache["tire_tread"]
	var w := 256
	var h := 256
	var alb := PackedByteArray(); alb.resize(w * h * 3)
	var orm := PackedByteArray(); orm.resize(w * h * 3)
	var heights := PackedFloat32Array(); heights.resize(w * h)

	var pi := 0
	for y in range(h):
		var v := float(y) / float(h)
		for x in range(w):
			var u := float(x) / float(w)
			# 4 circumferential rain channels + angled commercial sipes
			var zig := sin(v * TAU * 12.0) * 0.018
			var groove := 0.0
			for gx: float in [0.22, 0.41, 0.59, 0.78]:
				var d := absf(u - (gx + zig))
				if d < 0.024:
					groove = maxf(groove, 1.0 - d / 0.024)
			var sipe := absf(fract_f(v * 18.0 + absf(u - 0.5) * 1.4) - 0.5)
			if sipe < 0.06:
				groove = maxf(groove, 0.55)

			var ht := 0.75 - groove * 0.58
			var ao := 1.0 - groove * 0.52
			var g_c := clampi(int((0.155 - groove * 0.035) * 255.0), 30, 240)
			heights[y * w + x] = ht
			alb[pi] = g_c; alb[pi + 1] = g_c; alb[pi + 2] = g_c + 2
			orm[pi] = clampi(int(ao * 255.0), 40, 255)
			orm[pi + 1] = 228 # ~0.89 rubber tread
			orm[pi + 2] = 0
			pi += 3

	var res := {
		"albedo": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, alb), true),
		"normal": _height_to_normal(heights, w, h, 4.5),
		"orm": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, orm), true),
	}
	_cache["tire_tread"] = res
	return res


# =========================================================================
# SET 6: Floor_Tile — Seamless Commercial Anti-Slip Transit Flooring (Albedo+Normal+ORM)
# =========================================================================
static func get_floor_tile_maps() -> Dictionary:
	if _cache.has("floor_tile"):
		return _cache["floor_tile"]
	var w := 256
	var h := 256
	var alb := PackedByteArray(); alb.resize(w * h * 3)
	var orm := PackedByteArray(); orm.resize(w * h * 3)
	var heights := PackedFloat32Array(); heights.resize(w * h)

	var pi := 0
	for y in range(h):
		for x in range(w):
			# Raised circular anti-slip safety studs every 16px + Altro quartz mineral flecks!
			var cx := absf(float(x % 16) - 8.0)
			var cy := absf(float(y % 16) - 8.0)
			var r := sqrt(cx * cx + cy * cy)
			var stud := clampf(1.0 - maxf(0.0, r - 2.6) / 1.8, 0.0, 1.0)
			var h_val := fposmod(sin(float(x) * 12.9898 + float(y) * 78.233) * 43758.5453, 1.0)

			var col := Color(0.24, 0.27, 0.31)
			var rough := 0.80 - stud * 0.14
			if h_val > 0.965:
				col = Color(0.76, 0.80, 0.84) # Bright quartz grit speck
				rough = 0.55
			elif h_val > 0.93:
				col = Color(0.16, 0.34, 0.48) # Metro teal mineral fleck
			elif h_val < 0.06:
				col = Color(0.14, 0.15, 0.17) # Dark rubber fleck
			col = col * (0.94 + stud * 0.10)

			heights[y * w + x] = 0.35 + stud * 0.45 + (h_val - 0.5) * 0.06
			alb[pi] = clampi(int(col.r * 255.0), 30, 240)
			alb[pi + 1] = clampi(int(col.g * 255.0), 30, 240)
			alb[pi + 2] = clampi(int(col.b * 255.0), 30, 240)
			orm[pi] = clampi(int((0.82 + stud * 0.18) * 255.0), 50, 255)
			orm[pi + 1] = clampi(int(rough * 255.0), 40, 240)
			orm[pi + 2] = 0
			pi += 3

	var res := {
		"albedo": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, alb), true),
		"normal": _height_to_normal(heights, w, h, 3.6),
		"orm": _finalize_tex(Image.create_from_data(w, h, false, Image.FORMAT_RGB8, orm), true),
	}
	_cache["floor_tile"] = res
	return res


static func fract_f(v: float) -> float:
	return v - floor(v)


static func _sample_5x7_char(ch: String, u: float, v: float) -> bool:
	var rows: Array = CabTextureGen.FONT_5X7.get(ch, [])
	if rows.is_empty():
		return false
	if u < 0.12 or u > 0.88 or v < 0.10 or v > 0.90:
		return false
	var c_i := clampi(int(((u - 0.12) / 0.76) * 5.0), 0, 4)
	var r_i := clampi(int(((v - 0.10) / 0.80) * 7.0), 0, 6)
	return (rows[r_i] as String).substr(c_i, 1) == "1"
