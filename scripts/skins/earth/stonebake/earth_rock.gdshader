shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// "Stonebake": bread, brick, board and fire, drawn in the Line & Wash style (light() and the wet look are those of
// scripts/looks/earth/earth_rock.gdshader; its uniforms are kept, earth_look.gd sets them).
// Mesh data: bakery.gd. Kind (UV2.y): 0 loaf, 1 flat top of something, 2 dark, 3 steam, 4 wood, 5 iron, 6 fire, 7 brick;
// +10 / +20 = shoved up out of the ground with the ramp (low end at +z / -z).

global uniform vec4 style_shadow_tint;
global uniform vec4 style_ink;

instance uniform float build = 1.0;
instance uniform float crumble = 0.0;
instance uniform float rise = 2.2;
instance uniform float wet = 0.0;

uniform vec3 dough : source_color = vec3(1.0, 0.87, 0.60);
uniform vec3 gold : source_color = vec3(0.95, 0.68, 0.32);
uniform vec3 crust : source_color = vec3(0.82, 0.47, 0.17);
uniform vec3 deep : source_color = vec3(0.55, 0.25, 0.11);
uniform vec3 crumb : source_color = vec3(0.99, 0.88, 0.62);
uniform vec3 flour : source_color = vec3(1.0, 0.94, 0.80);
uniform float line_width = 0.035;
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying float v_rand;
varying float v_bake;
varying vec3 v_np;
varying float v_dist;
varying flat float v_kind;
varying flat float v_hh;

vec3 rotate_about(vec3 p, vec3 k, float a) {
	return p * cos(a) + cross(k, p) * sin(a) + k * dot(k, p) * (1.0 - cos(a));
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


// a score that opened in the oven, from a to b, `w` half wide in its middle: x = distance (negative inside), y = side (+ the ear)
vec2 cut(vec2 p, vec2 a, vec2 b, float w) {
	vec2 d = b - a;
	float l = length(d);
	d /= l;
	vec2 q = p - a;
	float t = clamp(dot(q, d) / l, 0.0, 1.0);
	float s = dot(q, vec2(-d.y, d.x));
	float ww = w * pow(max(sin(t * 3.14159), 0.0), 0.7);
	float end = max(-dot(q, d), dot(q, d) - l);
	return vec2(max(abs(s) - ww, end), s);
}

vec2 nearer(vec2 a, vec2 b) {
	return a.x < b.x ? a : b;
}

void vertex() {
	float code = floor(UV2.y + 0.0001);
	float side = code >= 20.0 ? -1.0 : 1.0;
	float slid = step(9.5, code);
	v_kind = mod(code, 10.0);
	v_hh = fract(UV2.y + 0.0001) * 4.0;
	v_np = VERTEX;
	v_rand = CUSTOM0.w;
	float delay = COLOR.a;
	float x = clamp((build - delay * 0.4) / 0.4, 0.0, 1.0);
	float xm = x - 1.0;
	float e = 1.0 + 2.9 * xm * xm * xm + 1.9 * xm * xm;
	// pale dough first; it takes colour while it settles
	v_bake = smoothstep(delay * 0.4 + 0.10, delay * 0.4 + 0.50, build);
	if (v_kind > 2.5 && v_kind < 3.5) {
		// steam: a strip that faces the viewer and sways
		float h = fract(UV2.y + 0.0001) * 10.0;
		float k = UV.y;
		vec3 right = normalize((vec4(INV_VIEW_MATRIX[0].xyz, 0.0) * MODEL_MATRIX).xyz);
		vec3 up = normalize((vec4(0.0, 1.0, 0.0, 0.0) * MODEL_MATRIX).xyz);
		float on = step(0.98, build) * step(crumble, 0.001);
		float sway = sin(k * 13.0 - TIME * 2.2 + v_rand * 20.0) * (0.06 + 0.13 * k);
		VERTEX += (up * k * h + right * (sway + UV.x * UV2.x)) * on;
		e = 1.0;
	} else if (slid > 0.5) {
		// shoved up the slope, out of the ground, in one push
		float f = clamp(build / 0.55, 0.0, 1.0);
		float push = (1.0 - f) * (1.0 - f);
		float knock = 0.05 * step(0.55, build) * sin((build - 0.55) * 26.0) * (1.0 - smoothstep(0.55, 1.0, build));
		VERTEX.z += side * (push * 8.5 - knock * 3.0);
		v_bake = smoothstep(0.25, 0.95, build + 0.35 * (v_np.z * side / 5.0));
		if (v_kind < 0.5) {
			VERTEX.y += 0.05 * sin(build * 3.14159) * sin(v_np.z * 1.4 - build * 9.0);
		}
		e = 1.0;
	} else {
		VERTEX.y -= (1.0 - e) * rise;
		if (v_kind < 0.5) {
			// it rises like dough: flat and narrow, then over-full, then itself
			vec3 o = CUSTOM0.xyz - vec3(0.0, (1.0 - e) * rise, 0.0);
			float fat = e - 1.0;
			VERTEX = o + (VERTEX - o) * vec3(mix(0.78, 1.0, x) + fat * 0.35, mix(0.30, 1.0, x) - fat * 0.30, mix(0.78, 1.0, x) + fat * 0.35);
		}
	}
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);

	if (crumble > 0.0) {
		vec3 world_up = normalize(vec3(0.0, 1.0, 0.0) * mat3(MODEL_MATRIX));
		vec3 c = CUSTOM0.xyz;
		float r = CUSTOM0.w;
		float t = clamp(crumble * 1.3 - r * 0.3, 0.0, 1.0);
		vec3 away = normalize(vec3(c.x, 0.0, c.z) + vec3(r - 0.5, 0.0, 0.37 - r) * 0.3 + vec3(0.013, 0.0, 0.007));
		vec3 hinge = normalize(cross(world_up, away) + vec3(0.002, 0.001, 0.003));
		float ang = t * (0.8 + r * 2.0);
		float shrink = 1.0 - smoothstep(0.35 * step(0.5, v_kind) + 0.10, 1.0, t);
		if (v_kind > 1.5 && v_kind < 2.5 || v_kind > 5.5 && v_kind < 6.5) {
			shrink = 1.0 - smoothstep(0.0, 0.2, crumble);
		}
		vec3 p = rotate_about(VERTEX - c, hinge, ang) * shrink;
		NORMAL = rotate_about(NORMAL, hinge, ang);
		VERTEX = c + p + away * t * (0.6 + r * 1.9) + world_up * (1.8 * t - 8.5 * t * t);
	}
}

