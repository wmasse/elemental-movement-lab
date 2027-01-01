shader_type spatial;
render_mode ambient_light_disabled, specular_disabled, cull_disabled;
// "Stonebake": Stone Tide as one enormous piece of dough, rolled along under him and baked as it goes by.
// The wave's uniforms and movement are those of scripts/looks/ult_earth/wave.gdshader; the shape is made here:
// VERTEX.x -1..1 across, VERTEX.z 0 (tail) .. 1 (tucked under the nose). Everything drawn on it stands still on the
// ground (`scroll`) and repeats with the period `wave_len`. Model space: -Z is the way it travels, +Y the ground normal.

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

uniform vec3 dough : source_color = vec3(0.98, 0.90, 0.72);
uniform vec3 gold : source_color = vec3(0.95, 0.68, 0.32);
uniform vec3 crust : source_color = vec3(0.82, 0.47, 0.17);
uniform vec3 deep : source_color = vec3(0.55, 0.25, 0.11);
uniform vec3 crumb : source_color = vec3(0.99, 0.88, 0.62);
uniform vec3 flour : source_color = vec3(1.0, 0.96, 0.86);
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying vec3 v_p;          // across (m), height, metres ahead of him
varying vec2 v_s;          // place on the sheet
varying float v_dist;
varying float v_len;       // metres along the sheet round the nose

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

const float NOSE = 0.60;       // where the sheet turns over

// noise that repeats along the way
float drift(vec2 p, float k) {
	float a = p.y / wave_len * 6.2831853;
	float r = wave_len / 6.2831853 * k;
	return w_noise(vec3(p.x * k, cos(a) * r, sin(a) * r));
}

vec3 shape(vec2 s) {
	float R = max(crest * 0.52, 0.45);
	float fp;
	float y;
	float q = clamp((s.y - NOSE) / (1.0 - NOSE), 0.0, 1.0);
	if (s.y < NOSE) {
		fp = mix(-back_len, 0.9, s.y / NOSE);
		y = crest * smoothstep(-back_len, -back_len * 0.55, fp);
	} else {
		float ang = mix(1.5708, -1.75, q);
		fp = 0.9 + R * 1.35 * cos(ang);
		y = crest - R + R * sin(ang) + 0.10 * crest * sin(q * 3.14159);
	}
	// wide at the nose, narrower behind, where the baked loaf takes over
	float w = half_width * mix(0.48, 0.88, smoothstep(-back_len * 0.8, 1.0, fp));
	float a = s.x * 1.5708;
	float x = w * sign(a) * pow(abs(sin(a)), 0.62);
	float dome = pow(max(cos(a), 0.0), 0.50);
	float world = fp + scroll;
	float d = length(vec2(x, fp));
	float free = smoothstep(0.8, 2.4, d);
	// lobes of dough at the front, buns along the back
	float lobe = drift(vec2(x * 1.0, world), 0.75) - 0.5;
	float bun = abs(sin(world / wave_len * 3.14159265 * 9.0));
	y *= 1.0 + free * (0.34 * lobe * smoothstep(-2.0, 1.5, fp) - 0.13 * (1.0 - smoothstep(0.0, 0.45, bun)) * smoothstep(-1.0, -3.0, fp));
	w = 1.0 + free * (0.16 * lobe - 0.07 * (1.0 - smoothstep(0.0, 0.5, bun)) * smoothstep(-1.0, -3.0, fp));
	x *= w;
	fp += q * free * 0.7 * lobe + 0.06 * sin(TIME * 9.0 + x * 2.0) * q;
	// it leans into a turn
	y *= 1.0 - 0.32 * clamp(turn * sign(x), 0.0, 1.0) * smoothstep(0.3, 1.0, abs(x) / half_width);
	y = mix(-0.35, y, dome);
	y = mix(-foot, y, clamp(amount, 0.0, 1.3));
	return vec3(x, y, -fp);
}

