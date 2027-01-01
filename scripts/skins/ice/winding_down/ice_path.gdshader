shader_type spatial;
// "Winding Down": the ice path as a checkered dance floor. Everything but the top face and its
// colours is the normal shader (scripts/looks/ice/ice_path.gdshader).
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
		// ---- top: a checkered dance floor under clear ice, brass rails on both sides
		float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
		vec4 nz = texture(noise_tex, p * 0.29);
		vec4 nz2 = texture(noise_tex, p * 0.077 + vec2(0.5, 0.21));
		float x = UV.x * 1.5;
		// the tiles lie a little below the surface: they slide against the seams as the camera moves
		vec2 sink = V.xz / max(V.y, 0.35) * 0.035 * (1.0 - lod);
		vec2 t = vec2(x + sink.x + sink.y, arc) / 0.62;
		vec2 id = floor(t);
		vec2 f = fract(t) - 0.5;
		vec2 fw = fwidth(t) + 0.004;
		float far = clamp(max(fw.x, fw.y) * 1.6 - 0.25, 0.0, 1.0);
		vec2 s2 = smoothstep(-fw, fw, f + 0.5) - smoothstep(-fw, fw, f - 0.5 + 0.0);
		float chk = mod(id.x + id.y, 2.0);
		float h1 = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
		vec3 bone = mix(C_SNOW, C_SNOW_SH, 0.10 + 0.22 * band(nz.r, 0.55, 0.06));
		vec3 dark = mix(C_DEEP, C_CYAN, 0.10 + 0.14 * band(nz2.g, 0.52, 0.05));
		vec3 tile = mix(bone, dark, chk);
		// every so often a mint glass tile with a brass star
		float star = step(0.90, h1) * chk;
		float an = atan(f.y, f.x);
		float sr = length(f) * (1.0 + 0.32 * cos(an * 4.0));
		tile = mix(tile, C_CYAN, star);
		tile = mix(tile, C_VIOLET, star * (1.0 - smoothstep(0.24, 0.24 + fw.x, sr)));
		// bevelled seams
		float e = 0.5 - max(abs(f.x), abs(f.y));
		tile = mix(tile, mix(C_VIOLET, C_DEEP, 0.45), (1.0 - smoothstep(0.018, 0.018 + fw.x * 1.2, e)) * (1.0 - lod) * 0.9);
		tile = mix(tile, mix(tile, vec3(1.0), 0.35), (1.0 - smoothstep(0.05, 0.05 + fw.x, abs(e - 0.045) * 2.5)) * (1.0 - lod) * 0.35);
		tile = mix(tile, mix(bone, dark, 0.5), far);

		// polish: two hard glints and the sky at a grazing angle
		float ph = (p.x * 0.8 + p.y * 0.55) * 0.42 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.05, 0.035));
		float bar = fract(ph);
		float glint = band(bar, 0.06, 0.012) * (1.0 - band(bar, 0.19, 0.012)) + band(bar, 0.24, 0.01) * (1.0 - band(bar, 0.275, 0.01));
		tile = mix(tile, C_FROST, glint * 0.30 * (1.0 - lod));
		tile = mix(tile, C_FROST, smoothstep(0.55, 1.0, fr) * 0.35);
		// the glaze has cracked here and there, and her blades have cut a figure into it
		tile = mix(tile, C_INK, crack_line(nz.b, -0.03) * band(nz2.r, 0.60, 0.04) * 0.55 * (1.0 - lod));
		float l1 = abs(x - 0.55 * sin(arc * 0.55));
		float l2 = abs(x + 0.55 * sin(arc * 0.55));
		float lw = 0.012 + fwidth(x) * 0.8;
		float lines = (1.0 - smoothstep(0.0, lw, l1)) + (1.0 - smoothstep(0.0, lw, l2));
		tile = mix(tile, C_MINT, clamp(lines, 0.0, 1.0) * 0.7 * (1.0 - lod));
		col = tile;

		// edges: frost creeping in, then a brass rail set with the pins of the music drum
		float ed = smoothstep(0.62, 0.80, u + (nz.g - 0.5) * 0.22);
		col = mix(col, C_FROST, ed * 0.55);
		float rail = band(u, 0.80, 0.01);
		vec3 brass = mix(C_VIOLET * 0.72, C_VIOLET * 1.25 + 0.04, band(u, 0.87, 0.012));
		float pin = length(vec2((u - 0.885) * 1.5, (fract(arc / 0.31) - 0.5) * 0.31));
		brass = mix(brass, C_VIOLET * 0.35, 1.0 - smoothstep(0.050, 0.050 + fwidth(x), pin));
		brass = mix(brass, C_SNOW, (1.0 - smoothstep(0.030, 0.030 + fwidth(x), pin)) * (1.0 - far));
		col = mix(col, brass, rail);
		col = mix(col, C_SNOW, band(u, 0.965, 0.01) * (1.0 - dying * 0.7));
		col = mix(col, C_VIOLET * 0.55, band(u, 1.0, 0.012));
		col = mix(col, C_INK, band(u, 1.06, 0.012));

		// freshly laid: each tile turns over, white to its colour, one after the other
		float flip = clamp(fresh * 1.7 - h1 * 0.7, 0.0, 1.0);
		col = mix(col, C_MINT * 1.1, flip * 0.9);
		glow = flip * flip * 0.4;
		// about to go: pale and wet
		col = mix(col, mix(C_FROST, C_MINT, 0.3), dying * 0.55 * band(h1 * 0.6 + dying * 0.5, 0.5, 0.05));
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
