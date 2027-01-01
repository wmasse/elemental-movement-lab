// The moon of "Spring Tide", drawn the same way everywhere. nv = the normal as the eye sees it (view
// space: x right, y up, z to the eye), no = the normal of the globe itself (the seas turn with it),
// phase = 0 new .. 1 full; the lit side is on the right, leaning a little like the crescent he wears.
vec3 moon_paint(vec3 nv, vec3 no, float phase, vec3 c_lit, vec3 c_sea, vec3 c_night, vec3 c_rim) {
	float ca = 0.906;
	float sa = 0.423;
	vec2 q = vec2(nv.x * ca + nv.y * sa, nv.y * ca - nv.x * sa);
	float edge = cos(3.14159 * clamp(phase, 0.0, 1.0)) * sqrt(max(1.0 - q.y * q.y, 0.0));
	float lit = smoothstep(edge - 0.03, edge + 0.03, q.x) * step(0.015, phase);
	// the seas: broad, ragged, run together on one face; then a few small craters with a lit lip
	vec3 w = no + 0.13 * sin(no.yzx * 7.0 + 1.3) + 0.06 * sin(no.zxy * 17.0);
	float f = 0.0;
	f = max(f, 0.52 - length(w - vec3(-0.35, 0.45, 0.75)));
	f = max(f, 0.40 - length(w - vec3(0.28, 0.48, 0.80)));
	f = max(f, 0.34 - length(w - vec3(0.52, 0.02, 0.84)));
	f = max(f, 0.46 - length(w - vec3(-0.66, -0.12, 0.68)));
	f = max(f, 0.30 - length(w - vec3(0.10, -0.52, 0.85)));
	f = max(f, 0.50 - length(w - vec3(0.45, 0.35, -0.80)));
	f = max(f, 0.38 - length(w - vec3(-0.25, 0.00, -0.95)));
	f = max(f, 0.40 - length(w - vec3(0.95, -0.25, -0.10)));
	float sea = smoothstep(0.0, 0.03, f) * 0.62 + smoothstep(0.14, 0.17, f) * 0.25;
	float pits = 0.0;
	float lips = 0.0;
	vec4 cr[6] = { vec4(0.24, -0.72, 0.65, 0.10), vec4(-0.30, -0.66, 0.69, 0.075), vec4(0.74, -0.38, 0.55, 0.085), vec4(0.0, 0.86, 0.5, 0.07), vec4(-0.5, -0.6, -0.62, 0.11), vec4(0.1, 0.62, -0.78, 0.09) };
	for (int i = 0; i < 6; i++) {
		float d = length(no - normalize(cr[i].xyz)) / cr[i].w;
		pits = max(pits, smoothstep(1.0, 0.85, d));
		lips = max(lips, smoothstep(1.45, 1.30, d));
	}
	sea = max(sea * (1.0 - lips), pits * 0.8);
	vec3 day = mix(c_lit, c_sea, sea);
	day = mix(day, c_sea, smoothstep(0.46, 0.40, nv.z) * 0.45);          // the limb turns away
	vec3 dark = mix(c_night, c_sea, 0.10 + 0.14 * sea);
	vec3 col = mix(dark, day, lit);
	// earthshine: the dark side always keeps a bright edge
	col = mix(col, c_rim, (1.0 - lit) * smoothstep(0.42, 0.34, nv.z));
	return col;
}
