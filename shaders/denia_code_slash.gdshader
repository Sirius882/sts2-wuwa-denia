shader_type canvas_item;
render_mode blend_add;

uniform float progress : hint_range(-0.2, 1.5) = 0.65;
uniform float trail_span : hint_range(0.15, 1.5) = 0.72;
uniform float intensity : hint_range(0.0, 4.0) = 1.85;
uniform vec4 tint : source_color = vec4(1.0, 0.82, 0.98, 1.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV) * COLOR;
	vec2 p = UV - vec2(0.40, 0.52);
	float ang = atan(p.y, p.x); // top=-1.4 rad -> bottom=+1.3 rad
	float arc_u = clamp((ang + 1.40) / 2.70, 0.0, 1.0);

	// Sweeping front edge + smooth glowing trail across arc_u in [0..1]
	float lead = 1.0 - smoothstep(progress - 0.08, progress + 0.06, arc_u);
	float tail = smoothstep(progress - trail_span, progress - trail_span * 0.28, arc_u);
	float sweep = clamp(lead * tail, 0.0, 1.0);

	// Extra hot leading tip crest
	float crest = exp(-pow((arc_u - clamp(progress - 0.06, 0.0, 1.0)) / 0.10, 2.0)) * 0.85;
	float alpha_fade = clamp(sweep * 1.15, 0.0, 1.0);
	vec3 col = tex.rgb * tint.rgb * (intensity * (0.75 + crest));
	COLOR = vec4(col, tex.a * tint.a * alpha_fade);
}
