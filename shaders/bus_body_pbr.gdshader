shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Set 1 (Body_Main): PC-Grade Metallic Clearcoat Bus Paint with Normal + ORM (R=AO, G=Rough, B=Metal)
uniform vec3 base_color : source_color = vec3(0.88, 0.90, 0.92);
uniform float metallic_val : hint_range(0.0, 1.0) = 0.22;
uniform float rough_val : hint_range(0.04, 1.0) = 0.22;
uniform float clearcoat_val : hint_range(0.0, 1.0) = 0.90;
uniform float seam_strength : hint_range(0.0, 1.0) = 0.40;
uniform sampler2D panel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D panel_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float has_panel_maps : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_local;
varying vec3 v_nrm;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_local = VERTEX;
	v_nrm = NORMAL;
}

void fragment() {
	// Physically calibrated sRGB albedo clamp [30..240]
	vec3 col = clamp(base_color, vec3(0.118), vec3(0.941));

	// World-scale tri-planar body UV (~2.4m per panel sheet) for consistent 512 px/m texel density
	float is_roof = smoothstep(0.6, 0.95, abs(v_nrm.y));
	float is_side = smoothstep(0.4, 0.85, abs(v_nrm.x));
	vec2 p_uv = is_roof > 0.5 ? (v_local.xz * 0.42) : (is_side > 0.5 ? (v_local.zy * 0.42) : (v_local.xy * 0.42));

	float flake = vnoise(p_uv * 68.0);
	float grime = vnoise(p_uv * 6.5 + vec2(1.3, 7.1));
	col *= 0.965 + 0.05 * flake;

	float ao_v = 1.0;
	float rough_v = rough_val;
	float met_v = metallic_val;

	if (has_panel_maps > 0.5) {
		vec3 orm = texture(panel_orm, p_uv).rgb;
		ao_v = mix(1.0, orm.r, seam_strength + 0.35);
		rough_v = clamp(mix(rough_val, orm.g, 0.65), 0.08, 0.92);
		met_v = max(metallic_val, orm.b * 0.65);
		NORMAL_MAP = texture(panel_normal, p_uv).rgb;
		NORMAL_MAP_DEPTH = 0.85 * (0.4 + seam_strength);
	}

	// Subtle brushed aluminum sheen on rooftop + lower-rocker urban road grime
	float brush = vnoise(vec2(v_local.x * 48.0, v_local.z * 6.0));
	col = mix(col, col * (0.94 + 0.09 * brush), is_roof);
	float low_mask = smoothstep(0.92, 0.36, v_local.y) * (1.0 - is_roof);
	col = mix(col, col * vec3(0.84, 0.82, 0.79), low_mask * grime * 0.32);

	ALBEDO = col * ao_v;
	AO = ao_v;
	METALLIC = mix(met_v, max(met_v, 0.45), is_roof);
	ROUGHNESS = clamp(rough_v + low_mask * 0.14 - (1.0 - flake) * 0.025, 0.08, 0.92);
	CLEARCOAT = clearcoat_val * (1.0 - low_mask * 0.38) * ao_v;
	CLEARCOAT_ROUGHNESS = 0.07;
}
