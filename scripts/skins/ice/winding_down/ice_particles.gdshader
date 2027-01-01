shader_type spatial;
// Every small ice effect in one draw call: drawn shapes on quads placed by ice_fx.gd.
// INSTANCE_CUSTOM: x kind, y seed, z age 0..1, w variant.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_DEEP = vec3(0.030, 0.200, 0.600);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_SNOW = vec3(0.940, 0.970, 1.000);
const vec3 C_SNOW_SH = vec3(0.560, 0.620, 0.940);

varying vec4 cd;
varying vec2 q;

void vertex() {
	cd = INSTANCE_CUSTOM;
	q = VERTEX.xy;
}

float band(float x, float e, float w) {
	return smoothstep(e - w, e + w, x);
}

void fragment() {
	float kind = cd.x;
	float seed = cd.y;
	float age = cd.z;
	vec3 col = C_SNOW;
	float a = 0.0;
	if (kind < 0.5) {
		// puff: a little drawn cloud, lit top / violet-blue underside, erodes apart
		float d = length(q) - 0.48;
		for (int i = 0; i < 4; i++) {
			float ang = seed * 6.283 + float(i) * 1.9;
			vec2 c = 0.36 * vec2(cos(ang), sin(ang));
			d = min(d, length(q - c) - (0.27 + 0.1 * fract(seed * 7.3 + float(i) * 0.37)));
		}
		d += age * age * 0.6;
		// variant 1 is mist: a feathered edge instead of a drawn one
		a = 1.0 - smoothstep(-0.03 - cd.w * 0.3, 0.03, d);
		float lit = band(q.y * 0.8 + q.x * 0.25 + 0.1 * sin(q.x * 7.0 + seed * 10.0), -0.12, 0.03);
		col = mix(C_SNOW_SH, C_SNOW, lit);
		// mist keeps a deeper blue-violet underside, or it disappears against pale sand
		lit = band(q.y * 0.8 + q.x * 0.25 + 0.1 * sin(q.x * 7.0 + seed * 10.0), 0.12, 0.2);
		col = mix(col, mix(mix(C_SNOW_SH, C_VIOLET, 0.22), mix(C_FROST, C_SNOW, 0.5), lit), cd.w);
		a *= mix(0.9, 0.68, cd.w) * (1.0 - smoothstep(mix(0.75, 0.35, cd.w), 1.0, age)) * smoothstep(0.0, 0.12 * cd.w + 0.001, age);
	} else if (kind < 1.5) {
		// sparkle: four-point glint that blinks once
		float s = max(sin(age * 3.14159), 0.02);
		vec2 p2 = abs(q) / s;
		float d = pow(p2.x, 0.55) + pow(p2.y, 0.55);
		a = 1.0 - smoothstep(0.85, 1.0, d);
		col = mix(vec3(1.0), C_MINT, smoothstep(0.3, 0.9, d));
	} else if (kind < 2.5) {
		// shard: a faceted chip of ice
		float d = -1.0;
		for (int i = 0; i < 5; i++) {
			float ang = float(i) * 1.2566 + seed * 6.283 + sin(seed * 40.0 + float(i)) * 0.4;
			float hh = 0.3 + 0.55 * fract(seed * 13.7 + float(i) * 0.61);
			d = max(d, dot(q, vec2(cos(ang), sin(ang))) - hh);
		}
		a = 1.0 - smoothstep(-0.03, 0.02, d);
		float fa = seed * 20.0;
		float facet = band(dot(q, vec2(cos(fa), sin(fa))), 0.0, 0.02);
		vec3 dark = mix(C_CYAN, C_VIOLET, step(0.5, fract(seed * 5.3)) * 0.7);
		col = mix(dark, C_FROST, facet);
		col = mix(col, C_SNOW, smoothstep(-0.16, -0.08, d));
		a *= 1.0 - smoothstep(0.7, 1.0, age);
	} else if (kind < 3.5) {
		// streak: speed line (variant 0, fat head, fine tail) or skate wake (variant 1)
		float t = q.x * 0.5 + 0.5;
		float prof = mix(pow(t, 1.6) * smoothstep(0.0, 0.12, 1.0 - t), smoothstep(0.0, 0.1, t) * smoothstep(0.0, 0.1, 1.0 - t), cd.w);
		a = 1.0 - smoothstep(prof * 0.55, prof, abs(q.y));
		a *= step(0.001, prof);
		col = mix(mix(C_CYAN, C_MINT, 0.5), C_SNOW, mix(t * t, 0.8, cd.w));
		col = mix(col, C_SNOW, (1.0 - smoothstep(0.0, prof * 0.4, abs(q.y))) * 0.8);
		// erodes from the tail forward
		a *= mix(band(t, age * 0.95, 0.04), 1.0 - age * age, cd.w) * mix(0.9, 0.7, cd.w);
	} else if (kind < 4.5) {
		// drop: meltwater falling, head leads
		vec2 c = q - vec2(0.45, 0.0);
		float d = length(c) - 0.42;
		float tail = abs(q.y) - 0.42 * smoothstep(-1.0, 0.45, q.x);
		d = min(d, max(tail, q.x - 0.45));
		a = 1.0 - smoothstep(-0.04, 0.03, d);
		col = mix(C_DEEP, C_CYAN, band(q.y, -0.05, 0.05));
		col = mix(col, C_SNOW, 1.0 - smoothstep(0.08, 0.14, length(c - vec2(0.05, 0.14))));
		a *= 0.9 * (1.0 - smoothstep(0.8, 1.0, age));
	} else if (kind < 5.5) {
		// ring: frost shock running along the ground, with spiky leading edge
		float rr = length(q);
		float e = 1.0 - (1.0 - age) * (1.0 - age) * (1.0 - age);
		float rad = mix(0.15, 0.9, e);
		float ang = atan(q.y, q.x);
		float spike = 0.5 + 0.5 * sin(ang * 17.0 + seed * 20.0) * sin(ang * 5.0 + seed * 7.0);
		// variant 1: a ring of cold air standing in the open, drawn heavier so it reads over the ice
		float th = mix(0.16, 0.03, age) * (1.0 + cd.w * 0.9);
		float outer = rad + th * (0.35 + spike * 0.9);
		float inner = rad - th * 0.5;
		a = band(rr, inner, 0.012) * (1.0 - band(rr, outer, 0.012));
		col = mix(C_SNOW, mix(C_MINT, C_CYAN, 0.5), smoothstep(inner, outer, rr) * 0.9);
		col = mix(col, C_SNOW, cd.w * 0.5);
		a *= (1.0 - age * age) * 0.9;
	} else if (kind > 6.5) {
		// "Winding Down": a music note, rocking as it drifts up
		float w = sin(age * 9.0 + seed * 6.283) * 0.35;
		vec2 n = mat2(vec2(cos(w), sin(w)), vec2(-sin(w), cos(w))) * q * 1.15;
		float two = step(0.5, fract(seed * 9.1));
		vec2 h0 = n - vec2(-0.30 * two - 0.1 * (1.0 - two), -0.52);
		float d = length(mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * h0 * vec2(1.0, 1.45)) - 0.27;
		vec2 h1 = n - vec2(0.42, -0.40);
		d = min(d, mix(9.0, length(mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * h1 * vec2(1.0, 1.45)) - 0.27, two));
		float sx = -0.30 * two - 0.1 * (1.0 - two) + 0.21;
		d = min(d, max(abs(n.x - sx) - 0.055, abs(n.y - 0.08) - 0.60));
		d = min(d, mix(max(abs(n.x - sx - 0.2 * (0.68 - n.y)) - 0.11, abs(n.y - 0.48) - 0.20), 9.0, two));
		d = min(d, mix(9.0, max(abs(n.x - 0.63) - 0.055, abs(n.y - 0.16) - 0.56), two));
		d = min(d, mix(9.0, max(abs(n.y - 0.62 - (n.x - 0.2) * 0.14) - 0.11, abs(n.x - 0.27) - 0.41), two));
		a = 1.0 - smoothstep(0.04, 0.085, d);
		col = mix(mix(C_MINT, C_VIOLET, step(0.55, fract(seed * 3.7))), C_DEEP * 0.25, smoothstep(-0.03, 0.02, d));
		a *= smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.75, 1.0, age));
	} else {
		// wisp: soft tongue of mist
		float d = length(vec2(q.x, q.y * 1.7 + 0.3 * sin(q.x * 4.0 + seed * 9.0)));
		a = (1.0 - smoothstep(0.45, 1.0, d)) * 0.6 * sin(age * 3.14159);
		col = mix(C_SNOW_SH, C_SNOW, band(q.y, -0.1, 0.25));
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
