shader_type canvas_item;
render_mode blend_mix;
uniform float pulse = 1.0;
uniform vec4 tint : source_color = vec4(1.0, 0.94, 1.0, 1.0);
void fragment() {
	COLOR = vec4(min(COLOR.rgb * tint.rgb * (0.95 + 0.35 * pulse), vec3(1.0)), clamp(COLOR.a * tint.a * min(pulse, 1.15), 0.0, 1.0));
}
