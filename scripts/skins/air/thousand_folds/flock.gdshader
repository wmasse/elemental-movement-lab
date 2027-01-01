shader_type spatial;
// "Thousand Folds": a flock going round an axis (a MultiMesh of cranes). Letters blow in at the bottom,
// fold themselves on the way and fly out at the top. Worked out from the time: no script.
// INSTANCE_CUSTOM = phase, radius, size, speed.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/crane.gdshaderinc"

uniform float radius = 3.0;
uniform float y0 = -12.0;
uniform float y1 = 12.0;
uniform float turns = 2.2;
uniform float size = 0.85;
uniform float rate = 0.06;
uniform float alpha = 1.0;
uniform float reveal = 1.0;
uniform float near = 4.5;
uniform float view_clear = 0.0;
uniform float steady = 0.0;       // 1: they keep their height and only circle; `folded` folds them all
uniform float folded = 1.0;
uniform float scatter = 0.0;      // 0..1: the flock leaves, outward and up
uniform float clock = 0.0;

varying float v_a;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float t = fract(c.x + clock * rate * c.w);
	float ph = c.x * 91.7;
	float ang = -(ph + t * turns * TAU + 0.18 * sin(clock * 1.3 + ph));
	float h = mix(t, fract(c.x * 2.618), steady);
	float r = radius * c.y * (1.0 + 0.07 * sin(clock * 1.7 + ph * 2.0)) * (1.0 + 2.2 * scatter);
	float y = mix(y0, y1, h) + 0.35 * sin(clock * 1.9 + ph * 3.0) + scatter * 3.0;
	vec3 out_d = vec3(cos(ang), 0.0, sin(ang));
	vec3 fw = normalize(vec3(out_d.z, mix(0.45, 0.06, steady), -out_d.x) + out_d * scatter * 1.5);
	// banked into the turn
	vec3 up = normalize(vec3(0.0, 1.0, 0.0) - out_d * 0.45);
	vec3 rt = normalize(cross(fw, up));
	up = cross(rt, fw);
	float k = mix(smoothstep(0.14, 0.22, t), clamp(folded * 1.5 - 0.5 * c.z, 0.0, 1.0), steady);
	float beat = sin(clock * (7.0 + 3.0 * c.z) / (0.6 + 0.4 * size) + ph);
	vec3 v = crane_at(VERTEX, vec3(UV2, 0.0), COLOR.g, k, 0.28 + 0.62 * beat);
	// while it is still a letter it tumbles
	float w = (1.0 - k) * (clock * 2.6 + ph);
	v = vec3(v.x * cos(w) - v.z * sin(w), v.y, v.x * sin(w) + v.z * cos(w));
	float env = mix(smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.90, 1.0, t)) * step(t, reveal + 0.02), reveal, steady);
	VERTEX = out_d * r + vec3(0.0, y, 0.0) + (rt * v.x + fw * v.y + up * v.z) * size * (0.75 + 0.5 * c.z) * env * (1.0 - 0.6 * scatter);
	v_a = env;
}

void fragment() {
	vec2 sc = (SCREEN_UV - 0.5) * vec2(2.0, 1.7);
	ALBEDO = crane_color(UV, COLOR, fwidth(UV.x) + 0.002);
	ALPHA = clamp(v_a * 3.0, 0.0, 1.0) * alpha * smoothstep(near * 0.4, near, length(VERTEX)) * mix(1.0, smoothstep(0.30, 0.66, length(sc)), view_clear);
}
