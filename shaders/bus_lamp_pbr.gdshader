shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Set 5b (Glass_Lights): Parabolic Chrome Reflector Bowl + Individual LED Matrix Lens
uniform vec3 lamp_color : source_color = vec3(1.0, 0.96, 0.86);
uniform float emit_energy : hint_range(0.0, 6.0) = 2.6;
uniform float led_cols : hint_range(2.0, 12.0) = 5.0;
uniform float led_rows : hint_range(1.0, 6.0) = 2.0;

void fragment() {
	vec2 cell = fract(UV * vec2(led_cols, led_rows)) - 0.5;
	float r = length(cell);
	// Parabolic chrome reflector dish + hot circular LED die at center of each cell
	float led_core = smoothstep(0.26, 0.08, r);
	float halo = smoothstep(0.48, 0.18, r);
	float bowl_rim = smoothstep(0.48, 0.36, r);
	vec3 chrome_bowl = vec3(0.72, 0.76, 0.82) * (0.65 + 0.35 * bowl_rim);
	ALBEDO = mix(chrome_bowl, clamp(lamp_color, vec3(0.12), vec3(0.94)), halo * 0.7);
	METALLIC = 0.82 * (1.0 - led_core * 0.6);
	ROUGHNESS = 0.12;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.04;
	EMISSION = lamp_color * (led_core * 1.45 + halo * 0.42) * emit_energy;
}
