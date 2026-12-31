shader_type spatial;
// Flat-coloured hoop (torus): shock rings and afterburner mach hoops. `gaps` breaks it into drawn arcs.
render_mode unshaded, cull_back, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform vec4 col : source_color = vec4(1.0, 0.2, 0.6, 1.0);
uniform vec4 col2 : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float alpha = 1.0;
uniform float thin = 0.0;
uniform float gaps = 0.0;
uniform float seed = 0.0;

varying float ang;

float hash1(float x) {
	return fract(sin(x * 91.345) * 47453.5453);
}

void vertex() {
	ang = atan(VERTEX.z, VERTEX.x);
	VERTEX -= NORMAL * thin;
}

void fragment() {
	float s = (ang / TAU + 0.5) * 14.0;
	float i0 = mod(floor(s), 14.0);
	float i1 = mod(i0 + 1.0, 14.0);
	float n = mix(hash1(i0 + seed * 3.7), hash1(i1 + seed * 3.7), smoothstep(0.0, 1.0, fract(s)));
	if (n < gaps) {
		discard;
	}
	ALBEDO = mix(col.rgb, col2.rgb, step(0.72, n));
	// Fade when it sweeps right past the lens.
	ALPHA = alpha * smoothstep(1.2, 4.5, length(VERTEX));
}