void vertex() {
	vec2 s = VERTEX.xz;
	vec3 p = shape(s);
	vec3 dx = shape(s + vec2(0.02, 0.0)) - shape(s - vec2(0.02, 0.0));
	vec3 dz = shape(s + vec2(0.0, 0.008)) - shape(s - vec2(0.0, 0.008));
	vec3 n = cross(dx, dz);
	VERTEX = p;
	NORMAL = normalize(n);
	v_p = vec3(p.x, p.y, -p.z);
	v_s = s;
	v_len = s.y < NOSE ? -p.z : 0.9 + (s.y - NOSE) / (1.0 - NOSE) * crest * 2.0;
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	if (v_dist < 1.2) {
		discard;
	}
	vec3 ink = style_ink.rgb;
	float far = smoothstep(38.0, 90.0, v_dist);
	float world = v_len + scroll;
	vec2 g = vec2(v_p.x, world);
	float px = fwidth(g.x) + fwidth(g.y);
	float fine = 1.0 - clamp(px / 0.12, 0.0, 1.0);
	float n1 = drift(g, 0.9);
	float n2 = drift(g + vec2(7.0, 0.0), 3.0);
	float steep = 1.0 - abs(normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).y);
	// ---- dough
	vec3 raw = dough;
	raw = mix(raw, flour, step(0.56, n1 * 0.7 + n2 * 0.3));
	raw = mix(raw, raw * vec3(0.93, 0.85, 0.80), step(0.60, drift(g + vec2(3.0, 0.0), 1.6)) * 0.8);
	float line = 0.0;
	// bubbles under the skin
	vec2 cell = vec2(0.9, wave_len / floor(wave_len / 0.9));
	vec2 id = floor(g / cell);
	id.y = mod(id.y, floor(wave_len / 0.9));
	vec2 f = (fract(g / cell) - 0.5) * cell;
	float r1 = w_hash(vec3(id, 5.0));
	f -= (vec2(r1, w_hash(vec3(id, 9.0))) - 0.5) * 0.35;
	float bub = length(f) - (0.08 + 0.13 * r1);
	float has = step(0.55, r1);
	raw = mix(raw, flour, step(bub, 0.0) * has);
	line = max(line, step(abs(bub), 0.016 + px * 0.4) * has * step(-0.1, f.x - f.y) * 0.5 * fine);
	// folds rolling over the nose
	float roll = smoothstep(NOSE - 0.02, NOSE + 0.10, v_s.y);
	float fold = abs(fract(world / (wave_len / 14.0) + 0.16 * (n1 - 0.5) + 0.10 * sin(v_p.x * 1.1)) - 0.5) * (wave_len / 14.0);
	raw = mix(raw, raw * vec3(0.88, 0.78, 0.74), step(fold, 0.20) * roll * 0.9);
	line = max(line, step(fold, 0.030 + px * 0.3) * roll * 0.7);
	// ---- bread
	float bun = abs(sin(world / wave_len * 3.14159265 * 9.0));
	float low = smoothstep(0.72, 0.40, v_p.y / max(crest, 0.1));
	vec3 col = mix(crust, deep, 0.45 * step(0.55, n1 * 0.8 + n2 * 0.2));
	col = mix(col, gold, max(step(0.55, low + (n2 - 0.5) * 0.3) * 0.8, step(bun, 0.34 + 0.2 * (n2 - 0.5)) * 0.75));
	col = mix(col, gold, step(0.78, n2) * 0.5);
	float ff = drift(g + vec2(11.0, 0.0), 1.3);
	col = mix(col, flour, max(step(0.84, ff), step(0.66, ff) * step(0.64, drift(g + vec2(5.0, 0.0), 9.0))) * (1.0 - low) * 0.75);
	float bl = 0.0;
	// one cut across every bun
	float sp = wave_len / 9.0;
	vec2 c = vec2(v_p.x, (fract(world / sp) - 0.5) * sp + v_p.x * 0.16);
	float wide = half_width * mix(0.48, 0.88, smoothstep(-back_len * 0.8, 1.0, v_p.z)) * 0.72;
	vec2 k = cut(c, vec2(-wide, 0.0), vec2(wide, 0.0), 0.20);
	float lw = max(0.022, px * 0.7);
	col = mix(col, mix(crumb, gold, step(0.55, n2) * 0.5), step(k.x, 0.0));
	col = mix(col, deep, step(0.0, k.x) * step(k.x, 0.10) * step(0.0, k.y));
	bl = step(abs(k.x), lw) * 0.8;
	bl = max(bl, step(bun, 0.05) * 0.5 * fine);
	// ---- the oven passes over it from under his feet backward
	float ragged = (n1 - 0.5) * 2.4 + (n2 - 0.5) * 0.8;
	float back = -v_p.z + ragged;
	float done = step(1.9, back);
	float warm = step(0.5, back);
	vec3 out_ = mix(raw, mix(raw, gold, 0.75), warm);
	float hot = step(abs(back - 1.9), 0.13);
	out_ = mix(out_, col, done);
	line = mix(line, bl, done);
	out_ = mix(out_, vec3(1.0, 0.45, 0.06), hot);
	out_ = mix(out_, ink, clamp(line, 0.0, 1.0) * (1.0 - far));
	float glow = hot * 0.7;
	ALBEDO = out_ * (1.0 - glow);
	ROUGHNESS = mix(1.0, 0.2, far);
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = mix(out_ * style_shadow_tint.rgb, out_, glow);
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
