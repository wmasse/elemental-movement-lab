shader_type spatial;
// "Rose Window": the coloured panes she bursts through on a dash. They come in pairs, like the two
// leaves of a pointed door, and slide apart as she goes by (fx.gd _doors()).
// UV: x metres from the seam, y metres from the sill.  UV2: x side (-1 / 1), y number of the pair.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float t = 0.0;            // s since the dash
uniform float gap = 0.055;        // s between one pair and the next
uniform float leaf_w = 1.25;
uniform float leaf_h = 2.7;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_DEEP = vec3(0.030, 0.200, 0.600);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_SNOW = vec3(0.940, 0.970, 1.000);
#include "res://scripts/skins/ice/rose_window/rose.gdshaderinc"

varying float k;
varying float seen;

void vertex() {
	float age = t - UV2.y * gap;
	k = clamp(age / 0.62, 0.0, 1.0);
	float open = 1.0 - pow(1.0 - clamp(age / 0.34, 0.0, 1.0), 3.0);
	VERTEX.x += UV2.x * (0.25 + open * 1.15);
	VERTEX.z -= open * 0.25 * abs(UV.x);          // the leaves swing a little as well
	seen = smoothstep(-0.05, 0.03, age);
}

void fragment() {
	vec2 q = vec2(UV.x * UV2.x, UV.y);
	float e = lancet_in(q, leaf_w, leaf_h);
	if (e < 0.0 || k >= 1.0) {
		discard;
	}
	float pane;
	float ord;
	float bev;
	float aa = length(fwidth(UV)) * 0.7 + 0.003;
	vec3 col = lancet_glass(q, leaf_w, leaf_h, fract(UV2.y * 0.37), aa, pane, ord, bev);
	col = mix(col, mix(col, C_SNOW, 0.5), pane * 0.22 * (1.0 - bev));
	float frame = 1.0 - smoothstep(0.05, 0.05 + aa, min(e, abs(UV.x)));
	col = mix(col, K_STONE * 1.2, frame);
	// it goes out pane by pane
	float id = rw_hash(floor(q * 3.3) + UV2.y);
	float gone = smoothstep(0.0, 0.15, k * 1.25 - 0.25 - id * 0.7);
	ALBEDO = col;
	ALPHA = seen * mix(0.95, 0.72, pane) * (1.0 - gone);
}
