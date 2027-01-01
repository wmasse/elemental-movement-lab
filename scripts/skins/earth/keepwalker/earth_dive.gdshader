shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// "Keepwalker": the slam dive. He comes down as a portcullis: an iron grate with gold points round him,
// streaks of speed above it. The shell and its UVs are those of scripts/looks/earth/earth_fx.gd:
// UV.x runs round it, UV.y from the nose (0) to the end of the tail (1).

instance uniform float amount = 1.0;

uniform vec3 ink : source_color = vec3(0.20, 0.13, 0.20);
uniform vec3 pale : source_color = vec3(1.0, 0.93, 0.74);
uniform vec3 gold : source_color = vec3(0.96, 0.74, 0.26);
uniform vec3 iron : source_color = vec3(0.40, 0.37, 0.50);
uniform vec3 terracotta : source_color = vec3(0.82, 0.42, 0.27);
uniform float nose = 0.2;

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	float v = UV.y;
	float n = 10.0;
	float cid = floor(UV.x * n);
	float cx = abs(fract(UV.x * n) - 0.5) * 2.0;
	float a = 0.0;
	vec3 col = iron;
	float gate = 0.52;
	if (v < gate) {
		// the points come first, then bars, with three rails across
		float tip = smoothstep(0.05, 0.16, v);
		float w = v < 0.16 ? 0.30 * tip + 0.02 : 0.15;
		float bar = step(cx, w) * step(0.05, v);
		float rail = 0.0;
		for (int i = 0; i < 3; i++) {
			rail = max(rail, step(abs(v - 0.22 - 0.115 * float(i)), 0.013));
		}
		a = max(bar, rail);
		col = v < 0.16 ? gold : iron;
		col = mix(col, gold, rail);
		col = mix(col, pale, step(cx, w * 0.32) * bar * (1.0 - rail) * step(v, 0.16));
		float rim = max(bar * step(w - 0.055, cx) * (1.0 - rail), rail * step(0.009, abs(mod(v - 0.22 + 0.0575, 0.115) - 0.0575)));
		col = mix(col, ink, rim);
	} else {
		float k = (v - gate) / (1.0 - gate);
		float id = floor(UV.x * 12.0);
		float x = abs(fract(UV.x * 12.0) - 0.5) * 2.0;
		float rnd = hash(id);
		float f = fract(k * (0.7 + rnd * 0.6) - TIME * (2.6 + rnd * 2.2) + rnd * 7.0);
		float len = 0.35 + 0.4 * hash(id + 3.0);
		float taper = sin(clamp(f / len, 0.0, 1.0) * 3.14159);
		float width = (0.35 + 0.35 * hash(id + 9.0)) * taper * (1.0 - k * 0.5);
		a = step(f, len) * step(x, width) * step(0.35, rnd) * step(k, 0.97);
		col = mix(pale, mix(gold, terracotta, step(0.7, rnd)), step(0.5, hash(id + 5.0)));
		col = mix(col, ink, step(width * 0.84, x) * step(0.3, width));
	}
	a *= step(1.0 - amount, 0.999 - v * 0.6);
	if (a < 0.5) {
		discard;
	}
	ALBEDO = col;
	ROUGHNESS = 0.0;
}
