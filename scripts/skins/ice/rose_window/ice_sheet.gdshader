shader_type spatial;
// "Rose Window": the rink is one great rose window, lit petal by petal; the rest is the normal ice_sheet.gdshader.
// Ice rink / frozen puddle: a frozen pool with a wandering edge, snow drifts and skate marks.
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"
#include "res://scripts/skins/ice/rose_window/rose.gdshaderinc"

instance uniform vec4 life = vec4(-100.0, 1000000.0, 1000000.0, 0.0);   // born, expires, killed at, seed

varying vec3 wpos;
varying vec3 ctr_r;   // centre xz, radius
varying float spoke;  // metres from the centre to the rim this way (shorter where the ground ends)

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ctr_r = vec3(MODEL_MATRIX[3].x, MODEL_MATRIX[3].z, UV2.x);
	spoke = UV2.y;
}

void fragment() {
	float r = UV.x;
	vec2 p = wpos.xz;
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec4 nz = texture(noise_tex, p * 0.29);
	vec4 nz2 = texture(noise_tex, p * 0.077 + vec2(0.5, 0.21));
	float wob = (nz2.r - 0.5) * 0.34 + (nz.g - 0.5) * 0.1;

	// The freeze races out from the middle; at the end of its life the edge retreats.
	float age = clock - life.x;
	float g = clamp(age / 0.4, 0.0, 1.0);
	g = 1.0 - (1.0 - g) * (1.0 - g) * (1.0 - g);
	float m = clamp((life.y - clock) / 1.8, 0.0, 1.0);
	float k = clamp((clock - life.z) / 0.25, 0.0, 1.0);
	float lim = min(g, m * (2.0 - m) * (1.0 - k)) * 1.4;
	float settle = smoothstep(1.2, 1.4, lim);
	float rr = r + wob * (1.0 - settle);
	if (rr > lim) {
		discard;
	}
	float edge = (lim - rr) * spoke;                            // metres to the moving edge
	float rim_d = (1.0 - r) * spoke;                            // metres to the true rim

	// Melted by a flame (COLOR.g, drape.gd): a hole with a wandering edge. The ice round it is
	// wet glass: no snow left, pale, then a bright rim and a dark waterline where it ends.
	float heat = COLOR.g;
	float hole = heat > 0.004 ? heat + ((nz.g - 0.5) * 0.35 + (nz2.r - 0.5) * 0.25) * smoothstep(0.0, 0.3, heat) : 0.0;
	if (hole > 0.55) {
		discard;
	}
	float wet = smoothstep(0.03, 0.25, hole);

	float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
	// "Rose Window": the window lies under the ice with light behind it. It reaches the same share of
	// the way to the shore in every direction, so it also fits a rink cut short by the ground.
	vec2 q = (p - ctr_r.xy);
	float m_r = length(q);
	float R = max(ctr_r.z, 0.5);
	vec2 par = V.xz / max(V.y, 0.35) * 0.05 * (1.0 - lod);
	vec2 w = (q + par) / (R * 0.93);
	float aa = length(fwidth(w)) * 0.7 + 0.0008;
	float pane;
	float ord;
	float bev;
	vec3 col = rose_window(w, aa, pane, ord, bev);
	float outside = step(1.0, length(w));
	col = mix(col, mix(C_FROST, C_CYAN, 0.3), outside);
	pane *= 1.0 - outside;
	// seeds and streaks in the glass, a lighter pool in each pane
	col = mix(col, mix(col, C_FROST, 0.5), pane * band(nz.r * 0.6 + nz2.g * 0.4, 0.54, 0.04) * 0.30);
	col = mix(col, mix(col, C_SNOW, 0.5), pane * (1.0 - bev) * 0.30);
	// the panes light in turn, and afterwards a slow light keeps walking round the petals
	float on = smoothstep(ord * 0.75, ord * 0.75 + 0.12, age - 0.1);
	float walk = fract(ord * 1.3 - clock * 0.22);
	float lit = on * (0.16 + 0.30 * smoothstep(0.75, 1.0, walk));
	float pop = on * (1.0 - smoothstep(0.0, 0.35, age - 0.1 - ord * 0.75));
	col = mix(col * 0.55, col, mix(1.0, on, pane));
	col = mix(col, C_SNOW, pop * pane * 0.55);
	// clear ice over it: cracks, glints, sky
	col = mix(col, C_INK, crack_line(nz.b, -0.03) * band(nz2.r, 0.58, 0.05) * 0.45 * (1.0 - lod));
	float ph = (p.x * 0.8 + p.y * 0.55) * 0.42 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.05, 0.035));
	float bar = fract(ph);
	float glint = band(bar, 0.06, 0.012) * (1.0 - band(bar, 0.17, 0.012)) + band(bar, 0.24, 0.01) * (1.0 - band(bar, 0.275, 0.01));
	col = mix(col, C_FROST, glint * band(nz2.g, 0.47, 0.05) * (1.0 - lod) * 0.35);
	float fr = 1.0 - clamp(V.y, 0.0, 1.0);
	col = mix(col, C_FROST, smoothstep(0.6, 1.0, fr) * 0.3);
	// rime at the shore
	float sn = nz.g * 0.5 + nz2.r * 0.5 + smoothstep(0.75, 0.1, rim_d) * 0.40 - 0.13 - (1.0 - m) * 0.4 - wet * 0.5;
	col = mix(col, mix(C_SNOW_SH, C_SNOW, band(sn, 0.72, 0.02)), band(sn, 0.66, 0.012));

	// frost-white edge wherever the ice ends, ink on the outer lip
	col = mix(col, C_SNOW, 1.0 - smoothstep(0.16, 0.26, edge));
	// ...with a blue-violet shadow line on its very rim, so it never melts into pale sand
	col = mix(col, mix(C_SNOW_SH, C_VIOLET, 0.35), 1.0 - smoothstep(0.05, 0.085, edge));
	col = mix(col, mix(C_DEEP, C_INK, 0.55), band(COLOR.r, 0.5, 0.2) * settle);

	float hw = fwidth(hole) + 0.004;
	col = mix(col, mix(C_CYAN, C_FROST, 0.55), wet * 0.35);
	col = mix(col, C_SNOW, smoothstep(0.40 - hw, 0.40 + hw, hole) * 0.9);
	col = mix(col, mix(C_DEEP, C_INK, 0.35), smoothstep(0.495 - hw, 0.495 + hw, hole));

	// freshly frozen flash following the front
	float fresh = clamp(1.0 - age / 0.7, 0.0, 1.0);
	float front_glow = fresh * smoothstep(3.0, 0.0, edge);
	col = mix(col, C_FROST, clamp(fresh * 0.5 + front_glow, 0.0, 1.0));
	// going: pale and wet
	col = mix(col, mix(C_FROST, C_MINT, 0.3), (1.0 - m) * 0.4);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, 0.7);
	EMISSION = col * amb + C_FROST * front_glow * 0.5 + col * lit * pane * bev * (1.0 - wet);
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.7);
}
