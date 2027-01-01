shader_type spatial;
// One shell of a layered, drawn flame. The mesh is a unit tube along +Z (UV.x = angle, UV.y = along).
// Three shells (plasma, ember body, hot core) are stacked with render priority so they nest like cel layers.
// Tongues are uneven on purpose (big / medium / small, uneven widths) and shed small detached licks.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float power = 1.0;
uniform float len = 2.4;
uniform float radius = 0.28;
uniform float seed = 0.0;
uniform float lobes = 5.0;
uniform float twist = 0.6;
uniform float base_len = 0.4;
uniform float soft = 0.0;
uniform float speed = 1.0;
uniform float wobble = 0.12;
uniform float split = 0.5;
uniform float alpha = 1.0;
uniform float stepped = 1.0;
uniform float licks = 1.0;
uniform vec3 bend = vec3(0.0);
uniform vec4 col_a : source_color = vec4(1.0);
uniform vec4 col_b : source_color = vec4(1.0);

const vec3 RIM_GOLD = vec3(1.0, 0.42, 0.04);
const vec3 RIM_LIGHT = vec3(1.0, 0.86, 0.45);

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

// Value noise that wraps in x with period `per` (seamless round the tube).
float pnoise(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	return mix(mix(hash(vec2(x0, i.y)), hash(vec2(x1, i.y)), f.x),
			mix(hash(vec2(x0, i.y + 1.0)), hash(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void vertex() {
	float a = UV.x * TAU;
	float v = UV.y;
	float t = TIME * speed + seed * 13.1;
	// Pinched at the nozzle, swells, then narrows toward the tail.
	float prof = mix(0.3, 1.0, smoothstep(0.0, 0.2, v)) * mix(1.0, 0.42, smoothstep(0.2, 1.0, v));
	float lick = pnoise(vec2(UV.x * 6.0, v * 3.0 - t * 2.4), 6.0);
	float r = radius * prof * (1.0 + (lick - 0.5) * 0.8 * v);
	float L = len * power;
	vec3 pos = vec3(cos(a) * r, sin(a) * r, v * L);
	// The whole stream snakes (S and C curves travelling down it), more toward the tail.
	vec2 snake = vec2(vnoise(vec2(v * 2.2 - t * 1.7, seed * 5.0)), vnoise(vec2(v * 2.2 - t * 1.7, seed * 5.0 + 31.7))) - 0.5;
	pos.xy += snake * wobble * L * v * v;
	pos += bend * (v * v * L);
	VERTEX = pos;
}

void fragment() {
	float v = UV.y;
	float t = TIME * speed + seed * 13.1;
	// Shape changes are held for a few frames, like effects animation drawn on twos.
	float ts = mix(t, floor(t * 11.0) / 11.0, stepped);
	// Uneven tongue widths.
	float u = UV.x + (pnoise(vec2(UV.x * lobes, seed * 7.0 + 3.0), lobes) - 0.5) * 0.85 / lobes;
	float warp = (pnoise(vec2(UV.x * lobes * 2.0, v * 4.0 - t * 3.2), lobes * 2.0) - 0.5) * 0.7 * v;
	float lob = u * lobes + v * twist + warp + t * 0.12;
	// Tongues sway side to side as they run down the stream (S-curves).
	lob += sin(v * 5.0 - t * 4.0 + UV.x * TAU) * 0.2 * v;
	float id = mod(floor(lob), lobes);
	float tri = abs(fract(lob) - 0.5) * 2.0;
	// Big, medium and small tongues.
	float h = hash(vec2(id + 1.0, seed * 17.0 + 2.0));
	float cls = h < 0.34 ? 0.56 : (h < 0.68 ? 0.78 : 1.0);
	// Each tongue breathes slowly (steady jet) with a quicker small flutter on top (flicker).
	float slow = vnoise(vec2(id * 7.31 + seed * 3.0, ts * 1.5));
	float quick = vnoise(vec2(id * 3.17 + seed, ts * 6.0));
	float tl = cls * mix(0.8, 1.0, slow) - quick * 0.1;
	tl = max(tl, base_len + 0.04);
	// Plump tongue with a rounded tip rather than a needle.
	float edge = base_len + (tl - base_len) * pow(max(1.0 - tri * tri, 0.0), 0.75);
	float d = edge - v;
	// A small crescent that tears off the tip and runs down the stream.
	if (licks > 0.0 && d < 0.0) {
		float ph = fract(t * (0.9 + h * 0.6) + h * 5.0);
		float vc = tl + 0.05 + ph * 0.3;
		float sz = 0.075 * (1.0 - ph) * licks;
		float dd = sz * (1.0 - tri * 2.4) - abs(v - vc + tri * tri * 0.25);
		d = max(d, dd);
	}
	float a = alpha;
	if (soft > 0.0) {
		a *= smoothstep(0.0, soft, d);
		if (a < 0.01) {
			discard;
		}
	} else if (d < 0.0) {
		discard;
	}
	float k = v / max(edge, 0.001);
	vec3 c = mix(col_a.rgb, col_b.rgb, step(split, k + (quick - 0.5) * 0.12));
	// "Totality": wherever a tongue is dark it is edged with light, like the ring round the moon
	float dark = 1.0 - smoothstep(0.10, 0.22, max(c.r, max(c.g, c.b)));
	c = mix(c, RIM_GOLD, dark * step(d, 0.075));
	c = mix(c, RIM_LIGHT, dark * step(d, 0.036));
	ALBEDO = c;
	ALPHA = a;
}
