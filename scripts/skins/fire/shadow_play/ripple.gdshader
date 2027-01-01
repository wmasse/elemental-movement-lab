shader_type spatial;
// "Shadow Play": under a hover the light falls through a pierced wheel: a rosette on the ground that
// turns tooth by tooth, with the rays turning the other way round it.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform float amount = 0.0;
uniform vec4 col_core : source_color = vec4(1.0, 0.94, 0.70, 1.0);
uniform vec4 col_a : source_color = vec4(1.0, 0.62, 0.15, 1.0);
uniform vec4 col_b : source_color = vec4(0.66, 0.13, 0.08, 1.0);

vec2 spin(vec2 p, float a) {
	return vec2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a));
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float beat = floor(TIME * 10.0) / 10.0;
	float size = (0.55 + 0.45 * amount) * (0.97 + 0.03 * hash1(floor(TIME * 10.0)));
	vec3 r = cut(5.0, spin(q / size, beat * 0.5));
	vec3 d = cut(7.0, spin(q / (size * 0.68), -beat * 0.35));
	float a = inside(r.x) * 0.72 * (1.0 - inside(r.y));
	vec3 c = mix(col_b.rgb, col_a.rgb, inside(r.z));
	c = mix(c, mix(col_b.rgb, col_a.rgb, inside(d.z)), inside(d.x));
	a = max(a, 0.80 * inside(d.x));
	float lit = inside(d.y) * inside(d.x);
	c = mix(c, col_core.rgb, lit);
	a = mix(a, 0.95, lit);
	ALBEDO = c;
	ALPHA = a * smoothstep(0.02, 0.35, amount);
	if (ALPHA < 0.01) {
		discard;
	}
}
