shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// "Keepwalker": Stone Tide as a city wall that builds itself under him. The wave's own uniforms and movement
// (scripts/looks/ult_earth/wave.gdshader): cells slide back with the ground and wrap, an envelope lifts them.
// Mesh: mason.gd wave(). VERTEX.y 0 foot, 1 top; CUSTOM0 = cell x, what (0 floor, 1 parapet, 2 merlon, 3 pole, 4 flag), cell z, random.
// Model space: -Z is the way the wave travels, +Y is the ground normal.

global uniform vec4 style_shadow_tint;
global uniform vec4 style_ink;

uniform float scroll = 0.0;
uniform float amount = 1.0;
uniform float crest = 2.0;
uniform float wave_len = 13.0;
uniform float f_min = -7.5;
uniform float front_len = 4.2;
uniform float back_len = 7.0;
uniform float half_width = 3.6;
uniform float foot = 2.6;
uniform float turn = 0.0;
uniform float parapet = 0.42;          // metres the parapet stands above the walk; the merlons half as much again
uniform float flag_up = 2.4;           // height of the flag poles

uniform vec3 gold : source_color = vec3(0.97, 0.76, 0.28);
uniform float line_width = 0.035;
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying float v_rand;
varying vec3 v_np;
varying float v_dist;
varying float v_h;
varying float v_side;
varying float v_fresh;
varying flat float v_kind;
varying flat float v_hh;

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
	v_kind = floor(UV2.y + 0.0001);
	v_hh = fract(UV2.y + 0.0001) * 4.0;
	vec2 c = CUSTOM0.xz;
	float what = CUSTOM0.y;
	vec2 off = VERTEX.xz - c;
	float rnd0 = CUSTOM0.w;
	float u = (-c.y - scroll - f_min) / wave_len;
	float wraps = floor(u);
	float fp = fract(u) * wave_len + f_min;        // metres ahead of him
	float r = h21(vec2(rnd0 * 91.7 + 3.1, wraps * 7.3 + rnd0));
	float ax = abs(c.x) / half_width;

	// the wall: it climbs in whole courses in front of him, runs level under him, and goes back into
	// the ground course by course far behind (where the standing wall takes over)
	float courses = max(floor(crest / 0.58 + 0.5), 1.0);
	float rising = smoothstep(front_len - 0.6, 1.6, fp + 0.5 * abs(c.x) - 0.9 * (r - 0.5));
	float sinking = smoothstep(-back_len, -back_len * 0.62, fp - 0.9 * (r - 0.5));
	float prof = min(rising, sinking);
	float stepped = ceil(prof * courses - 0.02) / courses;
	float k = prof * courses;
	// each course jumps up and settles
	float pop = fract(k);
	float h = crest * mix(prof, stepped, 0.9) + 0.10 * sin(pop * 3.14159) * step(0.01, prof) * step(prof, 0.99);
	h -= 0.10 * step(0.93, r) * step(1.2, length(vec2(c.x, fp)));     // a worn flagstone here and there
	h *= 1.0 - 0.35 * clamp(turn * sign(c.x), 0.0, 1.0) * smoothstep(0.3, 1.0, ax);
	float up = smoothstep(2.6, 0.6, fp) * smoothstep(-back_len, -back_len * 0.7, fp);
	if (what > 0.5) {
		h += parapet * (what > 1.5 && what < 2.5 ? 2.0 : 1.0) * smoothstep(0.55, 1.0, prof);
	}
	h *= amount;
	float show = smoothstep(0.04, 0.3, h);
	float y;
	if (what > 2.5) {
		// pole and flag run up as he goes by
		float pole = flag_up * up * amount;
		y = h + (VERTEX.y / 2.5) * pole - 0.2;
		if (what > 3.5) {
			y = h + pole - (2.5 - VERTEX.y) * smoothstep(0.3, 1.0, up) - 0.2;
			off *= smoothstep(0.35, 1.0, up);
			float wob = sin(TIME * 15.0 - UV.x * 6.0 + rnd0 * 20.0);
			off.x += wob * 0.17 * UV.x;
			y += 0.06 * sin(TIME * 15.0 - UV.x * 6.0) * UV.x;
		}
		show = step(0.05, up);
		off *= show;
		y = mix(-foot, y, show);
	} else {
		off *= show;
		y = mix(-foot, h, VERTEX.y);
	}
	VERTEX = vec3(c.x + off.x, y, -fp + off.y);
	v_np = vec3(c.x, y, c.y) + vec3(off.x, 0.0, off.y);
	v_rand = fract(rnd0 + r);
	v_h = y;
	v_side = abs(NORMAL.x) > 0.5 ? -fp - scroll + off.y : c.x + off.x;
	v_fresh = smoothstep(0.6, front_len, fp);
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

