shader_type spatial;
// "Rose Window": the ice path as a floor of leaded glass with light under it. Everything but the top
// face and its colours is the normal shader (scripts/looks/ice/ice_path.gdshader).
// One piece of the ice path. Pieces share cross-sections at their joints and every
// pattern is drawn in world space, so a chain of them reads as one ribbon of ice.
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"
#include "res://scripts/skins/ice/rose_window/rose.gdshaderinc"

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
varying float across;    // metres from the middle line (the ultimate lays a wider floor)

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
	across = sign(UV.x) * length(off);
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
		// ---- top: leaded glass under clear ice, silver cames on both sides
		float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
		vec4 nz = texture(noise_tex, p * 0.29);
		vec4 nz2 = texture(noise_tex, p * 0.077 + vec2(0.5, 0.21));
		float hw = length(vec2(dFdx(across), dFdy(across))) / max(length(vec2(dFdx(UV.x), dFdy(UV.x))), 1e-6);
		float big = step(2.4, hw);
		vec2 sink = V.xz / max(V.y, 0.35) * 0.03 * (1.0 - lod);
		vec2 q = vec2(across + sink.x + sink.y, arc);
		float aa = length(fwidth(q)) * 0.75 + 0.002;
		float soft = clamp(aa * 9.0 - 0.3, 0.0, 1.0);          // far away: the colours without the lines

		// a rose in the middle of the floor every few metres, lozenges between them
		float mr = mix(1.02, 2.45, big);
		float per = mix(4.0, 8.0, big);
		vec2 m = vec2(q.x, (fract(arc / per) - 0.5) * per + sink.x + sink.y);
		float l = length(m);
		float pane;
		float ord;
		float bev;
		vec3 tile;
		float pid;
		if (l < mr) {
			tile = rose_window(m / mr, aa / mr, pane, ord, bev);
			pid = ord;
		} else {
			float s = mix(0.62, 0.90, big);
			vec2 g = vec2(q.x / s + q.y / (s * 1.6), q.x / s - q.y / (s * 1.6));
			vec2 f = fract(g) - 0.5;
			vec2 id = floor(g);
			float d = min((0.5 - max(abs(f.x), abs(f.y))) * s * 0.84, l - mr);
			pane = smoothstep(0.013 - aa * 0.5, 0.013 + aa, d);
			bev = smoothstep(0.013, 0.06, d);
			pid = rw_hash(id);
			tile = pid < 0.46 ? C_CYAN : (pid < 0.66 ? mix(C_CYAN, C_MINT, 0.6) : (pid < 0.84 ? C_DEEP : C_VIOLET));
			tile = mix(tile, K_ROSE, step(0.965, pid));
			tile = mix(K_LEAD, tile, pane);
		}
		// each pane has its own tilt and its own seeds and streaks in the glass
		float tilt = rw_hash(vec2(pid * 91.0, floor(arc / per)));
		tile *= mix(1.0, 0.80 + 0.45 * tilt, pane);
		tile = mix(tile, mix(tile, C_FROST, 0.5), pane * band(nz.r * 0.6 + nz2.g * 0.4, 0.55, 0.04) * 0.34);
		tile = mix(tile, mix(tile, C_SNOW, 0.55), pane * (1.0 - bev) * 0.35 * (1.0 - soft));
		// the light under the floor: strongest in the middle of a pane
		glow = pane * bev * 0.20;

		// polish: two hard glints and the sky at a grazing angle
		float ph = (p.x * 0.8 + p.y * 0.55) * 0.42 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.05, 0.035));
		float bar = fract(ph);
		float glint = band(bar, 0.06, 0.012) * (1.0 - band(bar, 0.19, 0.012)) + band(bar, 0.24, 0.01) * (1.0 - band(bar, 0.275, 0.01));
		tile = mix(tile, C_FROST, glint * 0.34 * (1.0 - lod));
		tile = mix(tile, C_FROST, smoothstep(0.55, 1.0, fr) * 0.35);
		// the lake has cracked in places
		tile = mix(tile, C_SNOW, crack_line(nz.b, -0.03) * band(nz2.r, 0.58, 0.04) * 0.6 * (1.0 - lod));
		col = tile;

		// edges: frost creeping in over the glass, a silver came, the snow bank
		float m_in = hw * (1.0 - u) * 0.66;
		float ed = 1.0 - smoothstep(0.24, 0.52, m_in + (nz.g - 0.5) * 0.30);
		col = mix(col, mix(C_FROST, C_SNOW, 0.4), ed * 0.85);
		float rail = band(u, mix(0.82, 0.92, big), 0.008);
		vec3 tin = mix(K_STONE * 0.72, K_STONE * 1.15, band(u, mix(0.875, 0.945, big), 0.01));
		float knot = length(vec2((u - mix(0.885, 0.95, big)) * hw, (fract(arc / 1.0) - 0.5)));
		tin = mix(tin, K_LEAD, 1.0 - smoothstep(0.100, 0.100 + aa, knot));
		tin = mix(tin, mod(floor(arc), 2.0) < 0.5 ? K_ROSE : C_CYAN, 1.0 - smoothstep(0.072, 0.072 + aa, knot));
		col = mix(col, tin, rail);
		glow *= 1.0 - max(rail, ed);
		col = mix(col, C_SNOW, band(u, 0.965, 0.01) * (1.0 - dying * 0.7));
		col = mix(col, mix(C_SNOW_SH, C_VIOLET, 0.3), band(u, 1.0, 0.012));
		col = mix(col, C_INK, band(u, 1.06, 0.012));

		// freshly laid: the panes light one after the other, white first
		float lit = clamp(fresh * 1.7 - pid * 0.7, 0.0, 1.0);
		col = mix(col, mix(C_MINT, C_SNOW, 0.5), lit * mix(0.85, 0.50, big) * (0.25 + 0.75 * pane));
		glow += lit * lit * mix(0.5, 0.15, big);
		// about to go: the colour drains out pane by pane
		col = mix(col, mix(C_FROST, C_SNOW_SH, 0.35), dying * 0.75 * band(pid * 0.6 + dying * 0.5, 0.5, 0.05) * pane);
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
	EMISSION = col * amb + col * glow;
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.7);
}
