shader_type spatial;
// The guard of the water ultimate: a thin lens of water held between the arm tips.
// Mostly clear (the player must see through it), with a drawn rim and slow ripples.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float k = 1.0;          // 0..1 how far it has opened
uniform float t = 0.0;
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q);
	float ang = atan(q.y, q.x);
	float edge = 0.86 * k + 0.02 * sin(ang * 6.0 + t * 2.0) + 0.012 * sin(ang * 13.0 - t * 3.1);
	float inside = smoothstep(edge, edge - 0.02, r);
	float rim = smoothstep(0.075, 0.05, abs(r - (edge - 0.05)));
	float rim_ink = smoothstep(0.03, 0.015, abs(r - edge));
	// ripples running outward
	float rip = smoothstep(0.035, 0.0, abs(fract(r * 2.2 - t * 0.6) - 0.5) - 0.46) * inside * smoothstep(0.1, 0.5, r);
	// a broken glossy streak
	float gl = smoothstep(0.03, 0.01, abs(r - 0.6 * edge)) * smoothstep(0.5, 0.9, sin(ang - 2.2)) * inside;
	vec3 col = mix(c_mid, c_light, 0.35 + 0.4 * r);
	col = mix(col, c_light, rim);
	col = mix(col, c_foam, max(rip * 0.8, gl));
	col = mix(col, c_ink, rim_ink);
	float a = inside * (0.1 + 0.16 * r * r);
	a = max(a, rim * 0.75 * inside);
	a = max(a, rip * 0.5);
	a = max(a, gl * 0.8);
	a = max(a, rim_ink * 0.9);
	ALBEDO = col;
	ALPHA = a * smoothstep(0.0, 0.3, k);
}
