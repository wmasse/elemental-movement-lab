shader_type spatial;
// "Moth Hour": small moths climbing a spiral round an axis (a MultiMesh of the ghost's shape). Everything
// is worked out here from the time, so they cost no script. INSTANCE_CUSTOM = phase, radius, size, speed.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/moth_hour/wing.gdshaderinc"

uniform float radius = 3.0;
uniform float y0 = -12.0;
uniform float y1 = 12.0;
uniform float turns = 2.2;
uniform float size = 0.85;
uniform float alpha = 1.0;
uniform float reveal = 1.0;
uniform float near = 4.5;
uniform float view_clear = 0.0;

varying float v_a;

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float t = fract(c.x + TIME * 0.06 * c.w);
	float ph = c.x * 91.7;
	float ang = ph + t * turns * TAU + sin(TIME * 1.3 + ph) * 0.25;
	float r = radius * c.y * (1.0 + 0.10 * sin(TIME * 1.9 + ph * 2.0));
	float y = mix(y0, y1, t) + 0.45 * sin(TIME * 2.3 + ph * 3.0);
	vec3 out_d = vec3(cos(ang), 0.0, sin(ang));
	vec3 fw = normalize(vec3(-out_d.z, 0.85, out_d.x));
	vec3 rt = normalize(mix(out_d, -out_d, 0.0) + vec3(0.0, 0.25, 0.0));
	vec3 up = normalize(cross(rt, fw));
	rt = cross(fw, up);
	float beat = sin(TIME * (13.0 + 5.0 * c.z) + ph);
	float a = 0.35 + 0.85 * beat;
	vec3 v = VERTEX;
	v = vec3(v.x * cos(a), v.y, abs(v.x) * sin(a));
	float env = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.88, 1.0, t)) * step(t, reveal + 0.02);
	VERTEX = out_d * r + vec3(0.0, y, 0.0) + (rt * v.x + fw * v.y + up * v.z) * size * (0.7 + 0.6 * c.z) * env;
	v_a = env;
}

void fragment() {
	float w = fwidth(UV.y) * 0.8 + 0.004;
	vec4 c = wing_pattern(UV, COLOR.r, COLOR.b, 1.0, w);
	float d = length(VERTEX);
	vec2 sc = (SCREEN_UV - 0.5) * vec2(2.0, 1.7);
	ALBEDO = c.rgb;
	ALPHA = clamp(v_a * 3.0, 0.0, 1.0) * alpha * smoothstep(near * 0.4, near, d) * mix(1.0, smoothstep(0.3, 0.7, length(sc)), view_clear);
}
