shader_type spatial;
// "Thousand Folds": a strip of airmail edge standing in a ring round her (the storm).
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

uniform float alpha = 1.0;
uniform float count = 72.0;
uniform float near = 4.5;

void fragment() {
	float w = fwidth(UV.y) + 0.02;
	vec3 c = stripes(UV.x * count + TIME * 1.6, UV.y * 0.8, paper.rgb);
	c = mix(ink.rgb, c, smoothstep(0.10, 0.10 + w, min(UV.y, 1.0 - UV.y)));
	// torn in three places, so that it is a strip and not a hoop
	float gap = abs(fract(UV.x * 3.0) - 0.5) * 2.0;
	ALBEDO = c;
	ALPHA = alpha * step(gap, 0.86 + 0.05 * step(0.5, UV.y)) * smoothstep(near * 0.4, near, length(VERTEX));
}
