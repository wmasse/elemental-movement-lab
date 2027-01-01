shader_type spatial;
// A wing (or tail) of flame for the fire ultimate. The mesh is a flat grid that carries only UVs:
// UV.x runs across the fan of feathers (0 = leading feather, 1 = innermost), UV.y runs from the
// shoulder (0) to the feather tips (1). The vertex stage folds / opens the fan; the fragment stage
// cuts it into drawn flame feathers with the fire kit's three nested tones (hot core at the root,
// ember body, magenta plasma along every edge), held on twos like the kit's flames.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float spread = 1.0;      // 0 = folded, 1 = open
uniform float grow = 1.0;        // overall length (unfurl)
uniform float span = 4.0;        // metres, longest feather
uniform float a_lead = 0.9;      // radians above the wing's X axis: leading feather when open
uniform float a_trail = -1.2;    // innermost feather when open
uniform float a_fold = -1.35;    // where every feather points when folded
uniform float inner_len = 0.42;  // length of the innermost feather relative to the longest
uniform float cup = 0.2;         // backward curl of the tips (share of span)
uniform float flap = 0.0;        // radians added to the fan, more toward the tips
uniform float feathers = 9.0;
uniform float base_len = 0.34;   // feathers are fused into one sheet below this share of the length
uniform float erode = 0.0;       // 0..1 burns the wing away
uniform float seed = 0.0;
uniform float speed = 1.0;
uniform float sym = 0.0;         // 1 = longest feather in the middle of the fan (tail)
uniform float streak = 0.0;      // 0 = broad feathers, 1 = thin long tongues (dive)
uniform vec4 core_a : source_color = vec4(1.0, 0.97, 0.80, 1.0);
uniform vec4 core_b : source_color = vec4(1.0, 0.84, 0.30, 1.0);
uniform vec4 body_a : source_color = vec4(1.0, 0.60, 0.10, 1.0);
uniform vec4 body_b : source_color = vec4(0.97, 0.30, 0.09, 1.0);
uniform vec4 plasma_a : source_color = vec4(0.96, 0.17, 0.52, 1.0);
uniform vec4 plasma_b : source_color = vec4(0.52, 0.10, 0.72, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float u = UV.x;
	float v = UV.y;
	float t = TIME * speed + seed * 13.1;
	float open = mix(a_fold, mix(a_lead, a_trail, u), spread);
	// Longest feathers just behind the leading edge, shorter toward the body.
	float lenp = mix(1.0, inner_len, smoothstep(0.1, 1.0, u)) * mix(0.8, 1.0, smoothstep(0.0, 0.12, u));
	lenp = mix(lenp, 1.0 - 0.4 * pow(abs(u - 0.5) * 2.0, 2.0), sym);
	float ang = open + flap * (0.3 + 0.7 * v) + sin(v * 4.0 - t * 5.0 + u * 5.0) * 0.06 * v;
	float r = v * span * lenp * grow;
	float curl = cup * v * v * span * grow + sin(v * 3.0 - t * 4.0 + u * 9.0) * 0.08 * v * span * grow * 0.3;
	VERTEX = vec3(cos(ang) * r, sin(ang) * r, curl);
}

void fragment() {
	float v = UV.y;
	float t = TIME * speed + seed * 13.1;
	float ts = floor(t * 11.0) / 11.0;
	float nf = feathers;
	// Uneven feather widths, and a flame sway that grows toward the tips.
	float uu = UV.x + (vnoise(vec2(UV.x * nf * 1.3 + seed * 7.0, 3.0)) - 0.5) * 0.7 / nf;
	float lob = uu * nf + sin(v * 5.0 - t * 4.0 + UV.x * 6.28) * 0.2 * v * v
			+ (vnoise(vec2(UV.x * nf * 2.0, v * 4.0 - t * 3.0)) - 0.5) * 0.5 * v;
	float id = floor(lob);
	float tri = abs(fract(lob) - 0.5) * 2.0;
	float h = hash(vec2(id + 1.0, seed * 17.0 + 2.0));
	float slow = vnoise(vec2(id * 7.31 + seed * 3.0, ts * 1.5));
	float quick = vnoise(vec2(id * 3.17 + seed, ts * 6.0));
	float tl = mix(0.78, 1.0, h) * mix(0.84, 1.0, slow) - quick * 0.09;
	tl = max(tl, base_len + 0.05);
	float shape = pow(max(1.0 - tri * tri, 0.0), mix(0.7, 1.5, streak));
	float edge = base_len + (tl - base_len) * shape;
	// Round the two outer borders of the fan off.
	edge *= smoothstep(0.0, 0.035, UV.x) * smoothstep(1.0, 0.95, UV.x);
	float d = edge - v;
	// A crescent of flame that tears off each feather tip and runs outward.
	if (d < 0.0) {
		float ph = fract(t * (0.8 + h * 0.5) + h * 5.0);
		float vc = tl + 0.03 + ph * 0.16;
		float sz = 0.045 * (1.0 - ph);
		d = max(d, sz * (1.0 - tri * 2.6) - abs(v - vc + tri * tri * 0.2));
	}
	if (d < 0.0) {
		discard;
	}
	// Burning away: eaten from the tips inward, in drawn holes.
	if (erode > 0.0) {
		float en = vnoise(vec2(UV.x * 9.0 + seed, v * 6.0 - t * 1.5)) * 0.55 + (1.0 - v) * 0.6;
		if (en < erode * 1.2) {
			discard;
		}
	}
	float k = v / max(edge, 0.001) + (quick - 0.5) * 0.1;
	vec3 c = core_a.rgb;
	c = mix(c, core_b.rgb, step(0.2, k));
	c = mix(c, body_a.rgb, step(0.4, k));
	c = mix(c, body_b.rgb, step(0.72, k));
	// The quill: a hot line down the middle of each feather.
	c = mix(c, core_b.rgb, step(tri, 0.13) * step(0.3, k) * step(0.1, d));
	// Every edge is plasma: magenta, then a darker violet line like the outline of a brush stroke.
	c = mix(c, plasma_b.rgb, step(d, 0.085));
	c = mix(c, plasma_a.rgb, step(d, 0.055));
	c = mix(c, vec3(1.0, 0.90, 0.55), step(d, 0.022));
	// stars in the dark part of the wing
	vec2 sc = vec2(UV.x * nf * 2.0, v * 9.0);
	vec2 sf = fract(sc) - 0.5 - (vec2(hash(floor(sc)), hash(floor(sc) + 7.0)) - 0.5) * 0.6;
	float tw = 0.6 + 0.4 * sin(t * 5.0 + hash(floor(sc) + 3.0) * 40.0);
	c = mix(c, vec3(1.0, 0.86, 0.5), step(abs(sf.x) * 0.5 + abs(sf.y) * 1.2, 0.075 * tw) * step(0.55, hash(floor(sc) + 1.0)) * step(0.1, d));
	ALBEDO = c;
	ALPHA = 1.0;
}
