shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// "Spring Tide": the tide standing up. A smooth silver column, wrapped in rising rings like the rings
// of a planet, that opens into a cup of eight petals round the moon it carries.
// Same uniforms as looks/water/geyser.gdshader.
uniform float height = 5.0;
uniform float radius = 0.7;
uniform float dissolve = 0.0;
uniform float taper_base = 0.0;
uniform float outline = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);
varying float v_y;
varying float v_h;
varying float v_p;
varying float v_ring;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float ring_at(float h) {
	float k = abs(fract(h * 0.62 - TIME * 2.2 + seed) - 0.5) * 2.0;       // 1 at a ring
	return smoothstep(0.70, 0.96, k);
}

void vertex() {
	float y = UV.y;
	float a = UV.x * 6.28318;
	float petal = pow(abs(cos(a * 4.0 + seed)), 0.7);                     // 8 petals
	float cup = smoothstep(0.74, 1.0, y);
	float h = y * max(height - 1.15, 0.3) - cup * cup * 0.16 * (1.0 - petal);
	float ring = ring_at(h) * smoothstep(0.05, 0.2, y) * (1.0 - cup);
	float foot = 1.7 * exp(-y * height * 1.9);
	float r = radius * (0.50 + 0.22 * (1.0 - y)) * (1.0 + foot * (1.0 - taper_base));
	r += radius * ring * 0.30;
	r += cup * cup * radius * 1.75;
	r *= 1.0 + 0.05 * sin(a * 3.0 + h * 2.0 - TIME * 11.0 + seed);
	r *= mix(1.0, smoothstep(0.0, 0.45, y), taper_base);
	r *= 1.0 - 0.45 * dissolve;
	vec3 n = vec3(cos(a), 0.0, -sin(a));
	vec3 c = vec3(0.07 * sin(h * 1.1 - TIME * 6.0 + seed) * y * (1.0 - cup), h, 0.07 * cos(h * 0.9 - TIME * 5.0 + seed) * y * (1.0 - cup));
	float dist = length((MODEL_MATRIX * vec4(c, 1.0)).xyz - CAMERA_POSITION_WORLD);
	VERTEX = c + n * (r + outline * max(0.045, dist * 0.004));
	NORMAL = normalize(n - vec3(0.0, cup * 0.8, 0.0));
	v_y = y;
	v_h = h;
	v_p = petal;
	v_ring = ring;
}

void fragment() {
	float u = UV.x;
	vec2 hp = vec2(u * 7.0, v_h * 1.1 + TIME * 1.5);
	vec2 cell = floor(hp);
	vec2 f = fract(hp) - 0.5 - (vec2(hash(cell + seed), hash(cell + 5.3 + seed)) - 0.5) * 0.4;
	float hole = length(f) - dissolve * (0.55 + 0.6 * hash(cell + 2.2)) * (0.6 + 0.8 * v_y);
	float hem = 1.0 - 0.14 * (1.0 - v_p);
	if ((dissolve > 0.001 && hole < 0.0) || v_y > hem) {
		discard;
	}
	if (outline > 0.5) {
		if (FRONT_FACING || v_y > 0.90) {
			discard;
		}
		ALBEDO = c_ink;
	} else {
		float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float rise = TIME * 6.0;
		float st = sin(u * 6.28318 * 3.0 + 0.9 * sin(v_h * 0.8 - rise * 0.5) + seed);
		float st2 = sin(u * 6.28318 * 7.0 - 0.8 * sin(v_h * 1.2 - rise * 0.8) + 2.0);
		vec3 col = mix(c_mid, c_deep, smoothstep(0.30, 0.38, st));
		col = mix(col, c_light, smoothstep(0.62, 0.70, st2) * 0.85);
		// the rings: pearl with a gold line under each
		float rk = abs(fract(v_h * 0.62 - TIME * 2.2 + seed) - 0.5) * 2.0;
		float on = smoothstep(0.05, 0.2, v_y) * (1.0 - smoothstep(0.74, 0.80, v_y));
		col = mix(col, c_sky, smoothstep(0.70, 0.73, rk) * on);
		col = mix(col, c_foam, smoothstep(0.80, 0.83, rk) * on);
		col = mix(col, c_light, smoothstep(0.34, 0.28, ndv) * (1.0 - smoothstep(0.70, 0.78, v_y)));
		// stars carried up
		vec2 sq = vec2(u * 9.0, v_h * 1.4 - rise * 0.6);
		vec2 sf = fract(sq) - 0.5;
		float sm = max(smoothstep(0.045, 0.02, abs(sf.x)) * smoothstep(0.30, 0.20, abs(sf.y)), smoothstep(0.045, 0.02, abs(sf.y)) * smoothstep(0.30, 0.20, abs(sf.x)));
		col = mix(col, c_foam, sm * step(0.72, hash(floor(sq))) * on);
		// the petals: pale at the rim, a gold edge
		col = mix(col, c_light, smoothstep(0.78, 0.80, v_y));
		col = mix(col, c_foam, smoothstep(0.88, 0.89, v_y + 0.05 * v_p));
		float foot = v_h + 0.12 * sin(u * 6.28318 * 8.0 - TIME * 5.0);
		col = mix(col, c_foam, smoothstep(0.42, 0.36, foot) * (1.0 - taper_base));
		if (!FRONT_FACING) {
			col = mix(c_deep, c_light, smoothstep(0.80, 0.84, v_y));
		}
		col = mix(col, c_sky, smoothstep(0.040, 0.034, hem - v_y));
		col = mix(col, c_ink, smoothstep(0.014, 0.010, hem - v_y));
		ALBEDO = col;
	}
	ALPHA = 1.0;
}
