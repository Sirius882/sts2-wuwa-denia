shader_type canvas_item;
render_mode blend_add;

uniform float progress : hint_range(0.0, 1.0) = 0.5;
uniform float spin_radians : hint_range(-12.56, 12.56) = 1.65;
uniform float intensity : hint_range(0.0, 4.0) = 1.65;
uniform vec4 tint : source_color = vec4(0.96, 0.82, 1.0, 1.0);

void fragment() {
	float a = progress * spin_radians;
	float ca = cos(a);
	float sa = sin(a);
	vec2 centered = UV - vec2(0.5);
	vec2 ruv = vec2(centered.x * ca - centered.y * sa, centered.x * sa + centered.y * ca) + vec2(0.5);
	vec4 tex = texture(TEXTURE, ruv) * COLOR;

	// Clean appear + peak bloom + dissolve fade
	float env = smoothstep(0.0, 0.16, progress) * (1.0 - smoothstep(0.58, 1.0, progress));
	float harmonic = 0.88 + 0.12 * sin(TIME * 8.0 + length(centered) * 14.0);
	vec3 col = tex.rgb * tint.rgb * intensity * harmonic;
	COLOR = vec4(col, tex.a * tint.a * env);
}
