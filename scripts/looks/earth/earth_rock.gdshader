shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
// EARTH rock: hex column clusters drawn in the Line & Wash style.
// Lighting copies scripts/style/wash.gdshaderinc (same bands, same global shadow tint and
// ink colour) so built rock sits in the world like every other wash; on top of that it
// takes per-vertex colours, draws canyon strata, cracks and column edge lines, and
// animates the assemble / crumble. One mesh per built piece. Per-vertex data
// (see earth_mesh.gd):
//   COLOR.rgb  flat wash colour (linear)      COLOR.a   assemble delay 0..1
//   UV.x       signed distance across a face  UV.y      height in metres (strata)
//   UV2.x      half width of the face         UV2.y     0 side, 1 top cap, 2 dark core
//   CUSTOM0    xyz centre of the chunk this vertex belongs to (model space), w random 0..1
// Animation is driven by per-instance values so every piece shares one material.

global uniform vec4 style_shadow_tint;
global uniform vec4 style_ink;

instance uniform float build = 1.0;    // 0..1: columns rise and lock in, staggered
instance uniform float crumble = 0.0;  // 0..1: chunks tip over, drop and shrink away
instance uniform float rise = 2.2;     // metres a column starts below its final place
instance uniform float wet = 0.0;      // 0..1: water on it, dark and shining until it has dried

uniform vec3 band_cream : source_color = vec3(0.95, 0.80, 0.56);
uniform vec3 band_rose : source_color = vec3(0.86, 0.55, 0.52);
uniform vec3 band_teal : source_color = vec3(0.30, 0.62, 0.58);
uniform float line_width = 0.04;
uniform float band_mid = 0.5;
uniform float band_edge = 0.45;
uniform float band_soft = 0.035;
uniform float edge_dark = 0.1;

