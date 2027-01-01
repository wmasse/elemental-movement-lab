shader_type spatial;
// "Rose Window": the great window that stands in front of her for a blink when Whiteout begins. It lights
// from the middle, then every pane flies off outward and she goes through the hole.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float t = 0.0;            // 0..1 over its life
uniform float spin = 0.0;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_DEEP = vec3(0.030, 0.200, 0.600);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_SNOW = vec3(0.940, 0.970, 1.000);
#include "res://scripts/skins/ice/rose_window/rose.gdshaderinc"

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	q = mat2(vec2(cos(spin), sin(spin)), vec2(-sin(spin), cos(spin))) * q;
	float r = length(q);
	float pane;
	float ord;
	float bev;
	float aa = length(fwidth(q)) * 0.7 + 0.001;
	vec3 col = rose_window(q, aa, pane, ord, bev);
	float grown = smoothstep(r - 0.12, r, t * 6.0);
	float hole = smoothstep(0.28, 1.0, t) * 1.35;         // it opens from the middle
	float id = rw_hash(vec2(floor(ord * 97.0), floor(r * 7.0)));
	float gone = step(r + (id - 0.5) * 0.25, hole);
	float rim = 1.0 - smoothstep(0.0, 0.16, r + (id - 0.5) * 0.25 - hole);
	col = mix(col, mix(col, C_SNOW, 0.6), pane * bev * 0.12 + rim * 0.6 * step(0.01, hole));
	ALBEDO = col * 1.1;
	ALPHA = (1.0 - step(1.0, r)) * grown * (1.0 - gone) * mix(0.97, 0.80, pane);
}
