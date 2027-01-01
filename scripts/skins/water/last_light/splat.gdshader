shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Last Light": where the anchor bites or the kelp roots: a star of wet cracks filled with sea water.
uniform float seed = 0.0;
uniform float grip = 1.0;
uniform vec3 c_deep : source_color = vec3(0.045, 0.21, 0.27);
uniform vec3 c_mid : source_color = vec3(0.10, 0.50, 0.54);
uniform vec3 c_light : source_color = vec3(0.42, 0.83, 0.76);
uniform vec3 c_foam : source_color = vec3(0.97, 0.97, 0.88);
uniform vec3 c_ink : source_color = vec3(0.025, 0.085, 0.12);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float th = atan(p.y, p.x);
	float spike = pow(0.5 + 0.5 * cos(th * 6.0 + seed + 0.8 * sin(th * 2.0 + seed)), 5.0);
	float R = (0.40 + 0.46 * spike * (0.75 + 0.25 * sin(th * 3.0 + seed * 2.0)) + 0.03 * sin(th * 11.0 + TIME * 2.0)) * grip;
	float aa = fwidth(r) * 1.2 + 0.0005;
	float m = smoothstep(R + aa, R - aa, r);
	float edge = R - r;
	vec3 col = mix(c_mid, c_deep, smoothstep(0.16, 0.20, edge));
	float ring = abs(fract(r * 4.0 + TIME * 1.2) - 0.5);
	col = mix(col, c_light, smoothstep(0.09, 0.05, ring) * smoothstep(0.1, 0.2, r) * 0.7);
	col = mix(col, c_foam, smoothstep(0.085, 0.075, edge));
	col = mix(col, c_ink, smoothstep(0.045 + aa, 0.045, edge));
	ALBEDO = col;
	ALPHA = m * 0.97;
}
