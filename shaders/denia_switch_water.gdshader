shader_type canvas_item;
render_mode unshaded;

// Waterline splash & bubble-veil shader: chromatic shimmer + vertical liquid caustic sweep
uniform float time_sec = 0.0;
uniform float intensity = 1.25;
uniform float sweep_progress = 0.5;
uniform float rainbow_mix = 0.35;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
    vec2 uv = UV;
    float wave = sin(uv.y * 26.0 - time_sec * 14.0 + uv.x * 12.0) * 0.006;
    vec4 tex = texture(TEXTURE, clamp(vec2(uv.x + wave, uv.y), vec2(0.001), vec2(0.999)));

    // Thin-film iridescent soap-bubble rainbow sheen
    float phase = uv.x * 5.0 - uv.y * 3.2 + time_sec * 2.4 + sweep_progress * 3.14;
    vec3 prism = 0.55 + 0.45 * cos(phase + vec3(0.0, 2.094, 4.188));
    vec3 mixed_rgb = mix(tex.rgb, tex.rgb * (0.72 + 0.65 * prism), rainbow_mix) * tint_color.rgb * intensity;

    COLOR = vec4(mixed_rgb, tex.a * tint_color.a);
}