// the badge: a keep with three merlons and a gate; p about -1..1
float badge(vec2 p) {
	float body = step(abs(p.x), 0.72) * step(-0.8, p.y) * step(p.y, 0.35);
	float top = step(abs(p.x), 0.95) * step(0.35, p.y) * step(p.y, 0.62);
	float mer = step(0.62, p.y) * step(p.y, 0.95) * (step(abs(p.x), 0.24) + step(abs(abs(p.x) - 0.74), 0.21));
	float gate = step(abs(p.x), 0.27) * step(p.y, -0.15) + step(length(p - vec2(0.0, -0.15)), 0.27);
	return clamp(body + top + mer, 0.0, 1.0) * (1.0 - clamp(gate, 0.0, 1.0));
}

void fragment() {
	// near the chase camera the flags and the parapet give way
	if (v_dist < 1.2 || (v_kind > 2.5 && v_dist < 5.0)) {
		discard;
	}
	vec3 col = COLOR.rgb;
	vec3 ink = style_ink.rgb;
	float glow = 0.0;
	float far = smoothstep(38.0, 90.0, v_dist);
	float line = 0.0;
	if (v_kind > 2.5 && v_kind < 3.5) {
		// cloth: gold border, the castle badge, a swallow tail or a pointed foot
		vec2 q = UV;
		float cut;
		float border;
		vec2 b;
		if (UV2.x < 0.5) {
			cut = 1.0 - q.x - max(0.0, 0.26 - abs(q.y - 0.5) * 0.52);
			border = min(min(q.y, 1.0 - q.y) * 0.9, cut * 1.6);
			b = (q - vec2(0.33, 0.5)) * vec2(2.1, -1.25) * 2.0;
		} else {
			cut = 1.0 - q.y - max(0.0, abs(q.x - 0.5) * 0.36);
			border = min(min(q.x, 1.0 - q.x) * 0.8, cut * 2.0);
			b = (q - vec2(0.5, 0.42)) * vec2(1.4, -3.4) * 2.0;
		}
		if (cut < 0.0) {
			discard;
		}
		float fold = 0.5 + 0.5 * sin((UV2.x < 0.5 ? q.x * 5.5 - TIME * 7.0 : q.x * 12.0) + v_rand * 20.0);
		col *= 0.84 + 0.22 * step(0.45, fold);
		col = mix(col, gold, step(border, 0.11));
		col = mix(col, gold, badge(b));
		line = step(border, 0.030) + step(abs(border - 0.115), 0.012);
		line *= 1.0 - far;
	} else if (v_kind > 5.5) {
		glow = 0.9;
		float d = min(UV2.x - abs(UV.x), v_hh - abs(UV.y));
		col = mix(col, vec3(1.0, 0.55, 0.12), 1.0 - smoothstep(0.0, UV2.x * 0.8, d));
	} else if (v_kind < 1.5 || v_kind > 3.5) {
		vec2 ed = vec2(UV2.x - abs(UV.x), v_hh - abs(UV.y));
		float edge = min(ed.x, ed.y);
		float fw = fwidth(UV.x) + fwidth(UV.y);
		float fine = 1.0 - clamp(fw / 0.05, 0.0, 1.0);
		if (v_kind < 0.5) {
			// a dressed face: a lit arris along the top, a shaded one below, a few chisel marks
			float wob = (w_noise(v_np * 5.0) - 0.5) * 0.05;
			col = mix(col, col * 1.12 + 0.03, step(v_hh - UV.y, 0.10 + wob) * 0.8);
			col = mix(col, col * vec3(0.76, 0.72, 0.80), step(UV.y + v_hh, 0.10 + wob));
			vec2 m = vec2(UV.x * 1.0 + UV.y * 0.6, UV.y) * vec2(3.0, 9.0) + v_rand * 19.0;
			float mark = step(0.80, w_hash(vec3(floor(m), v_rand))) * step(abs(fract(m.y) - 0.5), 0.13) * step(abs(fract(m.x) - 0.5), 0.34);
			col = mix(col, ink, mark * 0.30 * fine * step(0.13, edge));
		} else if (v_kind < 1.5) {
			col = mix(col, ink, (1.0 - smoothstep(0.010, 0.026, abs(edge - 0.11))) * 0.18 * fine);
		} else if (v_kind < 4.5) {
			// planks: grain along the long side, a knot here and there
			bool lx = UV2.x > v_hh;
			vec2 g = lx ? UV : UV.yx;
			float gr = w_noise(vec3(g.x * 1.3, g.y * 16.0, v_rand * 40.0));
			col *= 0.88 + 0.26 * step(0.42, gr);
			col = mix(col, ink, step(abs(gr - 0.62), 0.03) * 0.5 * fine);
			vec2 kn = g - vec2((v_rand - 0.5) * 2.6, 0.02);
			col = mix(col, ink, step(abs(length(kn * vec2(1.0, 1.8)) - 0.07), 0.016) * 0.5 * fine);
		} else {
			// metal: one hard gleam
			float gl = dot(normalize(VIEW + (VIEW_MATRIX * vec4(0.4, 0.8, 0.3, 0.0)).xyz), normalize(NORMAL));
			col = mix(col, mix(col, vec3(1.0, 0.93, 0.70), 0.28), step(0.90, gl));
			col *= 0.94 + 0.12 * step(0.0, UV.y);
		}
		float w = max(line_width + (w_noise(v_np * 3.0) - 0.5) * 0.02, fw * 0.55);
		w = min(w, min(UV2.x, v_hh) * 0.45);
		line = 1.0 - smoothstep(w * 0.6, w, edge);
		line *= mix(1.0, 0.45, clamp(fw / 0.14, 0.0, 1.0)) * style_ink.a * (1.0 - far);
		if (v_kind < 1.5) {
			line *= 0.85;
			float n1 = w_noise(v_np * vec3(0.33, 0.55, 0.33));
			float n2 = w_noise(v_np * 2.3 + vec3(31.0, 7.0, 13.0));
			col *= 1.0 + (n1 - 0.5) * 0.14 + (n2 - 0.5) * 0.08;
		}
	}
	if (v_kind < 0.5) {
		// the sides are one wall: joints run from cell to cell, anchored to the ground; the first courses are canyon rock
		float row = floor(v_h / 0.58);
		float along = v_side + 0.55 * mod(row, 2.0);
		vec2 j2 = vec2(abs(fract(along / 1.1) - 0.5) * 1.1, abs(fract(v_h / 0.58) - 0.5) * 0.58);
		float joint = max(smoothstep(0.55 - 0.045, 0.55 - 0.02, j2.x), smoothstep(0.29 - 0.045, 0.29 - 0.02, j2.y));
		float id = w_hash(vec3(row, floor(along / 1.1), 3.0));
		vec3 st = mix(COLOR.rgb, vec3(0.45, 0.28, 0.23), step(0.82, id));
		st = mix(st, mix(vec3(0.60, 0.17, 0.075), vec3(0.36, 0.08, 0.045), step(0.6, id)), step(row, 1.0) * step(0.25, id));
		st *= 0.94 + 0.12 * id;
		st = mix(st, st * 1.13 + 0.02, step(0.19, fract(v_h / 0.58) * 0.58 - 0.29));
		col = mix(st, ink, joint * 0.85 * (1.0 - far) * (1.0 - clamp(fwidth(v_h) / 0.16, 0.0, 1.0)));
	}
	col = mix(col, ink, clamp(line, 0.0, 1.0));
	col = mix(col, vec3(1.0, 0.93, 0.78), v_fresh * 0.25 * step(v_kind, 1.5));
	ALBEDO = col * (1.0 - glow);
	ROUGHNESS = mix(1.0, 0.2, far);
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = mix(col * style_shadow_tint.rgb, col, glow);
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
