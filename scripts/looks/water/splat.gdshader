shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// The tendril's sucker: a lobed splat of water clinging to the surface.
uniform float seed = 0.0;
uniform float grip = 1.0;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.88, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float th = atan(p.y, p.x);
	float R = 0.56 + 0.17 * sin(th * 5.0 + seed) + 0.07 * sin(th * 11.0 + seed * 1.7 + TIME * 2.0)
		+ 0.04 * sin(th * 3.0 - TIME * 1.3);
	R *= grip;
	float aa = fwidth(r) * 1.2 + 0.0005;
	float m = smoothstep(R + aa, R - aa, r);
	vec3 col = c_mid;
	col = mix(col, c_deep, smoothstep(0.30, 0.26, r));
	// suction rings travelling inward
	float ring = abs(fract(r * 4.0 + TIME * 1.6) - 0.5);
	col = mix(col, c_light, smoothstep(0.09, 0.05, ring) * smoothstep(0.1, 0.2, r) * 0.8);
	col = mix(col, c_light, smoothstep(R - 0.15, R - 0.13, r));
	col = mix(col, c_foam, smoothstep(R - 0.085, R - 0.075, r));
	col = mix(col, c_ink, smoothstep(R - 0.05 - aa, R - 0.05, r));
	ALBEDO = col;
	ALPHA = m * 0.96;
}
