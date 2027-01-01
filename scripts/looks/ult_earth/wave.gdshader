shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// STONE TIDE: the rolling wave of hex columns the earth hero surfs.
// One mesh: a field of unit hex columns on a hex grid (see wave.gd). The node follows the
// hero; here every column is slid BACK by the distance travelled and wrapped round to the
// front, so each column stays put on the ground while the wave's envelope passes over it:
// columns rise at the bow, carry the hero on the crest, and sink away in the tail.
// The fragment and light functions copy scripts/looks/earth/earth_rock.gdshader (same strata,
// ink edges and wash bands) so the wave is the same rock as every built earth piece.
//   VERTEX.xz  column corner (model space)    VERTEX.y  0 foot, ~0.85 shoulder, 1 cap
//   COLOR.rgb  flat wash colour (linear)
//   UV.x       signed distance across a face  UV2.x  half width of the face   UV2.y  0 side, 1 cap
//   CUSTOM0    x,z column centre, w random 0..1
// Model space: -Z is the way the wave travels, +Y is the ground normal.

global uniform vec4 style_shadow_tint;
global uniform vec4 style_ink;

uniform float scroll = 0.0;        // metres travelled (wrapped by the script to keep precision)
uniform float amount = 1.0;        // 0..1 (a little over 1 for the surge): the whole wave rises / sinks
uniform float crest = 2.0;         // metres: height of the column tops under the hero's feet
uniform float wave_len = 13.0;     // grid period along the travel (must be rows * row spacing)
uniform float f_min = -7.5;        // rear end of the field (metres ahead of the hero, negative)
uniform float front_len = 4.2;     // where the bow meets the ground, metres ahead
uniform float back_len = 7.0;      // where the tail has sunk away, metres behind
uniform float half_width = 3.6;    // metres to either side
uniform float chevron = 0.3;      // how far the flanks trail behind the centre (m per m sideways)
uniform float lip_at = 2.5;        // metres ahead of him that the lip stands
uniform float lip = 0.7;           // extra height of the lip just ahead of the hero (share of crest)
uniform float face_from = 3.0;     // metres ahead: the face starts to fall away here ...
uniform float face_to = 4.3;       // ... and meets the ground here
uniform float slabs = 5.0;         // layers the back rises in
uniform float lean = 0.6;          // forward lean of the bow columns / backward lean of the tail
uniform float foot = 2.6;          // metres the columns reach below the ground
uniform float turn = 0.0;          // -1..1: the wave banks into a turn (inside flank drops)

uniform vec3 band_cream : source_color = vec3(0.95, 0.80, 0.56);
uniform vec3 band_rose : source_color = vec3(0.86, 0.55, 0.52);
uniform vec3 band_teal : source_color = vec3(0.30, 0.62, 0.58);
uniform float line_width = 0.04;
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying float v_rand;
varying vec3 v_np;
varying float v_dist;
varying float v_h;
varying float v_fresh;

float h21(vec2 p) {
	p = fract(p * vec2(0.3183099, 0.3678794) + vec2(0.71, 0.113));
	p += dot(p, p.yx + 19.19);
	return fract((p.x + p.y) * p.x);
}

