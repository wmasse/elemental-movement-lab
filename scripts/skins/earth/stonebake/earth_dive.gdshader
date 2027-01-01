shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// "Stonebake": the slam dive. Ribbons of pastry wind round him to a point, flour streams off behind.
// The shell and its UVs are those of scripts/looks/earth/earth_fx.gd: UV.x runs round it, UV.y from the nose (0) to
// the end of the tail (1).

instance uniform float amount = 1.0;

uniform vec3 ink : source_color = vec3(0.30, 0.14, 0.10);
uniform vec3 flour : source_color = vec3(1.0, 0.975, 0.92);
uniform vec3 gold : source_color = vec3(0.96, 0.70, 0.34);
uniform vec3 crust : source_color = vec3(0.82, 0.47, 0.17);
uniform vec3 deep : source_color = vec3(0.55, 0.25, 0.11);
uniform float nose = 0.2;

float hash(float n) {
	return fract(sin(n * 91.345) * 47453.5453);
}

void fragment() {
	float v = UV.y;
	float a = 0.0;
	vec3 col = crust;
	float end = 0.50;
	if (v < end) {
		float c = fract(UV.x * 3.0 + v * 4.6 - TIME * 2.4);
		float w = mix(0.46, 0.20, smoothstep(0.05, 0.30, v)) * smoothstep(end, end - 0.16, v) + 0.02;
		a = step(c, w) * step(0.02, v);
		float k = c / w;
		col = mix(deep, crust, step(0.26, k));
		col = mix(col, gold, step(0.55, k));
		// layers
		col = mix(col, ink, step(abs(fract(k * 3.0) - 0.5), 0.05) * 0.35);
		col = mix(col, flour, step(0.55, k) * step(0.72, hash(floor((UV.x * 3.0 + v * 20.0) * 3.0))));
		float e = min(c, w - c);
		col = mix(col, ink, step(e, 0.030));
	}
	if (a < 0.5) {
		float k = (v - 0.16) / 0.84;
		float id = floor(UV.x * 13.0);
		float x = abs(fract(UV.x * 13.0) - 0.5) * 2.0;
		float rnd = hash(id);
		float f = fract(k * (0.7 + rnd * 0.6) - TIME * (2.6 + rnd * 2.2) + rnd * 7.0);
		float len = 0.35 + 0.4 * hash(id + 3.0);
		float taper = sin(clamp(f / len, 0.0, 1.0) * 3.14159);
		float width = (0.30 + 0.35 * hash(id + 9.0)) * taper * (1.0 - k * 0.45);
		a = step(f, len) * step(x, width) * step(0.35, rnd) * step(k, 0.97) * step(0.12, k);
		col = mix(flour, gold, step(0.75, hash(id + 5.0)));
		col = mix(col, ink, step(width * 0.84, x) * step(0.3, width) * 0.8);
	}
	a *= step(1.0 - amount, 0.999 - v * 0.6);
	if (a < 0.5) {
		discard;
	}
	ALBEDO = col;
	ROUGHNESS = 0.0;
}
