shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// "Keepwalker": cut stone, planks, iron and flags, drawn in the Line & Wash style (light() and the wet
// look are those of scripts/looks/earth/earth_rock.gdshader; its uniforms are kept, earth_look.gd sets them).
// Mesh data: mason.gd. UV2.y = kind + half height / 4; kind: 0 stone, 1 top of a stone, 2 dark heart,
// 3 cloth, 4 wood, 5 metal, 6 lit window; +10 / +20 = swings down with the drawbridge (hinge at +z / -z).

global uniform vec4 style_shadow_tint;
global uniform vec4 style_ink;

instance uniform float build = 1.0;
instance uniform float crumble = 0.0;
instance uniform float rise = 2.2;
instance uniform float wet = 0.0;
instance uniform float near = 0.0;     // metres: nothing is drawn closer to the lens than this

uniform vec3 gold : source_color = vec3(0.97, 0.76, 0.28);
uniform float hinge_z = 5.0;           // half length of a ramp (scripts/elements/earth.gd)
uniform float swing = 0.62;            // radians the bridge drops
uniform float line_width = 0.035;
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying float v_rand;
varying float v_flash;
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

void vertex() {
	float code = floor(UV2.y + 0.0001);
	float side = code >= 20.0 ? -1.0 : 1.0;
	float hinged = step(9.5, code);
	v_kind = mod(code, 10.0);
	v_hh = fract(UV2.y + 0.0001) * 4.0;
	v_np = VERTEX;
	v_rand = CUSTOM0.w;
	float delay = mix(COLOR.a, 0.2, hinged);
	float x = clamp((build - delay * 0.4) / 0.4, 0.0, 1.0);
	float xm = x - 1.0;
	float e = 1.0 + 2.9 * xm * xm * xm + 1.9 * xm * xm;
	if (hinged > 0.5) {
		// the bridge falls, hits, and jumps once on its chains
		float f = clamp(build / 0.55, 0.0, 1.0);
		float ang = swing * (1.0 - f * f) + 0.05 * step(0.55, build) * abs(sin((build - 0.55) * 14.0)) * (1.0 - smoothstep(0.55, 1.0, build));
		vec3 h = vec3(0.0, 0.0, hinge_z * side);
		float a = ang * side * COLOR.a;
		VERTEX = h + rotate_about(VERTEX - h, vec3(1.0, 0.0, 0.0), a);
		NORMAL = rotate_about(NORMAL, vec3(1.0, 0.0, 0.0), a);
		e = 1.0;
	} else if (v_kind > 2.5 && v_kind < 3.5) {
		// the flag runs up its pole last of all, and then it flies
		VERTEX.y -= (1.0 - x) * (1.0 - UV2.x) * 1.1;
		VERTEX = mix(CUSTOM0.xyz, VERTEX, smoothstep(0.0, 0.6, x));
		float wob = sin(TIME * 7.0 - UV.x * 5.5 + v_rand * 20.0) * 0.14 * UV.x + sin(TIME * 11.0 - UV.x * 9.0) * 0.04 * UV.x;
		if (UV2.x > 0.5) {
			VERTEX += normalize(vec3(CUSTOM0.x, 0.0, CUSTOM0.z) + 0.001) * max(sin(TIME * 2.6 - UV.y * 3.0 + v_rand * 20.0) * 0.06 * UV.y, -0.01);
		}
		if (UV2.x < 0.5) {
			VERTEX.xz += vec2(0.7, -0.7) * wob;
			VERTEX.y -= 0.10 * UV.x * UV.x + 0.03 * sin(TIME * 7.0 - UV.x * 5.5);
		}
		e = 1.0;
	} else {
		VERTEX.y -= (1.0 - e) * rise;
		if (v_kind > 4.5 && x <= 0.0) {
			VERTEX = CUSTOM0.xyz;       // poles wait until there is a wall to stand on
		}
	}
	float since = (build - (delay * 0.4 + 0.4)) / 0.14;
	v_flash = since < 0.0 ? 0.0 : 0.45 * (1.0 - clamp(since, 0.0, 1.0));
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);

	if (crumble > 0.0) {
		vec3 world_up = normalize(vec3(0.0, 1.0, 0.0) * mat3(MODEL_MATRIX));
		vec3 c = CUSTOM0.xyz;
		float r = CUSTOM0.w;
		float t = clamp(crumble * 1.3 - r * 0.3, 0.0, 1.0);
		vec3 away = normalize(vec3(c.x, 0.0, c.z) + vec3(0.013, 0.0, 0.007));
		vec3 hinge = normalize(cross(world_up, away) + vec3(0.002, 0.001, 0.003));
		float ang = t * (0.8 + r * 2.0);
		float shrink = 1.0 - smoothstep(0.5, 1.0, t);
		if (v_kind > 1.5 && v_kind < 2.5) {
			shrink = 1.0 - smoothstep(0.0, 0.2, crumble);
		}
		vec3 p = rotate_about(VERTEX - c, hinge, ang) * shrink;
		NORMAL = rotate_about(NORMAL, hinge, ang);
		VERTEX = c + p + away * t * (0.6 + r * 1.9) + world_up * (1.8 * t - 8.5 * t * t);
	}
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
	if (v_dist < near) {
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
	if (wet > 0.001 && (v_kind < 1.5 || v_kind > 3.5) && v_kind < 4.5) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float pn = w_noise(v_np * 1.3 + 5.0) * 0.6 + w_noise(v_np * 4.1) * 0.4;
		float soaked = smoothstep(0.0, 0.05, wet * 1.25 - pn);
		col = mix(col, col * vec3(0.42, 0.42, 0.55), soaked);
		if (v_kind > 0.5) {
			vec2 q = wp.xz * 0.9 + normalize(CAMERA_POSITION_WORLD - wp).xz * 1.1;
			float sh = w_noise(vec3(q.x, 3.0, q.y * 0.55 + TIME * 0.06));
			col = mix(col, vec3(0.42, 0.50, 0.66), step(0.56, sh) * soaked * 0.55);
			col = mix(col, vec3(0.80, 0.88, 0.96), step(0.72, sh) * soaked * 0.8);
		} else {
			float run = w_noise(vec3(v_np.x * 5.0, v_np.y * 0.5 + TIME * 0.5, v_np.z * 5.0));
			col = mix(col, vec3(0.45, 0.55, 0.72), step(0.77, run) * soaked * 0.6 * (1.0 - smoothstep(15.0, 40.0, v_dist)));
		}
	}
	col = mix(col, ink, clamp(line, 0.0, 1.0));
	col = mix(col, vec3(1.0, 0.93, 0.78), v_flash * 0.6 * step(v_kind, 1.5));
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
