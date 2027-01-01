shader_type spatial;
// The mark the Phoenix leaves where it lands: a drawn char flower with glowing ember petals and a
// hot rim that cools and fades. The mesh is a disc laid over the ground; UV is the disc (0..1),
// `age` runs 0 (fresh) .. 1 (gone).
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float age = 0.0;
uniform float seed = 0.0;
uniform vec4 char_col : source_color = vec4(0.16, 0.07, 0.12, 1.0);
uniform vec4 col_core : source_color = vec4(1.0, 0.86, 0.36, 1.0);
uniform vec4 col_a : source_color = vec4(1.0, 0.55, 0.12, 1.0);
uniform vec4 col_b : source_color = vec4(0.95, 0.2, 0.55, 1.0);
uniform vec4 col_c : source_color = vec4(0.52, 0.10, 0.72, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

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
	float t = floor(TIME * 10.0) / 10.0;
	float big = pnoise(vec2(ang * 9.0, seed * 3.0), 9.0);
	float fine = pnoise(vec2(ang * 23.0 + 3.0, seed * 5.0 + 9.0), 23.0);
	float petal = abs(fract(ang * 11.0 + big * 1.4) - 0.5) * 2.0;
	// The charred flower: thrown out in the first moments, then it holds.
	float open = smoothstep(0.0, 0.05, age);
	float reach = (0.6 + 0.26 * big + 0.1 * fine) * (1.0 - 0.42 * petal * petal) * mix(0.45, 1.0, open);
	if (d > reach) {
		discard;
	}
	float k = d / max(reach, 0.001);
	// 1 = just landed, 0 = cold.
	float heat = 1.0 - smoothstep(0.0, 0.7, age);
	float flick = pnoise(vec2(ang * 31.0, d * 9.0 + t * 0.9), 31.0);
	// Char: two flat tones, darker in the middle.
	vec3 c = mix(char_col.rgb * 0.72, char_col.rgb, step(0.5 + (fine - 0.5) * 0.25, k));
	float a = 0.78;
	// Ember cracks running out from the centre: thin drawn strokes that go out one by one.
	float lane = ang * 26.0 + big * 2.2;
	float cid = floor(lane);
	float cw = abs(fract(lane) - 0.5);
	float ch = hash(vec2(cid, seed * 11.0 + 1.0));
	float c_len = mix(0.3, 0.95, ch);
	float alive = step(1.0 - heat * 1.15, hash(vec2(cid + 7.0, seed)) * 0.9 + flick * 0.1);
	float crack = step(cw, 0.11 * (1.0 - k / c_len) + 0.015) * step(k, c_len) * step(0.45, ch) * alive;
	// The rim of every petal glows, and a hot heart in the middle shrinks away.
	float rim = step(0.88 + 0.05 * flick, k);
	float heart = step(k, 0.3 * heat + 0.1 * flick * heat);
	float glow = max(max(crack, rim * step(0.04, heat)), heart);
	// Glow colour steps down the fire kit's ramp as it cools: core, ember, plasma, violet.
	float cool = (1.0 - heat) * 1.15 + k * 0.35 + (flick - 0.5) * 0.15 - heart * 0.3;
	vec3 hot = col_core.rgb;
	hot = mix(hot, col_a.rgb, step(0.3, cool));
	hot = mix(hot, col_b.rgb, step(0.6, cool));
	hot = mix(hot, col_c.rgb, step(0.95, cool));
	c = mix(c, hot, glow);
	a = mix(a, 0.96, glow);
	// The first instant: the whole flower is white-hot.
	float first = 1.0 - smoothstep(0.0, 0.035, age);
	c = mix(c, mix(col_a.rgb, col_core.rgb, step(k, 0.6)), first);
	float fade = 1.0 - smoothstep(0.7, 1.0, age);
	ALBEDO = c;
	ALPHA = a * fade;
}
