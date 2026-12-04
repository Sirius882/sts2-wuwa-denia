shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D fire_mask : filter_linear_mipmap;
uniform vec4 fire_tint : source_color = vec4(1.0, 0.58, 0.24, 1.0);
uniform vec4 ambient_tint : source_color = vec4(1.0, 0.96, 0.96, 1.0);
uniform float fire_intensity : hint_range(0.0, 2.0) = 0.72;
uniform float light_on : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	float m = texture(fire_mask, UV).r;
	float flicker = 0.86 + 0.14 * sin(TIME * 7.1 + UV.y * 2.2) * cos(TIME * 4.5 + UV.x * 1.8);

	// Smoothly dim to cool moonlit twilight when campfire extinguishes (_tracks/light_off)
	vec3 cool_dim = vec3(0.45, 0.47, 0.58);
	vec3 lit_ambient = ambient_tint.rgb;
	vec3 base_col = tex.rgb * mix(cool_dim, lit_ambient, clamp(light_on, 0.0, 1.0));

	// Warm campfire rim bounce added smoothly over campfire-facing edges
	vec3 rim_glow = fire_tint.rgb * (m * fire_intensity * flicker * clamp(light_on, 0.0, 1.0));
	// Soft screen-like lift preserving dark linework crispness
	vec3 final_rgb = base_col + rim_glow * (0.62 + 0.38 * (1.0 - tex.rgb));
	COLOR = vec4(final_rgb, tex.a);
}
