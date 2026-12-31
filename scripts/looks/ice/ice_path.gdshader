shader_type spatial;
// One piece of the ice path. Pieces share cross-sections at their joints and every
// pattern is drawn in world space, so a chain of them reads as one ribbon of ice.
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"

// Times (on `clock`) at which the back and front joints of this piece freeze / melt.
// Width at any point = how long ago it froze and how soon it melts, so the growing tip and
// the melting tail are continuous across pieces.
instance uniform vec4 grow = vec4(-100.0, -99.0, 1000000.0, 0.0);      // freeze back, freeze front, clock cap (head piece), arc length (m)
instance uniform vec4 melt = vec4(1000000.0, 1000000.0, 1000000.0, 0.0); // melt back, melt front, killed at, kill kind (1 = melted by fire)

const float T_GROW = 0.06;
const float T_MELT = 0.7;

varying vec3 wpos;
varying float zone;     // 0 top, 1 belly, 2..3 icicle root..tip
varying float fresh;    // 1 = frozen this instant, fades as it settles
varying float dying;    // 0..1 over the last moments before it melts
varying float arc;
varying float off_y;

void vertex() {
	float v = UV.y;
	float tnow = min(clock, grow.z);
	float gb = tnow - mix(grow.x, grow.y, v);
	float mb = mix(melt.x, melt.y, v) - clock;
	float w = sqrt(clamp(gb / T_GROW, 0.0, 1.0)) * pow(clamp(mb / T_MELT, 0.0, 1.0), 0.55);
	float k = clamp((clock - melt.z) / 0.22, 0.0, 1.0);
	w *= 1.0 - k * k;
	vec3 off = CUSTOM0.xyz;
	// Icicles grow a beat after the slab and go first when it melts.
	float ic = step(1.5, CUSTOM0.w);
	float wi = clamp((gb - 0.12) / 0.25, 0.0, 1.0) * clamp(mb / 1.6, 0.0, 1.0);
	VERTEX -= off * (1.0 - w);
	VERTEX -= (CUSTOM1.xyz) * ic * (1.0 - wi * (2.0 - wi)) * w;
	// Melted by fire: sag as it goes.
	VERTEX.y -= k * k * 0.5 * melt.w;
	zone = CUSTOM0.w;
	off_y = off.y;
	fresh = 1.0 - clamp((clock - mix(grow.x, grow.y, v)) / 0.3, 0.0, 1.0);
	dying = 1.0 - clamp(mb / 1.8, 0.0, 1.0);
	arc = grow.w + v * 2.0;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 Nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 p = wpos.xz;
	float u = abs(UV.x);
	float fr = 1.0 - clamp(dot(Nw, V), 0.0, 1.0);
	vec3 col;
	float glow = 0.0;

	if (zone < 0.5) {
		// ---- top: glass with snow lying on it
		vec2 par = -V.xz / max(V.y, 0.3);
		float crack;
		float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
		vec3 glass = ice_glass(p, par, lod, crack);
		vec4 nz = texture(noise_tex, p * 0.29);
		vec4 nz2 = texture(noise_tex, p * 0.077 + vec2(0.5, 0.21));

		// thicker = deeper: the middle of the ribbon is darker glass, the edges pale and minty
		glass = mix(glass, mix(C_CYAN, C_MINT, 0.6), smoothstep(0.35, 0.95, u) * 0.5);
		glass = mix(glass, C_FROST, crack * 0.6);

		// skate sheen: two hard glints that slide with the camera, plus a soft sky wash at grazing angles
		float ph = (p.x * 0.8 + p.y * 0.55) * 0.42 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.05, 0.035));
		float bar = fract(ph);
		float glint = band(bar, 0.06, 0.012) * (1.0 - band(bar, 0.17, 0.012)) + band(bar, 0.24, 0.01) * (1.0 - band(bar, 0.275, 0.01));
		glint *= band(nz2.g, 0.45, 0.05) * (1.0 - smoothstep(0.55, 0.9, u)) * (1.0 - lod);
		glass = mix(glass, C_FROST, glint * 0.24);
		glass = mix(glass, C_FROST, smoothstep(0.55, 1.0, fr) * 0.4);

		// scored skate lines running with the ribbon
		float x = UV.x * 1.5;
		float l1 = abs(x - 0.42 * sin(arc * 0.21 + 0.6) - 0.15);
		float l2 = abs(x + 0.5 * sin(arc * 0.17 + 2.1) + 0.2);
		float lw = 0.012 + fwidth(x) * 0.8;
		float lines = (1.0 - smoothstep(0.0, lw, l1)) * band(nz.r, 0.42, 0.04) + (1.0 - smoothstep(0.0, lw, l2)) * band(nz.g, 0.46, 0.04);
		glass = mix(glass, C_FROST, clamp(lines, 0.0, 1.0) * 0.55 * (0.012 / lw + 0.3) * (1.0 - lod));

		// snow: drifts banked on both edges and scattered patches; two flat tones
		float sn = mix(nz.g, 0.5, lod * 0.85) * 0.5 + nz2.r * 0.5;
		float bias = smoothstep(0.5, 0.95, u) * 0.33 - (1.0 - smoothstep(0.0, 0.55, u)) * (0.07 + lod * 0.16);
		float s = sn + bias - dying * 0.45;
		float snow_a = band(s, 0.60, 0.01);
		float snow_core = band(s, 0.645, 0.012);
		vec3 snow = mix(C_SNOW_SH, C_SNOW, snow_core);
		// a few glitter specks on the snow
		snow = mix(snow, vec3(1.0), band(nz.a, 0.9, 0.02) * snow_core * (1.0 - lod));
		col = mix(glass, snow, snow_a);

		// bright rim on the crest, ink on the outer drop
		col = mix(col, C_SNOW, band(u, 0.955, 0.01) * (1.0 - dying * 0.7));
		// (the outer slope of the bank is in blue-violet shadow, so the ribbon keeps a dark
		// edge against pale sand as well as against the sky)
		col = mix(col, mix(C_SNOW_SH, C_VIOLET, 0.25), band(u, 1.0, 0.012));
		col = mix(col, mix(C_DEEP, C_INK, 0.55), band(u, 1.06, 0.012));

		// freshly frozen: white-hot frost that settles into glass
		float f2 = fresh * fresh;
		col = mix(col, C_FROST, clamp(fresh * 1.5 - sn * 0.9, 0.0, 0.85));
		glow = f2 * 0.35;
		// about to go: wet, pale, thin
		col = mix(col, mix(C_FROST, C_MINT, 0.3), dying * 0.45 * band(nz2.g + dying * 0.3, 0.55, 0.03));
	} else if (zone < 1.5) {
		// ---- belly: deep faceted underside
		float d = clamp(-off_y / 0.52, 0.0, 1.0);
		vec2 q = vec2(wpos.x + wpos.z, wpos.y * 2.0 + wpos.x - wpos.z);
		vec4 nz = texture(noise_tex, q * 0.12);
		col = mix(C_CYAN, C_DEEP, band(d + (nz.r - 0.5) * 0.5, 0.55, 0.04));
		col = mix(col, C_VIOLET, band(nz.g + d * 0.3, 0.68, 0.03) * 0.8);
		float crk = crack_line(nz.b, 0.0);
		col = mix(col, C_CYAN, crk * 0.5);
		col = mix(col, C_MINT, band(fr, 0.62, 0.04) * 0.7);
		col = mix(col, C_FROST, fresh * 0.7);
		col *= 1.25;   // the underside is always unlit; keep it luminous
	} else {
		// ---- icicles: cyan roots to frost-white tips, with one violet shade side
		float t = clamp(zone - 2.0, 0.0, 1.0);
		col = mix(C_CYAN, C_FROST, band(t, 0.45, 0.2));
		float side = dot(Nw, normalize(vec3(-0.6, 0.0, -0.8)));
		col = mix(col, mix(C_VIOLET, C_CYAN, 0.35), band(side, 0.25, 0.04) * (1.0 - t * 0.6));
		col = mix(col, C_SNOW, band(fr, 0.7, 0.05) * 0.6);
		col *= 1.3;
	}

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, 0.7);
	EMISSION = col * amb + C_FROST * glow;
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.7);
}
