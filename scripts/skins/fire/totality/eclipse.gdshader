shader_type spatial;
// "Totality": the eclipse. A black disc, the ring of light round it, and a corona of drawn flames.
// A quad that faces the camera (face = 1) or lies where it is put (face = 0: the ring of the blast,
// with nothing but ground inside). `disc` = radius of the moon in quad units (the quad is -1..1).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float face = 1.0;
uniform float disc = 0.5;
uniform float reach = 1.0;        // length of the corona, 1 = to the edge of the quad
uniform float inside = 1.0;       // how solid the moon is
uniform float strength = 1.0;
uniform float erode = 0.0;
uniform float bead = 0.0;         // the diamond ring
uniform float turn = 0.0;
uniform float tongues = 15.0;
uniform float seed = 0.0;
uniform float near = 4.0;         // m from the lens where it begins to thin out
uniform vec4 night : source_color = vec4(0.055, 0.045, 0.085, 1.0);
uniform vec4 light : source_color = vec4(1.0, 0.95, 0.74, 1.0);
uniform vec4 gold : source_color = vec4(1.0, 0.76, 0.22, 1.0);
uniform vec4 flame : source_color = vec4(1.0, 0.47, 0.07, 1.0);
uniform vec4 deep : source_color = vec4(0.72, 0.13, 0.12, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float pn(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	return mix(mix(hash(vec2(x0, i.y)), hash(vec2(x1, i.y)), f.x), mix(hash(vec2(x0, i.y + 1.0)), hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void vertex() {
	if (face > 0.5) {
		float s = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
	}
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q);
	float a01 = atan(q.y, q.x) / TAU + 0.5;
	float ts = floor(TIME * 12.0) / 12.0;
	float w = fwidth(r) + 0.004;
	float out_r = (r - disc) / max((1.0 - disc) * reach, 0.01);      // 0 at the ring .. 1 at the longest tip
	// tongues: uneven, leaning, breathing; held for a few frames like the rest of the fire
	float sway = sin(out_r * 4.0 - ts * 5.0 + a01 * 31.4) * 0.16 * out_r;
	float lob = fract(a01 + turn) * tongues + sway + (pn(vec2(a01 * 24.0, r * 5.0 - ts * 2.2), 24.0) - 0.5) * 0.5 * out_r;
	float id = mod(floor(lob), tongues);
	float tri = abs(fract(lob) - 0.5) * 2.0;
	float h = hash(vec2(id + 1.0, seed * 7.0 + 2.0));
	float len = (h < 0.35 ? 0.52 : (h < 0.7 ? 0.76 : 1.0)) * mix(0.82, 1.0, pn(vec2(id * 3.1, ts * 2.5 + seed), 97.0));
	float edge = 0.10 + (len - 0.10) * pow(max(1.0 - tri * tri, 0.0), 1.25);
	float d = edge - out_r;
	float n = pn(vec2(a01 * 18.0, r * 7.0 + seed), 18.0);
	vec3 col = flame.rgb;
	float alpha = step(0.0, d);
	col = mix(col, deep.rgb, step(d, 0.055));
	col = mix(col, gold.rgb, step(out_r, edge * 0.52));
	col = mix(col, light.rgb, step(out_r, edge * 0.22));
	// the ring of light, and the moon
	float ring = 1.0 - smoothstep(disc + 0.022, disc + 0.022 + w, r);
	col = mix(col, light.rgb, ring);
	alpha = max(alpha, ring);
	float moon = 1.0 - smoothstep(disc - 0.022, disc - 0.022 + w, r);
	// seas and craters: round patches, each with a lit edge
	vec2 mq = q / disc;
	float crater = 0.0;
	crater = max(crater, step(length((mq - vec2(-0.30, 0.34)) * vec2(1.0, 1.15)), 0.27));
	crater = max(crater, step(length(mq - vec2(0.06, 0.16)), 0.17));
	crater = max(crater, step(length(mq - vec2(0.38, -0.36)), 0.14));
	crater = max(crater, step(length(mq - vec2(-0.44, -0.30)), 0.085));
	crater = max(crater, step(length(mq - vec2(-0.08, -0.56)), 0.11));
	crater = max(crater, step(length(mq - vec2(0.52, 0.22)), 0.07));
	col = mix(col, mix(night.rgb, night.rgb * 1.7 + 0.012, crater), moon);
	col = mix(col, gold.rgb * 0.8, moon * (1.0 - smoothstep(0.010, 0.010 + w, abs(r - disc + 0.055))) * 0.5);
	alpha = mix(alpha, inside, moon);
	// the last bead of sun
	vec2 b = q - vec2(0.72, 0.69) * disc * 1.02;
	float star = abs(b.x * b.y) * 260.0 + length(b) * 5.5;
	float bd = step(star, bead) * bead;
	col = mix(col, vec3(1.0, 0.99, 0.92), min(bd, 1.0));
	alpha = max(alpha, min(bd, 1.0));
	if (alpha < 0.01 || (erode > 0.0 && n < erode * 1.05)) {
		discard;
	}
	col = mix(col, light.rgb, step(n, erode + 0.05) * step(0.01, erode) * (1.0 - moon * (1.0 - inside)));
	ALBEDO = col;
	// never in the wearer's face: it opens as it sweeps past the lens
	ALPHA = alpha * strength * smoothstep(near * 0.45, near, length(VERTEX));
}
