shader_type spatial;
// Duskwater sea: an opaque flat wash in three depth tones (vertex colour r = shallowness),
// drawn foam lines that breathe around every shore and pier, a mirror of the sky at grazing
// angles and short glint dashes toward the sun. Lit like the Style wash (cool shadows from
// the shared shadow tint, crisp cast shadows), and inked / hazed by the Style pass.
render_mode ambient_light_disabled, specular_disabled;

global uniform vec4 style_shadow_tint;

uniform vec3 deep_col : source_color = vec3(0.16, 0.30, 0.36);
uniform vec3 mid_col : source_color = vec3(0.22, 0.42, 0.45);
uniform vec3 shallow_col : source_color = vec3(0.42, 0.62, 0.58);
uniform vec3 foam_col : source_color = vec3(0.94, 0.91, 0.84);
uniform vec3 mirror_col : source_color = vec3(0.90, 0.70, 0.64);
uniform vec3 glint_col : source_color = vec3(1.0, 0.90, 0.74);
uniform vec3 sun_dir = vec3(-0.85, 0.38, -0.35);

varying vec3 v_wp;
varying float v_shal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_shal = COLOR.r;
}

void fragment() {
	float n = noise(v_wp.xz * 0.06);
	float n2 = noise(v_wp.xz * 0.21 + vec2(7.0, 3.0));
	float s = v_shal + (n - 0.5) * 0.10 + (n2 - 0.5) * 0.04;
	vec3 col = deep_col;
	// far out, a second broad tone so the open sea is not one flat sheet
	col = mix(col, mix(deep_col, mid_col, 0.45), step(0.56, n) * (1.0 - step(0.02, v_shal)));
	col = mix(col, mid_col, smoothstep(0.17, 0.19, s));
	col = mix(col, shallow_col, smoothstep(0.50, 0.52, s));

	vec3 view = normalize(CAMERA_POSITION_WORLD - v_wp);
	float dist = length(CAMERA_POSITION_WORLD - v_wp);
	float fres = pow(1.0 - clamp(view.y, 0.0, 1.0), 5.0);
	col = mix(col, mirror_col, fres * 0.7);

	// glint dashes: short strokes lying along x, staggered row to row, slowly twinkling
	vec2 g = v_wp.xz * vec2(0.24, 1.25);
	g.x += floor(g.y) * 0.37;
	vec2 id = floor(g);
	vec2 f = fract(g);
	float h = hash(id);
	float lit = step(0.80, fract(h * 7.0 + TIME * 0.06 * (0.5 + h)));
	float dash = step(abs(f.y - 0.5), 0.10) * step(abs(f.x - 0.5), 0.12 + 0.3 * h);
	vec3 refl = normalize(reflect(-view, vec3(0.0, 1.0, 0.0)));
	float toward = pow(max(dot(refl, normalize(sun_dir)), 0.0), 5.0);
	float gl = dash * lit * (0.16 + 0.84 * toward) * (1.0 - smoothstep(70.0, 190.0, dist));
	col = mix(col, glint_col, gl);

	// foam: a collar on every shore, then two rings that breathe in and out
	float ph = TIME * 0.5;
	float w = fwidth(s) * 1.5 + 0.004;
	float r1 = 0.80 + 0.035 * sin(ph + n * 9.0);
	float r2 = 0.62 + 0.045 * sin(ph * 0.7 + 2.0 + n * 7.0);
	float foam = smoothstep(0.93 - w, 0.93 + w, s);
	foam = max(foam, 1.0 - smoothstep(0.011, 0.011 + w, abs(s - r1)));
	foam = max(foam, (1.0 - smoothstep(0.007, 0.007 + w, abs(s - r2))) * step(0.42, n2) * 0.8);
	foam *= step(0.3, v_shal);
	col = mix(col, foam_col, foam);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = col * style_shadow_tint.rgb;
}

void light() {
	float att = LIGHT_IS_DIRECTIONAL ? smoothstep(0.38, 0.62, ATTENUATION) : ATTENUATION;
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * att * (vec3(1.0) - style_shadow_tint.rgb);
}
