// "Thousand Folds": what every sheet of paper in this skin is printed with. Shared by its effects.
uniform vec4 paper : source_color = vec4(1.0, 0.985, 0.95, 1.0);
uniform vec4 fold_c : source_color = vec4(0.76, 0.78, 0.95, 1.0);     // the side of a crease in the shade
uniform vec4 verm : source_color = vec4(0.91, 0.25, 0.16, 1.0);
uniform vec4 indigo : source_color = vec4(0.20, 0.27, 0.66, 1.0);
uniform vec4 ink : source_color = vec4(0.10, 0.12, 0.34, 1.0);
uniform vec4 written : source_color = vec4(0.47, 0.52, 0.80, 1.0);

float rnd(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// airmail stripes along `t` (in stripes), leaning with `s`
vec3 stripes(float t, float s, vec3 ground) {
	float k = fract((t + s) * 0.25) * 4.0;
	vec3 c = k < 1.0 ? verm.rgb : (k >= 2.0 && k < 3.0 ? indigo.rgb : ground);
	return c;
}

// handwriting: 1 where there is ink. uv in letters' widths and lines
float script_at(vec2 uv) {
	vec2 id = floor(uv);
	vec2 q = fract(uv);
	float gap = step(0.14, rnd(vec2(floor(uv.x * 0.5), id.y) + 3.7));
	float wave = 0.5 + 0.16 * sin(uv.x * 6.283 * (1.0 + 0.5 * rnd(vec2(id.y, 9.0)))) * (0.6 + 0.8 * rnd(id));
	return gap * (1.0 - smoothstep(0.10, 0.17, abs(q.y - wave)));
}

// a square letter, uv 0..1: striped edge, writing, ink outline. w = one pixel in uv
vec3 letter(vec2 uv, vec3 ground, float w) {
	vec2 e = min(uv, 1.0 - uv);
	float d = min(e.x, e.y);
	float along = e.x < e.y ? uv.y : uv.x;
	vec3 c = ground;
	if (w < 0.05) {
		vec2 t = (uv - vec2(0.18, 0.24)) * vec2(24.0, 13.0);
		float body = step(0.18, uv.x) * step(uv.x, 0.80) * step(0.24, uv.y) * step(uv.y, 0.78);
		c = mix(c, written.rgb, script_at(t) * body * (1.0 - smoothstep(0.02, 0.05, w)));
	}
	c = d < 0.095 ? stripes(along * 16.0, d * 10.0, ground) : c;
	c = mix(ink.rgb, c, smoothstep(0.018 - w, 0.018 + w, d));
	return c;
}
