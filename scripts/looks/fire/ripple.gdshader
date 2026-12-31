shader_type spatial;
// Scorch flower on the ground under a hover: drawn flame petals licking outward from below the feet,
// with a thin shock ring rolling out past them. Three flat tones, hot in the middle.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float amount = 0.0;
uniform vec4 col_core : source_color = vec4(1.0, 0.86, 0.36, 1.0);
uniform vec4 col_a : source_color = vec4(1.0, 0.55, 0.12, 1.0);
uniform vec4 col_b : source_color = vec4(0.95, 0.2, 0.55, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// Value noise, periodic in x.
float pnoise(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	return mix(mix(hash(vec2(x0, i.y)), hash(vec2(x1, i.y)), f.x),
			mix(hash(vec2(x0, i.y + 1.0)), hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float d = length(q);
	float ang = atan(q.y, q.x) / TAU + 0.5;
	float t = floor(TIME * 12.0) / 12.0;   // held on twos, like the flames
	// Petal reach: a few big tongues with smaller ones between, each breathing on its own.
	float big = pnoise(vec2(ang * 7.0, t * 1.4), 7.0);
	float fine = pnoise(vec2(ang * 19.0 + 3.0, t * 2.6 + 9.0), 19.0);
	float petal = abs(fract(ang * 6.0 + big * 1.3) - 0.5) * 2.0;
	float reach = (0.36 + 0.42 * big + 0.16 * fine) * (1.0 - 0.45 * petal * petal) * amount;
	float hole = 0.07;
	float body = step(hole, d) * step(d, reach);
	// A thin ring rolling out, broken into arcs.
	float ph = fract(TIME * 0.9);
	float rr = mix(0.3, 0.95, ph);
	float ring = step(abs(d - rr), 0.012 + 0.012 * (1.0 - ph)) * step(0.35, fine + big * 0.4) * (1.0 - ph) * amount;
	float a = max(body, ring);
	if (a < 0.02) {
		discard;
	}
	float k = d / max(reach, 0.001);
	vec3 c = col_core.rgb;
	c = mix(c, col_a.rgb, step(0.42, k + (fine - 0.5) * 0.2));
	c = mix(c, col_b.rgb, step(0.78, k + (fine - 0.5) * 0.2));
	c = mix(col_b.rgb, c, body);
	ALBEDO = c;
	ALPHA = mix(0.75 * ring, 0.85, body);
}
