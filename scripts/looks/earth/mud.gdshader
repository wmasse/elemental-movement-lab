shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// Wet ground as a wash of dark umber laid over whatever earth is there: a soft-edged stain, a
// darker slick inside it, thin drawn sky glints that slide with the view, a few pebbles of mud.
// It dries from the outside in and in patches, cracking as it goes.
uniform float grow = 1.0;
uniform float dry = 0.0;
uniform float seed = 0.0;
uniform vec3 c_stain : source_color = vec3(0.42, 0.27, 0.20);
uniform vec3 c_slick : source_color = vec3(0.27, 0.165, 0.14);
uniform vec3 c_sky : source_color = vec3(0.66, 0.70, 0.80);
uniform vec3 c_ink : source_color = vec3(0.16, 0.085, 0.10);
varying vec3 v_view_w;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_view_w = normalize(CAMERA_POSITION_WORLD - wp);
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.4;          // 1.0 = the puddle's radius; the patch goes out to about 1.2
	float r = length(p);
	float th = atan(p.y, p.x);
	float full = 1.2 + 0.05 * sin(3.0 * th + seed * 1.3) + 0.035 * sin(7.0 * th + seed);
	float R = full * grow;
	float n = noise(p * 2.6 + seed) * 0.6 + noise(p * 6.5 - seed) * 0.4;
	float edge = R - r - 0.06 * noise(p * 9.0 + seed);
	// how wet this spot still is
	float w = clamp(edge * 2.2, 0.0, 1.0) * 0.5 + 0.5 + (n - 0.5) * 0.7 - dry * 1.55;
	float stain = smoothstep(0.0, 0.05, edge) * smoothstep(0.0, 0.10, w);
	float slick = smoothstep(0.12, 0.16, edge) * smoothstep(0.34, 0.38, w);
	vec3 col = mix(c_stain, c_slick, slick);
	// glints
	vec2 q = p * vec2(1.6, 2.6) + v_view_w.xz * 1.5 + seed;
	float sh = noise(q) * 0.7 + noise(q * 2.3) * 0.3;
	float grazing = 1.0 - clamp(v_view_w.y, 0.0, 1.0);
	float thr = mix(0.72, 0.60, grazing);
	col = mix(col, c_sky, smoothstep(thr, thr + 0.02, sh) * slick * 0.75);
	// drawn strokes: rim of the slick, and cracks once it dries
	float line = smoothstep(0.30, 0.33, w) * smoothstep(0.38, 0.35, w) * step(0.12, edge);
	col = mix(col, c_ink, line * 0.5);
	vec2 cell = p * 5.0 + seed;
	float ck = abs(noise(cell) - 0.5);
	col = mix(col, c_ink, smoothstep(0.035, 0.015, ck) * smoothstep(0.25, 0.6, dry) * 0.6);
	ALBEDO = col;
	ALPHA = stain * mix(0.62, 0.86, slick) * (1.0 - smoothstep(0.85, 1.0, dry));
}