float w_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float w_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(w_hash(i), w_hash(i + vec3(1, 0, 0)), f.x),
			mix(w_hash(i + vec3(0, 1, 0)), w_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(w_hash(i + vec3(0, 0, 1)), w_hash(i + vec3(1, 0, 1)), f.x),
			mix(w_hash(i + vec3(0, 1, 1)), w_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	vec2 c = CUSTOM0.xz;
	vec2 off = VERTEX.xz - c;
	float rnd0 = CUSTOM0.w;
	// Slide back with the ground, wrap to the front.
	float u = (-c.y - scroll - f_min) / wave_len;
	float wraps = floor(u);
	float fp = fract(u) * wave_len + f_min;        // metres ahead of the hero
	float r = h21(vec2(rnd0 * 91.7 + 3.1, wraps * 7.3 + rnd0));
	float x = c.x;
	float ax = abs(x) / half_width;

	// Envelope, read from the side as a WAVE, not a mound: a long back rising toward him in
	// layered slabs, the crest under his feet, a lip just ahead of it, then a steep face that
	// curls forward (see the lean below) with broken ground popping up in front of it.
	// The crest line is wide; the flanks trail back a little (a shallow chevron).
	float fe = fp + chevron * abs(x);
	float d = length(vec2(x, fp));
	float back = pow(smoothstep(-back_len, -0.3, fe), 1.8);
	float stepped = min((floor(back * slabs + r * 0.3) + 0.55) / slabs, 1.0);
	back = mix(back, stepped, 0.8) * step(0.02, back);
	float face = 1.0 - smoothstep(face_from, face_to, fe);
	float prof = fe < 0.0 ? back : face;
	// the lip: taller than the crest he stands on, to either side of his line of sight
	prof *= 1.0 + lip * exp(-(fe - lip_at) * (fe - lip_at) / 1.3) * mix(0.25, 1.0, smoothstep(0.7, 2.1, abs(x)));
	// ground breaking ahead of the face: short columns flicking up and dropping back
	float ahead = smoothstep(front_len, front_len - 1.0, fe) * step(face_to - 0.5, fe);
	prof = max(prof, ahead * 0.26 * r * step(0.45, r));
	// The tail narrows as it trails, so little of it sits under the chase camera.
	float narrow = mix(0.22, 1.0, pow(smoothstep(-back_len, 1.5, fp), 1.6));
	float wide = 1.0 - smoothstep(0.78 * narrow, narrow, ax);
	wide *= 1.0 - 0.35 * clamp(turn * sign(x), 0.0, 1.0) * smoothstep(0.2, 1.0, ax);
	// Uneven tops everywhere except right under the hero, who stands on a solid step.
	float rough = smoothstep(0.7, 2.2, d);
	float vary = mix(1.0, 0.8 + 0.34 * r, rough);
	float roll = 1.0 + 0.05 * rough * sin(TIME * 9.0 + fp * 1.3 + rnd0 * 6.283);
	float h = crest * amount * prof * wide * vary * roll;
	// A column that barely clears the ground is drawn in, not shown as a stub.
	float show = smoothstep(0.04, 0.3, h);
	off *= show * mix(1.0, 0.86, smoothstep(0.5, 1.0, ax));
	float top = step(0.5, VERTEX.y);
	float y = mix(-foot, h - (1.0 - VERTEX.y), top);
	// Bow columns lean into the travel, tail columns are left tipping back, flanks splay out.
	// The curl: the face leans further forward the nearer the front it stands, so its tops
	// overhang; the slabs of the back are left tipping backward.
	float ln = lean * (smoothstep(0.6, face_from, fe) * 1.9 - 0.45 * smoothstep(-1.2, -back_len, fe));
	vec2 push = vec2(sign(x) * 0.16 * smoothstep(0.35, 1.0, ax), -ln) * h * top;
	VERTEX = vec3(c.x + off.x + push.x, y, -fp + off.y + push.y);
	v_np = vec3(c.x, y, c.y) + vec3(off.x, 0.0, off.y);
	v_rand = fract(rnd0 + r);
	v_h = y + rnd0 * 0.3;
	// Columns freshly pushed up at the bow are a little paler (same beat as a built piece).
	v_fresh = smoothstep(1.0, face_to, fe) * top;
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

float band(float x, float w) {
	float a = fwidth(x) + 0.0001;
	float d = abs(fract(x) - 0.5);
	return smoothstep(0.5 - w * 0.5 - a, 0.5 - w * 0.5 + a, d);
}

void fragment() {
	vec3 col = COLOR.rgb;
	vec3 ink = style_ink.rgb;
	float kind = UV2.y;
	float h = v_h;
	if (kind < 0.5) {
		float hh = h + sin(UV.x * 4.0 + v_rand * 31.0) * 0.035;
		col = mix(col, band_cream, band(hh * 0.37 + 0.12, 0.17) * 0.42);
		col = mix(col, band_rose, band(hh * 0.23 + 0.56, 0.13) * 0.4);
		col = mix(col, band_teal, band(hh * 0.31 + 0.34, 0.024) * 0.8);
		float ck = band(hh * 0.62 + v_rand * 7.3, 0.03) * step(0.3, fract(v_rand * 13.7));
		float ck_len = step(fract(v_rand * 5.1 + floor(hh * 0.62 + v_rand * 7.3) * 0.37), 0.75);
		col = mix(col, ink, ck * 0.7 * mix(step(0.0, UV.x), 1.0, ck_len) * (1.0 - smoothstep(25.0, 60.0, v_dist)));
	}
	float n1 = w_noise(v_np * vec3(0.23, 0.55, 0.23));
	float n2 = w_noise(v_np * 1.9 + vec3(31.0, 7.0, 13.0));
	col *= 1.0 + (n1 - 0.5) * 0.13 + (n2 - 0.5) * 0.045;
	col = mix(col, col * vec3(1.05, 1.0, 0.93), clamp(n1 - 0.35, 0.0, 1.0) * 0.6);
	// Ink lines along every column edge.
	float edge = UV2.x - abs(UV.x);
	float fw = fwidth(edge);
	float wob = sin(h * 7.0 + v_rand * 40.0) * 0.01 + sin(h * 2.3 + v_rand * 9.0) * 0.008;
	float w = max(line_width + wob, fw * 1.1);
	float line = 1.0 - smoothstep(w * 0.6, w, edge);
	line *= mix(1.0, 0.4, clamp(fw / 0.14, 0.0, 1.0)) * style_ink.a;
	float far = smoothstep(32.0, 80.0, v_dist);
	line *= 1.0 - far;
	if (kind > 0.5) {
		float inner = abs(edge - UV2.x * 0.3);
		col = mix(col, ink, (1.0 - smoothstep(0.012, 0.03, inner)) * 0.2 * (1.0 - clamp(fw / 0.05, 0.0, 1.0)));
	}
	col = mix(col, ink, line);
	col = mix(col, vec3(1.0, 0.93, 0.78), v_fresh * 0.22);
	ALBEDO = col;
	ROUGHNESS = mix(1.0, 0.2, far);
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = col * style_shadow_tint.rgb;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float b0 = smoothstep(-band_soft, band_soft, ndl);
	float b1 = smoothstep(band_edge - band_soft, band_edge + band_soft, ndl);
	float s = b0 * band_mid + b1 * (1.0 - band_mid);
	float att = ATTENUATION;
	if (LIGHT_IS_DIRECTIONAL) {
		att = smoothstep(0.38, 0.62, att);
		float fringe = max(4.0 * b0 * (1.0 - b0), 4.0 * att * (1.0 - att) * b0);
		s = max(s * att - edge_dark * fringe, 0.0);
	} else {
		s *= att;
	}
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * s * (vec3(1.0) - style_shadow_tint.rgb);
}
