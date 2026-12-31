shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// EARTH slam dive: a meteor-shaped shell around the falling player. The nose under the
// feet is a stack of bold compression arcs; the tail above is drawn speed streaks.
// UV.x runs around the shell, UV.y from the nose tip (0) to the end of the tail (1).

instance uniform float amount = 1.0;

uniform vec3 ink : source_color = vec3(0.24, 0.11, 0.11);
uniform vec3 pale : source_color = vec3(1.0, 0.92, 0.74);
uniform vec3 ochre : source_color = vec3(0.93, 0.66, 0.33);
uniform vec3 terracotta : source_color = vec3(0.80, 0.40, 0.26);
uniform float nose = 0.2;

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	float v = UV.y;
	vec3 col = pale;
	float a = 0.0;
	if (v < nose) {
		// Compression arcs: crisp bands pushed down toward the tip, thicker at the front.
		float k = v / nose;
		float ph = pow(k, 0.7) * 3.0 + TIME * 5.0;
		float f = fract(ph);
		float w = mix(0.62, 0.3, k);
		a = step(f, w);
		float gapx = step(0.12, fract(UV.x * 5.0 + floor(ph) * 0.37));
		a *= mix(1.0, gapx, step(0.35, k));
		col = mix(pale, ochre, step(0.5, fract(floor(ph) * 0.5)));
		col = mix(col, ink, clamp(step(w - 0.06, f) + step(f, 0.05), 0.0, 1.0));
	} else {
		// Speed streaks: tapered strokes sliding up the tail.
		float k = (v - nose) / (1.0 - nose);
		float n = 12.0;
		float cid = floor(UV.x * n);
		float cx = abs(fract(UV.x * n) - 0.5) * 2.0;
		float rnd = hash(cid);
		float f = fract(k * (0.9 + rnd * 0.8) - TIME * (2.6 + rnd * 2.2) + rnd * 7.0);
		float len = 0.35 + 0.4 * hash(cid + 3.0);
		float body = step(f, len);
		float taper = sin(clamp(f / len, 0.0, 1.0) * 3.14159);
		float width = (0.4 + 0.45 * hash(cid + 9.0)) * taper * (1.0 - k * 0.5);
		a = body * step(cx, width) * step(0.3, rnd) * step(k, 0.97);
		col = mix(pale, mix(ochre, terracotta, step(0.75, rnd)), step(0.6, hash(cid + 5.0)));
		col = mix(col, ink, step(width * 0.84, cx) * step(0.3, width));
	}
	a *= step(1.0 - amount, 0.999 - v * 0.6);
	if (a < 0.5) {
		discard;
	}
	ALBEDO = col;
	ROUGHNESS = 0.0;   // the screen-space ink pass skips this: it carries its own lines
}
