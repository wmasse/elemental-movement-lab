// "Thousand Folds": a paper crane that begins as a square letter. VERTEX = folded, UV2 = the same
// corner on the flat sheet, UV = place on the sheet, COLOR.r = tone (0 paper .25 shade .5 red .75 indigo),
// COLOR.g = 1 for the two wings, COLOR.b = 1 for neck, head and tail (UV is then the distance to the edges).
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

// where a corner is when the sheet is folded `k` (0 flat .. 1 crane) and the wings are raised by `flap`
vec3 crane_at(vec3 v, vec3 flat_v, float wing, float k, float flap) {
	float x = abs(v.x);
	float a = flap * wing * (0.7 + 0.6 * x);
	vec3 c = vec3(sign(v.x) * x * cos(a), v.y, v.z + x * sin(a));
	// halfway through, the halves stand up against each other: that is what makes it read as folding
	float half_way = sin(k * PI);
	vec3 f = flat_v;
	float th = half_way * 1.25;
	f = vec3(f.x * cos(th), f.y, abs(f.x) * sin(th));
	return mix(f, c, smoothstep(0.5, 1.0, k));
}

vec3 crane_color(vec2 uv, vec4 col, float w) {
	vec3 tone = col.r < 0.12 ? paper.rgb : (col.r < 0.37 ? fold_c.rgb : (col.r < 0.62 ? verm.rgb : indigo.rgb));
	if (col.b > 0.5) {
		return mix(ink.rgb, tone, smoothstep(0.10, 0.10 + fwidth(uv.x) + 0.01, min(uv.x, uv.y)));
	}
	return letter(uv, tone, w);
}
