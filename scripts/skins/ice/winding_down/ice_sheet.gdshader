shader_type spatial;
// "Winding Down": the rink as a music-box disc; the rest is the normal ice_sheet.gdshader.
// Ice rink / frozen puddle: a frozen pool with a wandering edge, snow drifts and skate marks.
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"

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
	// "Winding Down": the disc of a music box. Bone enamel with punched notes, turning slowly under
	// the ice; a brass hub, and a checkered border that stands still.
	vec2 q = (p - ctr_r.xy);
	float m_r = length(q);
	float turn = clock * 0.32 + life.w * 6.283;
	float an = atan(q.y, q.x) + turn;
	float R = ctr_r.z;
	vec3 enamel = mix(C_SNOW, C_SNOW_SH, 0.08 + 0.2 * band(nz2.r, 0.55, 0.05));
	vec3 dark = mix(C_DEEP, C_CYAN, 0.12);
	float px = fwidth(m_r) + 0.004;
	// tracks with punched slots
	float track = 0.46;
	float ti = floor(m_r / track);
	float tf = (fract(m_r / track) - 0.5) * track;
	float cnt = max(6.0, floor((ti + 0.5) * track * 6.2832 / 0.62));
	float aa = an / 6.2832 * cnt;
	float ai = mod(floor(aa), cnt);
	float h1 = fract(sin(dot(vec2(ai, ti), vec2(12.9898, 78.233))) * 43758.5453);
	float along = (fract(aa) - 0.5) * 6.2832 * m_r / cnt;
	float slot = max(abs(along) - (0.09 + 0.12 * h1), 0.0);
	slot = length(vec2(slot, tf)) - 0.075;
	float note = (1.0 - smoothstep(-px, px, slot)) * step(0.42, h1) * step(0.5, ti) * (1.0 - lod);
	vec3 col = enamel;
	col = mix(col, C_VIOLET, (1.0 - smoothstep(0.010, 0.010 + px, abs(abs(tf) - track * 0.5))) * 0.55 * (1.0 - lod));
	col = mix(col, C_VIOLET, (1.0 - smoothstep(0.030, 0.030 + px, slot)) * step(0.42, h1) * step(0.5, ti) * (1.0 - lod));
	col = mix(col, mix(dark, C_CYAN, step(0.8, h1)), note);
	// eight long mint petals cut out of the disc round the hub
	float pet = abs(fract(an / 6.2832 * 8.0) - 0.5);
	float pr = m_r / max(R, 0.5);
	float petal = (1.0 - smoothstep(0.0, 0.03, pet - 0.30 * sin(clamp((pr - 0.14) / 0.42, 0.0, 1.0) * 3.14159))) * step(0.14, pr) * step(pr, 0.56);
	col = mix(col, mix(C_CYAN, C_MINT, smoothstep(0.1, 0.0, pet - 0.1)), petal * 0.92);
	// hub: a brass wheel
	float hub = 1.0 - smoothstep(0.13, 0.13 + px / R, pr + 0.008 * step(0.0, sin(an * 24.0)));
	col = mix(col, mix(C_VIOLET * 0.8, C_VIOLET * 1.3, band(sin(an * 3.0 + 0.6), 0.1, 0.1)), hub);
	col = mix(col, dark, 1.0 - smoothstep(0.04, 0.04 + px / R, pr));
	// standing border: two rows of checkers between brass rings
	float bw = 0.95;
	float bd = rim_d - 0.42;
	float bi = floor(bd / (bw * 0.5));
	float bc = floor((an - turn) / 6.2832 * floor(R * 6.2832 / 0.52));
	vec3 border = mix(enamel, dark, mod(bi + bc, 2.0));
	float in_b = step(0.0, bd) * step(bd, bw);
	col = mix(col, border, in_b);
	float ringd = min(abs(bd), abs(bd - bw));
	col = mix(col, C_VIOLET * 1.1, 1.0 - smoothstep(0.045, 0.045 + px, ringd));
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
	EMISSION = col * amb + C_FROST * front_glow * 0.5;
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.7);
}