varying float v_rand;
varying float v_flash;
varying vec3 v_np;
varying float v_dist;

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
	v_np = VERTEX;
	v_rand = CUSTOM0.w;
	// Everything below is in the piece's own space; its Y axis is the way it grows.
	float delay = COLOR.a;
	// Each column takes 40 % of the build to rise; the last one locks at build 0.8.
	float x = clamp((build - delay * 0.4) / 0.4, 0.0, 1.0);
	float xm = x - 1.0;
	// Back-out ease: shoots past its place, then settles (overshoot ~10 % of `rise`).
	float e = 1.0 + 2.9 * xm * xm * xm + 1.9 * xm * xm;
	VERTEX.y -= (1.0 - e) * rise;
	// Fresh rock: a little pale while it moves, one bright beat as it locks, then it cools
	// smoothly to its own colour (ends exactly at build 1: no pop).
	float since = (build - (delay * 0.4 + 0.4)) / 0.14;
	v_flash = since < 0.0 ? 0.0 : 0.5 * (1.0 - clamp(since, 0.0, 1.0));
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);

	if (crumble > 0.0) {
		vec3 world_up = normalize(vec3(0.0, 1.0, 0.0) * mat3(MODEL_MATRIX));   // in piece space
		vec3 c = CUSTOM0.xyz;
		c.y -= (1.0 - e) * rise;
		float r = CUSTOM0.w;
		float t = clamp(crumble * 1.3 - r * 0.3, 0.0, 1.0);
		vec3 away = normalize(vec3(c.x, 0.0, c.z) + vec3(0.013, 0.0, 0.007));
		vec3 hinge = normalize(cross(world_up, away) + vec3(0.002, 0.001, 0.003));
		float ang = t * (0.5 + r * 1.3);
		float shrink = 1.0 - smoothstep(0.5, 1.0, t);
		if (UV2.y > 1.5) {
			shrink = 1.0 - smoothstep(0.0, 0.2, crumble);   // the dark heart just vanishes
		}
		vec3 p = rotate_about(VERTEX - c, hinge, ang) * shrink;
		NORMAL = rotate_about(NORMAL, hinge, ang);
		VERTEX = c + p + away * t * (0.6 + r * 1.6) + world_up * (1.8 * t - 8.5 * t * t);
	}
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
	float h = UV.y;
	if (kind < 0.5) {
		// Canyon strata: layers run through the whole cluster, nudged per column.
		float hh = h + sin(UV.x * 4.0 + v_rand * 31.0) * 0.035;
		col = mix(col, band_cream, band(hh * 0.37 + 0.12, 0.17) * 0.42);
		col = mix(col, band_rose, band(hh * 0.23 + 0.56, 0.13) * 0.4);
		col = mix(col, band_teal, band(hh * 0.31 + 0.34, 0.024) * 0.8);
		// A few drawn cracks per column.
		float ck = band(hh * 0.62 + v_rand * 7.3, 0.03) * step(0.3, fract(v_rand * 13.7));
		float ck_len = step(fract(v_rand * 5.1 + floor(hh * 0.62 + v_rand * 7.3) * 0.37), 0.75);
		col = mix(col, ink, ck * 0.7 * mix(step(0.0, UV.x), 1.0, ck_len) * (1.0 - smoothstep(25.0, 60.0, v_dist)));
	}
	// Wash mottle, as on every other wash surface (follows the piece, not the world).
	if (kind < 1.5) {
		float n1 = w_noise(v_np * vec3(0.23, 0.55, 0.23));
		float n2 = w_noise(v_np * 1.9 + vec3(31.0, 7.0, 13.0));
		col *= 1.0 + (n1 - 0.5) * 0.13 + (n2 - 0.5) * 0.045;
		col = mix(col, col * vec3(1.05, 1.0, 0.93), clamp(n1 - 0.35, 0.0, 1.0) * 0.6);
	}
	// Ink lines along every column edge, slightly wobbly, fading with distance.
	float edge = UV2.x - abs(UV.x);
	float fw = fwidth(edge);
	float wob = sin(h * 7.0 + v_rand * 40.0) * 0.01 + sin(h * 2.3 + v_rand * 9.0) * 0.008;
	float w = max(line_width + wob, fw * 1.1);
	float line = 1.0 - smoothstep(w * 0.6, w, edge);
	line *= mix(1.0, 0.4, clamp(fw / 0.14, 0.0, 1.0)) * style_ink.a;
	// Far away a cluster is one shape: the drawn column edges go, and the outline pass is
	// told to ink this surface only lightly (ROUGHNESS is its ink flag), so a field of
	// columns at 40-90 m stays a calm silhouette instead of a hatch of lines.
	float far = smoothstep(32.0, 80.0, v_dist);
	line *= 1.0 - far;
	if (kind > 0.5 && kind < 1.5) {
		// Top caps: a second, lighter chisel line inside the rim.
		float inner = abs(edge - UV2.x * 0.3);
		col = mix(col, ink, (1.0 - smoothstep(0.012, 0.03, inner)) * 0.2 * (1.0 - clamp(fw / 0.05, 0.0, 1.0)));
	}
	if (kind > 1.5) {
		line = 0.0;
	}
	if (wet > 0.001 && kind < 1.5) {
		// Wet rock: the wash goes dark and a little cooler, drying in patches from the edges of
		// each column; on the caps lies a film of water with drawn sky shapes in it, and the
		// sides carry a few runs.
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float pn = w_noise(v_np * 1.3 + 5.0) * 0.6 + w_noise(v_np * 4.1) * 0.4;
		float soaked = smoothstep(0.0, 0.05, wet * 1.25 - pn);
		vec3 dark = col * vec3(0.36, 0.33, 0.43);
		col = mix(col, dark, soaked);
		if (kind > 0.5) {
			vec2 q = wp.xz * 0.9 + normalize(CAMERA_POSITION_WORLD - wp).xz * 1.1;
			float sh = w_noise(vec3(q.x, 3.0, q.y * 0.55 + TIME * 0.06));
			col = mix(col, vec3(0.42, 0.50, 0.66), step(0.56, sh) * soaked * 0.55);
			col = mix(col, vec3(0.80, 0.88, 0.96), step(0.72, sh) * soaked * 0.8);
		} else {
			float run = w_noise(vec3(v_np.x * 5.0, v_np.y * 0.5 + TIME * 0.5, v_np.z * 5.0));
			col = mix(col, vec3(0.45, 0.55, 0.72), step(0.77, run) * soaked * 0.6 * (1.0 - smoothstep(15.0, 40.0, v_dist)));
		}
	}
	col = mix(col, ink, line);
	// Fresh rock flashes pale while it is still moving into place.
	col = mix(col, vec3(1.0, 0.93, 0.78), v_flash * 0.6 * step(kind, 1.5));
	ALBEDO = col;
	ROUGHNESS = mix(1.0, 0.2, far);
	METALLIC = 0.0;
	SPECULAR = 0.0;
	// Unlit base tone (the shared cool shadow); light() adds the rest.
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
