shader_type spatial;
// ALPHA is written so these draw in the transparent pass, after the screen-space ink:
// the rope keeps its own thin drawn outline instead of being swallowed by the post lines.
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// Stylized water spout: a tube mesh shaped in the vertex shader (wide foot, narrow
// neck, mushrooming crown), streaked washes scrolling upward, holes opening as it collapses.
uniform float height = 5.0;
uniform float radius = 0.7;
uniform float dissolve = 0.0;
uniform float taper_base = 0.0;
uniform float outline = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.88, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);
varying float v_y;
varying float v_h;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	float y = UV.y;
	float h = y * height;
	float a = UV.x * 6.28318;
	float foot = 1.3 * exp(-h * 2.2);
	float r = radius * (0.62 + 0.38 * (1.0 - y)) * (1.0 + foot);
	r *= 1.0 + 0.85 * smoothstep(0.72, 0.93, y);                     // crown
	r *= sqrt(clamp((1.0 - y) / 0.07, 0.0, 1.0));                    // closes into a dome
	r *= 1.0 + 0.09 * sin(a * 3.0 + h * 2.2 - TIME * 14.0 + seed) + 0.05 * sin(a * 5.0 - h * 3.1 + TIME * 9.0);
	r *= mix(1.0, smoothstep(0.0, 0.45, y), taper_base);
	r *= 1.0 - 0.45 * dissolve;
	vec3 n = vec3(cos(a), 0.0, -sin(a));
	vec3 c = vec3(0.0, h, 0.0);
	c.x += 0.12 * sin(h * 1.3 - TIME * 9.0 + seed) * y;
	c.z += 0.12 * cos(h * 1.1 - TIME * 8.0 + seed) * y;
	vec3 world_c = (MODEL_MATRIX * vec4(c, 1.0)).xyz;
	float dist = length(world_c - CAMERA_POSITION_WORLD);
	float ow = outline * max(0.045, dist * 0.004) * step(0.001, r);
	VERTEX = c + n * (r + ow);
	NORMAL = normalize(n + vec3(0.0, 0.5 * smoothstep(0.85, 1.0, y), 0.0));
	v_y = y;
	v_h = h;
}

void fragment() {
	float u = UV.x;
	// holes open in the sheet and grow until it breaks apart
	vec2 hp = vec2(u * 7.0, v_h * 1.1 + TIME * 1.5);
	vec2 cell = floor(hp);
	vec2 f = fract(hp) - 0.5 - (vec2(hash(cell + seed), hash(cell + 5.3 + seed)) - 0.5) * 0.4;
	float hole = length(f) - dissolve * (0.55 + 0.6 * hash(cell + 2.2)) * (0.6 + 0.8 * v_y);
	if (dissolve > 0.001 && hole < 0.0) {
		discard;
	}
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = 1.0;
	} else {
		vec3 n = normalize(NORMAL);
		float ndv = abs(dot(n, normalize(VIEW)));
		float rise = TIME * 7.0;
		// long streaks racing upward, two offset layers of blue
		float st = sin(u * 6.28318 * 3.0 + 1.3 * sin(v_h * 0.9 - rise * 0.6) + seed);
		float st2 = sin(u * 6.28318 * 5.0 - 1.1 * sin(v_h * 1.4 - rise * 0.9) + 2.0);
		vec3 col = c_mid;
		col = mix(col, c_deep, smoothstep(0.25, 0.35, st));
		col = mix(col, c_light, smoothstep(0.55, 0.65, st2) * 0.9);
		// white dashes
		float lane = abs(fract(u * 4.0 + 0.1 * sin(v_h)) - 0.5);
		float dash = fract(v_h * 0.45 - rise * 0.35 + floor(u * 4.0) * 0.37);
		col = mix(col, c_foam, smoothstep(0.07, 0.04, lane) * smoothstep(0.0, 0.1, dash) * smoothstep(0.5, 0.35, dash));
		// pale edge, foam where the water meets air at the crown and the foot
		col = mix(col, c_light, smoothstep(0.42, 0.36, ndv));
		float crown = v_y + 0.05 * sin(u * 6.28318 * 6.0 + TIME * 10.0) + 0.03 * sin(u * 6.28318 * 11.0 - TIME * 7.0);
		col = mix(col, c_foam, smoothstep(0.83, 0.85, crown));
		float foot = v_h + 0.12 * sin(u * 6.28318 * 7.0 - TIME * 6.0);
		col = mix(col, c_foam, smoothstep(0.42, 0.36, foot) * (1.0 - taper_base));
		if (!FRONT_FACING) {
			col = mix(c_deep, c_mid, 0.4);
		}
		ALBEDO = col;
		ALPHA = 1.0;
	}
}