void fragment() {
	vec3 col = COLOR.rgb;
	vec3 ink = style_ink.rgb;
	float glow = 0.0;
	float far = smoothstep(38.0, 90.0, v_dist);
	float line = 0.0;
	float fw = fwidth(UV.x) + fwidth(UV.y);
	if (v_kind < 0.5) {
		// ---- a loaf
		float pattern = floor(UV2.x + 0.0001);
		vec2 half_ = vec2(fract(UV2.x + 0.0001), fract(UV2.y + 0.0001)) * 16.0;
		vec2 p = UV * half_;
		float size = min(half_.x, half_.y);
		float h = COLOR.r;
		float px = fwidth(p.x) + fwidth(p.y);
		float fine = 1.0 - clamp(px / 0.10, 0.0, 1.0);
		float n1 = w_noise(v_np * 1.1 + v_rand * 30.0);
		float n2 = w_noise(v_np * vec3(4.0, 7.0, 4.0) + v_rand * 9.0);
		// washes laid one over the other: pale at the waist, golden, then deep on the shoulders and the foot
		float heat = h + (n1 - 0.5) * 0.34;
		vec3 top = mix(crust, deep, 0.25 * COLOR.g);
		col = mix(gold, top, smoothstep(0.38, 0.42, heat));
		col = mix(col, mix(top, deep, 0.55), smoothstep(0.80, 0.84, heat + (n2 - 0.5) * 0.10));
		col = mix(col, deep, smoothstep(0.24, 0.20, heat));
		col *= 0.95 + 0.10 * step(0.5, n2);
		// blisters
		col = mix(col, gold, step(0.80, n2) * step(0.35, h) * 0.55);
		float topside = smoothstep(0.52, 0.60, h);
		// flour: rings of the proving basket, or a dusting
		float fl;
		if (pattern > 0.5 && pattern < 1.5) {
			float r = length(UV) * size;
			fl = step(0.52, fract(r / (size * 0.15) + 0.10 * (n1 - 0.5))) * step(0.30, n2 + 0.20) * step(0.22 * size, r);
		} else {
			// a shake of flour: a few soft patches, broken into grains at their edge
			float ff = w_noise(v_np * vec3(1.5, 1.1, 1.5) + 7.0 + v_rand * 11.0) + 0.10 * h;
			fl = max(step(0.86, ff), step(0.70, ff) * step(0.66, w_noise(v_np * 11.0)));
		}
		fl *= topside * step(0.03, COLOR.b) * (0.35 + 0.65 * COLOR.b);
		col = mix(col, flour, fl * 0.72);
		// the cuts
		vec2 c = vec2(9.0, 0.0);
		float w = size * 0.105;
		if (pattern > 0.5 && pattern < 1.5) {
			float s = size * 0.60;
			float g = size * 0.22;
			c = cut(p, vec2(-s, -g), vec2(s, -g), w * 0.85);
			c = nearer(c, cut(p, vec2(-s, g), vec2(s, g), w * 0.85));
			c = nearer(c, cut(p, vec2(-g, -s), vec2(-g, s), w * 0.85));
			c = nearer(c, cut(p, vec2(g, -s), vec2(g, s), w * 0.85));
		} else if (pattern > 1.5 && pattern < 2.5) {
			// slashes across, slanting
			float sp = half_.y * 0.62;
			float cnt = floor(half_.x * 0.86 / sp);
			float i = clamp(floor((p.x - p.y * 0.35) / sp + 0.5), -cnt, cnt);
			vec2 m = vec2(i * sp, 0.0);
			vec2 d = normalize(vec2(0.35, 1.0)) * half_.y * (0.70 - 0.12 * abs(i) / max(cnt, 1.0));
			c = cut(p, m - d, m + d, half_.y * 0.13);
		} else if (pattern > 2.5 && pattern < 3.5) {
			// a long stem and leaves, cut with the tip of the blade
			c = cut(p, vec2(-half_.x * 0.78, 0.0), vec2(half_.x * 0.78, 0.0), w * 0.75);
			float sp = half_.y * 0.55;
			float i = floor(p.x / sp + 0.5);
			float s = p.y > 0.0 ? 1.0 : -1.0;
			float lim = step(abs(i) * sp, half_.x * 0.62);
			if (lim > 0.5) {
				vec2 m = vec2(i * sp - 0.10 * sp, s * half_.y * 0.17);
				c = nearer(c, cut(p, m, m + vec2(0.45 * sp, s * half_.y * 0.46), w * 0.62));
			}
		}
		c.x = mix(9.0, c.x, step(0.5, topside));
		float pale = step(c.x, 0.0);
		vec3 inside = mix(crumb, gold, step(0.55, w_noise(v_np * 6.0)) * 0.45);
		inside = mix(inside, gold * 0.92, step(-0.4 * w, c.x) * step(0.0, -c.y));
		col = mix(col, inside, pale);
		float lw = max(0.022, px * 0.7);
		// the ear: dark and thick on one side, a hair on the other
		float ear = step(0.0, c.x) * step(c.x, (c.y > 0.0 ? 0.075 : 0.0) * (0.5 + size * 0.5));
		col = mix(col, deep, ear);
		line = step(abs(c.x), lw) * (0.35 + 0.55 * fine);
		// seeds
		if (pattern > 3.5) {
			vec2 q = p * 5.2;
			vec2 id = floor(q);
			vec2 f = fract(q) - 0.5;
			float r1 = w_hash(vec3(id, 3.0 + v_rand));
			float an = r1 * 6.283;
			f -= vec2(cos(an), sin(an)) * 0.18;
			f = vec2(f.x * cos(an) - f.y * sin(an), f.x * sin(an) + f.y * cos(an));
			float sd = length(f * vec2(1.0, 2.0)) - 0.22;
			float on = step(0.25, r1) * step(0.62, h);
			col = mix(col, crumb, step(sd, 0.0) * on);
			line = max(line, step(abs(sd), 0.05) * on * 0.7 * fine);
		}
		// before the oven
		vec3 raw = dough * (0.97 + 0.05 * step(0.5, n1));
		raw = mix(raw, flour, step(0.60, n2) * topside);
		raw = mix(raw, raw * vec3(0.88, 0.80, 0.78), smoothstep(0.34, 0.30, heat));
		float done = smoothstep(0.0, 0.25, v_bake * 1.25 - 0.45 * n1 * (1.0 - v_bake) - 0.35 * (1.0 - h));
		col = mix(mix(raw, gold, step(0.02, done) * 0.8), col, done);
		line *= done;
		line *= 1.0 - far;
	} else if (v_kind > 2.5 && v_kind < 3.5) {
		// ---- steam: a curl that climbs its strip and is gone
		float at = fract(TIME * 0.42 + v_rand);
		float k = (UV.y - at * 1.8 + 0.8) / 0.8;
		float w = sin(clamp(k, 0.0, 1.0) * 3.14159) * (1.0 - 0.5 * at);
		if (abs(UV.x) > w || v_dist < 4.5 || v_dist > 55.0 || crumble > 0.0 || build < 0.98) {
			discard;
		}
		col = mix(col, col * vec3(0.88, 0.82, 0.86), step(0.25, UV.x));      // (the line round it is the one the game draws)
		glow = 0.6;
	} else if (v_kind > 5.5 && v_kind < 6.5) {
		// ---- fire in the hearth
		float x = UV.x * 3.2 + v_rand * 9.0;
		float y = UV.y + v_hh;
		float f1 = w_noise(vec3(x, y * 2.0 - TIME * 2.6, 1.0)) * 0.9 + 0.35 - y / (v_hh * 2.0) * 1.1;
		col = vec3(0.50, 0.07, 0.02);
		col = mix(col, vec3(1.0, 0.24, 0.02), step(0.10, f1));
		col = mix(col, vec3(1.0, 0.55, 0.08), step(0.34, f1));
		col = mix(col, vec3(1.0, 0.86, 0.42), step(0.60, f1));
		glow = 0.95;
	} else if (v_kind < 1.5 || v_kind > 3.5) {
		vec2 ed = vec2(UV2.x - abs(UV.x), v_hh - abs(UV.y));
		float edge = min(ed.x, ed.y);
		float fine = 1.0 - clamp(fw / 0.05, 0.0, 1.0);
		if (v_kind > 6.5) {
			// brick: a lit edge, a few pits, soot toward the fire
			float wob = (w_noise(v_np * 6.0) - 0.5) * 0.04;
			col = mix(col, col * 1.14 + 0.02, step(v_hh - UV.y, 0.06 + wob) * 0.8);
			col = mix(col, col * vec3(0.76, 0.70, 0.78), step(UV.y + v_hh, 0.07 + wob));
			vec2 m = UV * vec2(7.0, 9.0) + v_rand * 19.0;
			float pit = step(0.84, w_hash(vec3(floor(m), v_rand))) * step(length(fract(m) - 0.5), 0.20);
			col = mix(col, ink, pit * 0.35 * fine * step(0.08, edge));
		} else if (v_kind > 3.5 && v_kind < 4.5) {
			// wood: on a board along its longer side, on something turned along its axis
			bool turned = v_hh > 3.5;
			vec2 g = turned ? vec2(UV.x, UV.y * 0.8) : (UV2.x > v_hh ? UV : UV.yx);
			float gr = turned ? w_noise(vec3(g.x * 0.9, cos(UV.y) * 6.0, sin(UV.y) * 6.0)) : w_noise(vec3(g.x * 1.3, g.y * 13.0, v_rand * 40.0));
			col *= 0.86 + 0.26 * step(0.42, gr);
			col = mix(col, ink, step(abs(gr - 0.62), 0.03) * 0.45 * fine);
			if (turned) {
				edge = 9.0;
				col = mix(col, flour, step(0.60, w_noise(vec3(UV.x * 0.8, cos(UV.y) * 2.2, sin(UV.y) * 2.2) + 4.0)) * 0.75);
			}
		} else if (v_kind > 4.5) {
			float gl = dot(normalize(VIEW + (VIEW_MATRIX * vec4(0.4, 0.8, 0.3, 0.0)).xyz), normalize(NORMAL));
			col = mix(col, vec3(0.75, 0.72, 0.85), 0.5 * step(0.90, gl));
		}
		if (v_hh > 3.5) {
			edge = 9.0;
		}
		float w = max(line_width + (w_noise(v_np * 3.0) - 0.5) * 0.02, fw * 0.55);
		w = min(w, min(UV2.x, v_hh) * 0.45);
		line = 1.0 - smoothstep(w * 0.6, w, edge);
		line *= mix(1.0, 0.45, clamp(fw / 0.14, 0.0, 1.0)) * style_ink.a * (1.0 - far) * 0.9;
		float n1 = w_noise(v_np * vec3(0.33, 0.55, 0.33));
		col *= 1.0 + (n1 - 0.5) * 0.16;
	}
	if (wet > 0.001 && (v_kind < 2.5 || v_kind > 3.5) && v_kind < 5.5 || wet > 0.001 && v_kind > 6.5) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float pn = w_noise(v_np * 1.3 + 5.0) * 0.6 + w_noise(v_np * 4.1) * 0.4;
		float soaked = smoothstep(0.0, 0.05, wet * 1.25 - pn);
		col = mix(col, col * vec3(0.48, 0.46, 0.55), soaked);
		vec2 q = wp.xz * 0.9 + normalize(CAMERA_POSITION_WORLD - wp).xz * 1.1;
		float sh = w_noise(vec3(q.x, 3.0 + wp.y * 0.8, q.y * 0.55 + TIME * 0.06));
		col = mix(col, vec3(0.42, 0.50, 0.66), step(0.60, sh) * soaked * 0.5);
		col = mix(col, vec3(0.80, 0.88, 0.96), step(0.76, sh) * soaked * 0.8);
	}
	col = mix(col, ink, clamp(line, 0.0, 1.0));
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
