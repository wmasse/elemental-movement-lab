shader_type spatial;
// "Shadow Play": the wing of the big firebird puppet, two rows of pierced feathers riveted to an arm.
// Same mesh and the same uniforms as the normal wing (looks/ult_fire/wing.gdshader): UV.x runs across
// the fan, UV.y from the shoulder to the tips.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform float spread = 1.0;
uniform float grow = 1.0;
uniform float span = 4.0;
uniform float a_lead = 0.9;
uniform float a_trail = -1.2;
uniform float a_fold = -1.35;
uniform float inner_len = 0.42;
uniform float cup = 0.2;
uniform float flap = 0.0;
uniform float feathers = 9.0;
uniform float base_len = 0.34;
uniform float erode = 0.0;
uniform float seed = 0.0;
uniform float speed = 1.0;
uniform float sym = 0.0;
uniform float streak = 0.0;
uniform vec4 core_a : source_color = vec4(1.0);
uniform vec4 core_b : source_color = vec4(1.0);
uniform vec4 body_a : source_color = vec4(1.0);
uniform vec4 body_b : source_color = vec4(1.0);
uniform vec4 plasma_a : source_color = vec4(1.0);
uniform vec4 plasma_b : source_color = vec4(1.0);

varying float metres;

void vertex() {
	float u = UV.x;
	float v = UV.y;
	float t = TIME * speed + seed * 13.1;
	float n = sym > 0.5 ? 3.0 : 6.0;
	// every feather is one stiff plate: it only turns at its rivet, a little late after its neighbour
	float id = min(floor(u * n), n - 1.0);
	float open = mix(a_fold, mix(a_lead, a_trail, u), spread);
	float lenp = mix(1.0, inner_len, smoothstep(0.1, 1.0, u)) * mix(0.86, 1.0, smoothstep(0.0, 0.12, u));
	lenp = mix(lenp, 1.0 - 0.25 * pow(abs(u - 0.5) * 2.0, 2.0), sym);
	float ang = open + flap * (0.3 + 0.7 * v) + sin(floor(t * 8.0) / 8.0 * 5.0 - id * 0.9) * 0.035 * v;
	float r = v * span * lenp * grow;
	float curl = cup * v * v * span * grow;
	VERTEX = vec3(cos(ang) * r, sin(ang) * r, curl);
	metres = r;
}

// One row of feathers. Gives back colour and cover.
vec4 row(vec2 uv, float n, float shift, float reach, float wide, float flip_col, float holes_from) {
	float x = uv.x * n + shift;
	float id = floor(x);
	if (id < 0.0 || id > n - 1.0 + 0.001) {
		return vec4(0.0);
	}
	float h = hash1(id + seed * 3.0);
	float len_k = reach * mix(0.90, 1.0, h);
	vec2 p = vec2((fract(x) - 0.5) * wide, uv.y / len_k * 2.0 - 1.0);
	vec3 d = cut(2.0, p);
	float a = inside(d.x);
	if (a < 0.01) {
		return vec4(0.0);
	}
	float odd = mod(id + flip_col, 2.0);
	vec3 base = mix(plasma_a.rgb, plasma_b.rgb, odd);
	vec3 top = mix(body_a.rgb, plasma_a.rgb, odd);
	vec3 c = mix(body_b.rgb, base, inside(d.x + 0.020));
	c = mix(c, top, inside(d.z));
	// near the shoulder a feather is narrow: no holes there, they would only be scratches
	d.y = max(d.y, (holes_from - p.y) * 0.2);
	c = mix(c, plasma_b.rgb * 0.35, inside(d.y - 0.016));
	c = mix(c, mix(core_b.rgb, core_a.rgb, step(0.0, p.y)), inside(d.y));
	return vec4(c, a);
}

void fragment() {
	float v = UV.y;
	float n = sym > 0.5 ? 3.0 : 6.0;
	// the long feathers, the ones between them behind, the short covering row in front
	vec4 back = row(vec2(UV.x, v), n, 0.5, 0.90, 0.92, 1.0, 0.1);
	vec4 front = row(vec2(UV.x, v), n, 0.0, 1.0, 0.80, 0.0, -0.25);
	vec4 o = mix(back, front, front.a);
	o.a = max(back.a, front.a);
	if (sym < 0.5) {
		vec4 cover = row(vec2(UV.x, v), n - 1.0, 0.0, 0.50, 0.66, 1.0, -0.3);
		o.rgb = mix(o.rgb, cover.rgb, cover.a);
		o.a = max(o.a, cover.a);
		// the arm: a plate along the front edge with a rivet on every feather
		float arm = max(UV.x - 0.030 - 0.05 * (1.0 - v), v - 0.80);
		float in_arm = inside(arm * 0.6);
		o.rgb = mix(o.rgb, mix(plasma_b.rgb * 0.5, body_a.rgb, inside(arm * 0.6 + 0.006)), in_arm);
		float s = fract(v * 11.0) - 0.5;
		float eye = abs(s) * 2.0 + abs(UV.x - 0.022 - 0.022 * (1.0 - v)) / 0.016 - 1.0;
		o.rgb = mix(o.rgb, core_a.rgb, step(eye, 0.0) * in_arm);
		o.a = max(o.a, in_arm);
	}
	if (o.a < 0.01) {
		discard;
	}
	if (erode > 0.0) {
		// it burns away from the tips, feather by feather, with a hot edge
		float en = noise2(vec2(UV.x * 11.0 + seed, v * 6.0)) * 0.5 + (1.0 - v) * 0.55;
		float left = en - erode * 1.1;
		if (left < 0.0) {
			discard;
		}
		o.rgb = mix(o.rgb, core_a.rgb, step(left, 0.05));
	}
	ALBEDO = o.rgb;
	ALPHA = o.a * smoothstep(1.2, 3.0, length(VERTEX));
}
