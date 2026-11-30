shader_type canvas_item;
render_mode blend_mix;

uniform float flow_speed = 2.2;
uniform float glow_strength = 0.42;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));

	// Apply flowing cosmic gradient glow strictly to the lower big wavy curls (UV.y > 0.34),
	// preserving dark ink outlines and upper hair crispness.
	float curl_zone = smoothstep(0.32, 0.58, UV.y);
	float cool_mask = smoothstep(0.02, 0.14, tex.b - tex.r * 0.72) * smoothstep(0.18, 0.42, lum) * (1.0 - smoothstep(0.88, 0.99, lum));

	float w1 = 0.5 + 0.5 * sin(UV.y * 10.5 - TIME * flow_speed + UV.x * 3.2);
	float w2 = 0.5 + 0.5 * sin(UV.y * 17.0 - TIME * (flow_speed * 1.45) - UV.x * 2.4);
	float pulse = pow(w1, 2.2) * 0.68 + pow(w2, 3.0) * 0.32;

	vec3 cyan_glow = vec3(0.24, 0.88, 1.0);
	vec3 violet_glow = vec3(0.68, 0.36, 1.0);
	vec3 flow_col = mix(violet_glow, cyan_glow, 0.5 + 0.5 * sin(UV.y * 6.0 - TIME * 1.3));

	float mask = curl_zone * cool_mask * pulse * glow_strength;
	COLOR = vec4(min(COLOR.rgb + flow_col * mask * (0.55 + 0.65 * lum), vec3(1.0)), COLOR.a);
}
