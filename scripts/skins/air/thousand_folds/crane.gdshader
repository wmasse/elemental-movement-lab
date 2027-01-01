shader_type spatial;
// "Thousand Folds": one large crane, or the letter it is folded from (the intro, the wake of a dash).
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/crane.gdshaderinc"

uniform float fold = 1.0;
uniform float flap = 0.2;
uniform float alpha = 1.0;
uniform float near = 3.0;

void vertex() {
	VERTEX = crane_at(VERTEX, vec3(UV2, 0.0), COLOR.g, fold, flap);
}

void fragment() {
	ALBEDO = crane_color(UV, COLOR, fwidth(UV.x) + 0.002);
	ALPHA = alpha * smoothstep(near * 0.45, near, length(VERTEX));
}
