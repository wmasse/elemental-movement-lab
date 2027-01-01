shader_type spatial;
// "Thousand Folds": a paper pinwheel lying flat. COLOR.r = tone as on the cranes, COLOR.g = the blade's own phase,
// UV = distance to the blade's edges. It turns in the shader; `spin` rad/s.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

uniform float alpha = 1.0;
uniform float near = 5.5;
uniform float spin = 1.6;
uniform float grow = 1.0;

void vertex() {
	float a = -TIME * spin;
	vec3 v = VERTEX;
	v.y += 0.04 * sin(TIME * 5.0 + COLOR.g * 6.283) * length(v.xz);
	VERTEX = vec3(v.x * cos(a) - v.z * sin(a), v.y, v.x * sin(a) + v.z * cos(a)) * grow;
}

void fragment() {
	vec3 tone = COLOR.r < 0.12 ? paper.rgb : (COLOR.r < 0.37 ? fold_c.rgb : (COLOR.r < 0.62 ? verm.rgb : indigo.rgb));
	float e = min(UV.x, UV.y);
	float w = fwidth(e) + 0.01;
	vec3 c = COLOR.b > 0.5 && UV.y < 0.34 && UV.y > 0.05 ? stripes(UV.x * 10.0, UV.y * 3.0, tone) : tone;
	ALBEDO = mix(ink.rgb, c, smoothstep(0.045, 0.045 + w, e));
	ALPHA = alpha * smoothstep(near * 0.4, near, length(VERTEX));
}
