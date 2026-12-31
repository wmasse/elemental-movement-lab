shader_type spatial;
// Heat ripple on the ground under a hover: drawn rings rolling outward.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float amount = 0.0;
uniform vec4 col_a : source_color = vec4(1.0, 0.6, 0.15, 1.0);
uniform vec4 col_b : source_color = vec4(0.95, 0.2, 0.55, 1.0);

float hash1(float x) {
	return fract(sin(x * 91.345) * 47453.5453);
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float d = length(q);
	float s = (atan(q.y, q.x) / TAU + 0.5) * 18.0;
	float i0 = mod(floor(s), 18.0);
	float wav = mix(hash1(i0), hash1(mod(i0 + 1.0, 18.0)), smoothstep(0.0, 1.0, fract(s)));
	float ph = fract(d * 2.6 - TIME * 1.5 + wav * 0.12);
	float band = step(0.74, ph) * step(0.12, d);
	float fade = 1.0 - smoothstep(0.45, 1.0, d);
	float glow = (1.0 - smoothstep(0.0, 0.5, d)) * 0.35;
	float a = (band * fade * step(0.22, wav + fade * 0.5) + glow) * amount;
	if (a < 0.02) {
		discard;
	}
	ALBEDO = mix(col_a.rgb, col_b.rgb, step(0.5, d));
	ALPHA = a * 0.8;
}
