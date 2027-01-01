shader_type spatial;
// "Shadow Play": what the landing leaves is the pattern burnt into the ground: a charred rosette whose
// holes glow and go out one after the other. `age` 0 (fresh) .. 1 (gone).
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform float age = 0.0;
uniform float seed = 0.0;
uniform vec4 char_col : source_color = vec4(0.14, 0.08, 0.11, 1.0);
uniform vec4 col_core : source_color = vec4(1.0, 0.94, 0.70, 1.0);
uniform vec4 col_a : source_color = vec4(1.0, 0.62, 0.15, 1.0);
uniform vec4 col_b : source_color = vec4(1.0, 0.46, 0.09, 1.0);
uniform vec4 col_c : source_color = vec4(0.66, 0.13, 0.08, 1.0);

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float an = seed;
	q = vec2(q.x * cos(an) - q.y * sin(an), q.x * sin(an) + q.y * cos(an));
	vec3 r = cut(5.0, q);
	vec3 d = cut(7.0, q / 0.66);
	float body = max(inside(d.x), inside(r.x));
	if (body < 0.01) {
		discard;
	}
	float glow = max(inside(d.y) * inside(d.x), inside(r.y) * inside(r.x));
	float ang = floor((atan(q.y, q.x) / TAU + 0.5) * 20.0);
	float cool = age * 1.5 + 0.35 * hash1(ang + seed) + 0.25 * length(q) - 0.15;
	vec3 hot = col_core.rgb;
	hot = mix(hot, col_a.rgb, step(0.25, cool));
	hot = mix(hot, col_b.rgb, step(0.50, cool));
	hot = mix(hot, col_c.rgb, step(0.72, cool));
	hot = mix(hot, char_col.rgb * 0.5, step(0.98, cool));
	vec3 c = mix(char_col.rgb, char_col.rgb * 1.5, max(inside(d.z), inside(r.z)));
	c = mix(c, hot, glow);
	c = mix(c, col_core.rgb, 1.0 - smoothstep(0.0, 0.03, age));
	ALBEDO = c;
	ALPHA = mix(0.80, 0.97, glow) * body * (1.0 - smoothstep(0.7, 1.0, age));
}
