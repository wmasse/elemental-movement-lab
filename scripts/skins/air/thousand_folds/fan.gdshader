shader_type spatial;
// "Thousand Folds": a pleated paper fan, a full round when it is open. The mesh is a fan of separate
// pleats lying in XZ: UV.x = round it 0..1, UV.y = 0 hub .. 1 rim, UV2.x = number of the pleat, UV2.y = 0 / 1 its
// low and high crease. `open` swings it open from one stick; `loose` lets the pleats go, one by one.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

uniform float open = 1.0;
uniform float loose = 0.0;
uniform float alpha = 1.0;
uniform float near = 3.0;
uniform float pleats = 32.0;
uniform float deep = 0.10;        // height of the pleats, in radii

varying float v_go;

void vertex() {
	float mid = (UV2.x + 0.5) / pleats;
	float go = clamp(loose * 2.0 - rnd(vec2(UV2.x, 4.0)), 0.0, 1.0);
	v_go = go;
	float u = mix(UV.x, mid, go * 0.7);
	float a = PI * 0.5 + (u - 0.5) * TAU * open;
	float r = mix(0.10, 1.0, UV.y) + go * 0.55;
	// shut, the pleats are deep and narrow
	float h = (UV2.y - 0.5) * deep * UV.y * mix(3.0, 1.0, open);
	VERTEX = vec3(cos(a) * r, h - go * go * 0.5 + go * 0.25 * sin(UV2.x * 2.4) * UV.y, sin(a) * r);
}

void fragment() {
	float odd = mod(floor(UV2.x + 0.5), 2.0);
	float across = fract(UV.x * pleats);
	vec3 ground = mix(paper.rgb, fold_c.rgb, odd);
	float w = fwidth(UV.y) + 0.002;
	vec3 c = ground;
	float wr = script_at(vec2(UV.x * pleats * 3.0, (UV.y - 0.36) * 14.0)) * step(0.36, UV.y) * step(UV.y, 0.72);
	c = mix(c, written.rgb, wr * (1.0 - smoothstep(0.01, 0.03, w)));
	c = UV.y > 0.82 ? stripes(UV.x * pleats * 2.0, UV.y * 7.0, ground) : c;
	c = UV.y < 0.20 ? verm.rgb * (1.0 - 0.28 * odd) : c;
	// creases and edges in ink
	float cw = fwidth(UV.x * pleats);
	c = mix(c, ink.rgb, (1.0 - smoothstep(0.02, 0.02 + cw, min(across, 1.0 - across))) * (0.35 + 0.65 * step(0.02, v_go)) * step(cw, 0.6));
	c = mix(c, ink.rgb, smoothstep(0.975 - w, 0.975, UV.y));
	c = mix(c, ink.rgb, 1.0 - smoothstep(0.0, 0.025, abs(UV.y - 0.82)));
	ALBEDO = c;
	ALPHA = alpha * (1.0 - smoothstep(0.55, 1.0, v_go)) * smoothstep(near * 0.45, near, length(VERTEX));
}
