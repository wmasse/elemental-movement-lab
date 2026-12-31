shader_type spatial;
// Collect burst: an expanding inked ring and a crown of drawn strokes. Camera-facing quad, t = 0..1.
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_mix;

uniform vec3 color : source_color = vec3(0.3, 0.9, 0.6);
uniform float t = 0.0;
uniform float size = 8.0;
uniform float seed = 0.0;

void vertex() {
	vec3 centre = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 wp = centre + (right * VERTEX.x + up * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q);
	float ang = atan(q.y, q.x);
	float e = 1.0 - pow(1.0 - t, 3.0);
	float fade = 1.0 - smoothstep(0.55, 1.0, t);
	// ring
	float rr = 0.15 + 0.7 * e;
	float w = 0.07 * (1.0 - 0.7 * t);
	float ring = smoothstep(w, w * 0.5, abs(r - rr));
	// strokes: 9 rays, uneven lengths, flying outward
	float k = ang / 6.28318 * 9.0 + seed;
	float cell = floor(k);
	float f = abs(fract(k) - 0.5);
	float h = fract(sin(cell * 91.7 + seed) * 4375.5);
	float r0 = (0.25 + 0.55 * e) * (0.7 + 0.5 * h);
	float len = 0.22 * (1.0 - t) * (0.6 + 0.8 * h);
	float ray = smoothstep(0.1, 0.04, f) * smoothstep(r0 - len, r0 - len + 0.03, r) * smoothstep(r0 + 0.03, r0, r);
	// flash in the middle at the very start
	float flash = smoothstep(0.5, 0.0, r) * (1.0 - smoothstep(0.0, 0.25, t));
	float a = max(max(ring, ray), flash) * fade;
	ALBEDO = mix(color, vec3(1.0), 0.45 * max(ray, flash));
	ALPHA = a;
}
