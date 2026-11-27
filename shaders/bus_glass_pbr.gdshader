shader_type spatial;
render_mode blend_mix, diffuse_burley, specular_schlick_ggx;

// Set 5 (Glass_Lights): Automotive Transit Glass with Ceramic Frit Border & Wiper Sweep Mask
uniform vec3 tint_color : source_color = vec3(0.08, 0.15, 0.21);
uniform float base_alpha : hint_range(0.05, 0.95) = 0.34;
uniform float is_windshield : hint_range(0.0, 1.0) = 0.0;
uniform float frit_width : hint_range(0.0, 0.12) = 0.045;

void fragment() {
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.4);
	vec3 sky_refl = vec3(0.60, 0.75, 0.90);

	// Crisp black ceramic frit border + dot-matrix transition around automotive glass edges
	float edge_d = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	float frit_solid = 1.0 - smoothstep(frit_width * 0.45, frit_width * 0.65, edge_d);
	float dot_grid = step(0.45, fract(UV.x * 110.0)) * step(0.45, fract(UV.y * 64.0));
	float frit_dots = (1.0 - smoothstep(frit_width * 0.60, frit_width * 1.15, edge_d)) * dot_grid * 0.65;
	float frit = clamp(frit_solid + frit_dots, 0.0, 1.0);

	// Subtle wiper sweep arc dust mask on front windshield
	float wiper_dust = 0.0;
	if (is_windshield > 0.5) {
		float d_l = length((UV - vec2(0.32, 0.96)) * vec2(1.4, 1.0));
		float d_r = length((UV - vec2(0.68, 0.96)) * vec2(1.4, 1.0));
		float clean_arc = smoothstep(0.64, 0.60, min(d_l, d_r));
		wiper_dust = (1.0 - clean_arc) * 0.14;
	}

	vec3 glass_col = mix(tint_color, sky_refl, fres * 0.66) + vec3(wiper_dust * 0.22);
	ALBEDO = mix(glass_col, vec3(0.118, 0.122, 0.130), frit);
	ALPHA = mix(clamp(base_alpha + fres * 0.38 + wiper_dust * 0.25, 0.10, 0.92), 0.94, frit);
	METALLIC = mix(0.20, 0.05, frit);
	ROUGHNESS = mix(0.045 + wiper_dust * 0.22, 0.42, frit);
	CLEARCOAT = 1.0 - frit * 0.6;
	CLEARCOAT_ROUGHNESS = 0.035;
}
