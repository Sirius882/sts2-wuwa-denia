shader_type canvas_item;
render_mode unshaded;

// Procedural liquid void mirror shader: drives swirling abyssal ripples,
// radial vortex twist (during containment breach / bubble eruption),
// and iridescent edge rim glow for both Pink->Dark and Dark->Pink pools.
uniform float time_sec = 0.0;
uniform float vortex_twist = 0.0;     // + for inward black-hole pull, - for gentle outward wave
uniform float wave_amp = 0.012;
uniform float rim_boost = 1.15;
uniform vec4 core_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 rim_tint : source_color = vec4(0.42, 0.88, 1.0, 1.0);

void fragment() {
    vec2 centered = UV - vec2(0.5, 0.5);
    // Elliptical normalization matching horizontal pool aspect (~3.15:1)
    vec2 ell = vec2(centered.x, centered.y * 1.15);
    float r = length(ell);
    float angle = atan(ell.y, ell.x);

    // Swirling vortex + concentric surface wave displacement
    float swirl = vortex_twist * exp(-r * 3.8) * (1.0 - smoothstep(0.32, 0.50, r));
    float s = sin(swirl);
    float c = cos(swirl);
    vec2 rotated = vec2(centered.x * c - centered.y * s, centered.x * s + centered.y * c);

    float ripple = sin(r * 46.0 - time_sec * 11.0 + sin(angle * 4.0 + time_sec * 3.0) * 0.65);
    vec2 dir = r > 0.0001 ? normalize(ell) : vec2(0.0);
    vec2 warped_uv = rotated + vec2(0.5, 0.5) + dir * (ripple * wave_amp * (1.0 - smoothstep(0.30, 0.49, r)));

    vec4 tex = texture(TEXTURE, clamp(warped_uv, vec2(0.002), vec2(0.998)));
    float rim_band = smoothstep(0.24, 0.43, r) * (1.0 - smoothstep(0.43, 0.50, r));
    float caustic = pow(max(0.0, ripple * 0.5 + 0.5), 3.0) * (1.0 - smoothstep(0.25, 0.48, r));

    vec3 col = tex.rgb * core_tint.rgb + rim_tint.rgb * (rim_band * 0.42 + caustic * 0.34) * rim_boost;
    COLOR = vec4(col, tex.a * core_tint.a);
}
