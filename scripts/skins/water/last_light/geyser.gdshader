shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// "Last Light": a breaker thrown up by a rock. The column climbs and its crown opens into curling
// fingers of foam. Same uniforms as looks/water/geyser.gdshader.
uniform float height = 5.0;
uniform float radius = 0.7;
uniform float dissolve = 0.0;
uniform float taper_base = 0.0;
uniform float outline = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.045, 0.21, 0.27);
uniform vec3 c_mid : source_color = vec3(0.10, 0.50, 0.54);
uniform vec3 c_light : source_color = vec3(0.42, 0.83, 0.76);
uniform vec3 c_foam : source_color = vec3(0.97, 0.97, 0.88);
uniform vec3 c_sky : source_color = vec3(1.0, 0.90, 0.52);
uniform vec3 c_ink : source_color = vec3(0.025, 0.085, 0.12);
varying float v_y;
varying float v_h;
varying float v_f;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	float y = UV.y;
	float a = UV.x * 6.28318;
	float finger = pow(0.5 + 0.5 * cos(a * 6.0 + seed), 1.5);         // 6 tongues round the crown
	// the lip: the last part of the sheet turns over and hangs outward
	float lip = smoothstep(0.66, 1.0, y);
	float h = y * height - lip * lip * (0.50 + 0.75 * finger) * min(height * 0.28, 1.5);
	float foot = 1.5 * exp(-y * height * 2.0);
	float r = radius * (0.60 + 0.34 * (1.0 - y)) * (1.0 + foot * (1.0 - taper_base));
	r += radius * smoothstep(0.52, 1.0, y) * (0.75 + 1.25 * finger);
	r *= 1.0 + 0.08 * sin(a * 3.0 + h * 2.2 - TIME * 14.0 + seed) + 0.05 * sin(a * 5.0 - h * 3.1 + TIME * 9.0);
	r *= mix(1.0, smoothstep(0.0, 0.45, y), taper_base);
	r *= 1.0 - 0.45 * dissolve;
	vec3 n = vec3(cos(a), 0.0, -sin(a));
	vec3 c = vec3(0.10 * sin(h * 1.3 - TIME * 9.0 + seed) * y, h, 0.10 * cos(h * 1.1 - TIME * 8.0 + seed) * y);
	float dist = length((MODEL_MATRIX * vec4(c, 1.0)).xyz - CAMERA_POSITION_WORLD);
	VERTEX = c + n * r + normalize(n + vec3(0.0, lip * 1.2, 0.0)) * outline * max(0.045, dist * 0.004);
	NORMAL = normalize(n + vec3(0.0, lip * 1.2, 0.0));
	v_y = y;
	v_h = y * height;
	v_f = finger;
}

void fragment() {
	float u = UV.x;
	vec2 hp = vec2(u * 7.0, v_h * 1.1 + TIME * 1.5);
	vec2 cell = floor(hp);
	vec2 f = fract(hp) - 0.5 - (vec2(hash(cell + seed), hash(cell + 5.3 + seed)) - 0.5) * 0.4;
	float hole = length(f) - dissolve * (0.55 + 0.6 * hash(cell + 2.2)) * (0.6 + 0.8 * v_y);
	// the hem of the lip is cut into tongues
	float hem = 1.0 - 0.10 * (1.0 - v_f) - 0.03 * sin(u * 6.28318 * 23.0 + TIME * 11.0);
	if ((dissolve > 0.001 && hole < 0.0) || v_y > hem || (outline > 0.5 && v_y > 0.60)) {
		discard;
	}
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
	} else {
		float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float rise = TIME * 7.0;
		float st = sin(u * 6.28318 * 3.0 + 1.3 * sin(v_h * 0.9 - rise * 0.6) + seed);
		float st2 = sin(u * 6.28318 * 5.0 - 1.1 * sin(v_h * 1.4 - rise * 0.9) + 2.0);
		vec3 col = mix(c_mid, c_deep, smoothstep(0.20, 0.30, st));
		col = mix(col, c_light, smoothstep(0.60, 0.70, st2) * 0.85);
		// lamplight caught in the sheet: a few warm flecks
		float fl = hash(floor(vec2(u * 9.0, v_h * 1.3 - rise * 0.5)));
		vec2 fq = fract(vec2(u * 9.0, v_h * 1.3 - rise * 0.5)) - 0.5;
		col = mix(col, c_sky, step(0.86, fl) * smoothstep(0.30, 0.24, length(fq * vec2(1.0, 0.7))));
		// lace of foam: long dashes low down, closing to white at the lip
		float lane = abs(fract(u * 6.0 + 0.1 * sin(v_h * 1.7)) - 0.5);
		float dash = fract(v_h * 0.45 - rise * 0.35 + floor(u * 6.0) * 0.37);
		col = mix(col, c_foam, smoothstep(0.09, 0.05, lane) * smoothstep(0.0, 0.1, dash) * smoothstep(0.55, 0.38, dash));
		col = mix(col, c_light, smoothstep(0.34, 0.28, ndv) * (1.0 - smoothstep(0.6, 0.7, v_y)));
		float crown = v_y + 0.05 * sin(u * 6.28318 * 6.0 + seed) + 0.04 * sin(u * 6.28318 * 13.0 - TIME * 7.0);
		col = mix(col, c_light, smoothstep(0.64, 0.66, crown));
		col = mix(col, c_foam, smoothstep(0.74, 0.76, crown));
		// blue-green shade where the lip turns under
		col = mix(col, c_light, smoothstep(0.90, 0.92, v_y) * step(0.45, fract(u * 24.0)) * 0.6);
		float foot = v_h + 0.14 * sin(u * 6.28318 * 7.0 - TIME * 6.0);
		col = mix(col, c_foam, smoothstep(0.55, 0.48, foot) * (1.0 - taper_base));
		if (!FRONT_FACING) {
			// looking down into the crown: white water, darker toward the throat
			col = mix(c_mid, c_light, smoothstep(0.60, 0.64, crown));
			col = mix(col, c_foam, smoothstep(0.70, 0.72, crown + 0.05 * sin(u * 6.28318 * 18.0)));
		}
		col = mix(col, c_ink, smoothstep(0.022, 0.018, hem - v_y));
		ALBEDO = col;
	}
	ALPHA = 1.0;
}
