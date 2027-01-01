shader_type spatial;
// "Thousand Folds": a paper dart flying ahead of a dash. COLOR.r = tone, UV = distance to the edges.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

uniform float alpha = 1.0;
uniform float near = 4.5;

void fragment() {
	vec3 tone = COLOR.r < 0.12 ? paper.rgb : (COLOR.r < 0.37 ? fold_c.rgb : (COLOR.r < 0.62 ? verm.rgb : indigo.rgb));
	float w = fwidth(UV.y) + 0.005;
	vec3 c = UV.y < 0.24 && COLOR.b > 0.5 ? stripes(UV.x * 14.0, UV.y * 3.0, tone) : tone;
	ALBEDO = mix(ink.rgb, c, smoothstep(0.035, 0.035 + w, min(UV.x, UV.y)));
	ALPHA = alpha * smoothstep(near * 0.45, near, length(VERTEX));
}
