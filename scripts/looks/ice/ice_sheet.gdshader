shader_type spatial;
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

	vec2 par = -V.xz / max(V.y, 0.3);
	float crack;
	float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
	vec3 col = ice_glass(p, par, lod, crack);
	// a pool: deep in the middle, shallow and minty at the shore
	float shore = smoothstep(min(2.6, ctr_r.z * 0.4), 0.3, rim_d + wob * 2.0);
	col = mix(col, mix(C_DEEP, C_VIOLET, 0.3), (1.0 - smoothstep(0.0, 0.7, r)) * 0.4);
	col = mix(col, mix(C_CYAN, C_MINT, 0.7), shore * 0.6);
	col = mix(col, C_FROST, crack * 0.6);

	// glints
	float ph = (p.x * 0.8 + p.y * 0.55) * 0.42 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.05, 0.035));
	float bar = fract(ph);
	float glint = band(bar, 0.06, 0.012) * (1.0 - band(bar, 0.17, 0.012)) + band(bar, 0.24, 0.01) * (1.0 - band(bar, 0.275, 0.01));
	glint *= band(nz2.g, 0.47, 0.05) * (1.0 - lod);
	col = mix(col, C_FROST, glint * 0.24);
	float fr = 1.0 - clamp(V.y, 0.0, 1.0);
	col = mix(col, C_FROST, smoothstep(0.6, 1.0, fr) * 0.35);

	// skate marks: a few looping arcs
	float arcs = 0.0;
	for (int i = 0; i < 3; i++) {
		float fi = float(i) + life.w * 7.0;
		vec2 c = ctr_r.xy + ctr_r.z * 0.42 * vec2(cos(fi * 2.4), sin(fi * 2.4));
		float rad = ctr_r.z * (0.3 + 0.12 * fract(fi * 0.618));
		float d = abs(length(p - c) - rad);
		float lw = 0.014 + fwidth(d) * 0.8;
		arcs += (1.0 - smoothstep(0.0, lw, d)) * (0.014 / lw + 0.25);
	}
	col = mix(col, C_FROST, clamp(arcs, 0.0, 1.0) * 0.55 * band(nz.r, 0.38, 0.05) * (1.0 - lod));

	// snow: wind-streaked drifts, thicker toward the shore
	vec2 ws = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6) * vec2(0.05, 0.16);
	float sn = texture(noise_tex, ws).g * 0.55 + mix(nz.g, 0.5, lod * 0.85) * 0.2 + nz2.r * 0.25;
	float s = sn + smoothstep(min(2.2, ctr_r.z * 0.32), 0.15, rim_d) * 0.3 - 0.02 - (1.0 - m) * 0.4 - wet * 0.5;
	float snow_a = band(s, 0.60, 0.01);
	float snow_core = band(s, 0.65, 0.012);
	vec3 snow = mix(C_SNOW_SH, C_SNOW, snow_core);
	snow = mix(snow, vec3(1.0), band(nz.a, 0.9, 0.02) * snow_core * (1.0 - lod));
	col = mix(col, snow, snow_a);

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
