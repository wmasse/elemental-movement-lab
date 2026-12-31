shader_type spatial;
// One of the eight arms of the water ultimate. Same drawing as the kit's tendril
// (scripts/looks/water/tendril.gdshader: a tube bent along a cubic Bezier in the vertex
// shader, cobalt washes, flowing highlights, its own ink line), reshaped into a limb:
// thin and see-through where it leaves the hero's back so the chase camera keeps her in
// view, swelling along its length, ending in a gripping pad (latched) or a tapering curl (free).
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;

uniform vec3 p0;
uniform vec3 p1;
uniform vec3 p2;
uniform vec3 p3;
uniform vec3 ref_dir = vec3(1.0, 0.0, 0.0);
uniform float len = 10.0;
uniform float r_root = 0.05;
uniform float r_mid = 0.15;
uniform float r_tip = 0.09;
uniform float thick = 1.0;
uniform float head = 1.0;      // 1 = gripping pad at the tip, 0 = tapered free end
uniform float flow = 0.0;
uniform float wob_amp = 0.1;
uniform float wob_t = 0.0;
uniform float bulge = 0.3;
uniform float bulge_k = 1.2;
uniform float tense = 0.0;     // 1 = hauling: brighter pulses racing along the arm
uniform float outline = 0.0;
uniform float a_root = 0.3;    // opacity where the arm leaves the body
uniform float far_k = 13.0;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

varying float v_s;
varying float v_b;
varying float v_a;
varying vec3 v_tan;

vec3 bez(float t) {
	float u = 1.0 - t;
	return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3;
}

vec3 dbez(float t) {
	float u = 1.0 - t;
	return 3.0 * u * u * (p1 - p0) + 6.0 * u * t * (p2 - p1) + 3.0 * t * t * (p3 - p2);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	float k = UV.y;
	float L = max(len, 0.05);
	float cap_b = min(0.7 / L, 0.3);
	float t;
	if (k > 0.8) {
		t = 1.0 - (1.0 - k) / 0.2 * cap_b;
	} else {
		t = k / 0.8 * (1.0 - cap_b);
	}
	vec3 c = bez(t);
	vec3 T = normalize(dbez(t) + vec3(0.0, 1e-4, 0.0));
	vec3 N = normalize(cross(T, ref_dir) + vec3(1e-5));
	vec3 B = cross(T, N);
	float s = t * L;
	float env = sin(3.14159 * t) * smoothstep(0.0, 0.25, t);
	c += (N * sin(s * 0.42 - wob_t * 6.0) + B * sin(s * 0.3 - wob_t * 4.6 + 1.7)) * wob_amp * env;
	c += (N * sin(s * 1.3 + wob_t * 9.0) + B * sin(s * 1.0 - wob_t * 8.0)) * wob_amp * 0.25 * env;

	float d_tip = L * (1.0 - t);
	// limb profile: thin at the back, full by about a third of the way, then easing to the tip
	float r = mix(r_root, r_mid, smoothstep(0.0, min(2.4, L * 0.45), s));
	r = mix(r, r_tip, smoothstep(0.45, 1.0, t));
	float b = pow(0.5 + 0.5 * sin((s - flow) * bulge_k), 5.0);
	float b2 = pow(0.5 + 0.5 * sin((s - flow * 1.6) * bulge_k * 2.7 + 1.0), 8.0);
	r *= 1.0 + (bulge * b + bulge * 0.35 * b2) * smoothstep(0.0, 1.5, s);
	// latched: a blob head pressed on the rock. free: a tapering curl
	float pad = 1.0 + 1.0 * smoothstep(0.6, 0.16, d_tip);
	float taper = smoothstep(0.0, 1.4, d_tip) * 0.75 + 0.25;
	r *= mix(taper, pad, head);
	r *= sqrt(clamp(d_tip / 0.16, 0.0, 1.0));
	r *= thick;
	float dist = length(c - CAMERA_POSITION_WORLD);
	float far = clamp(dist / far_k, 1.0, 2.6);
	r *= far;
	float a = UV.x * 6.28318;
	vec3 n = N * cos(a) + B * sin(a);
	float ow = outline * max(0.02, dist * 0.0017) * step(0.001, r);
	VERTEX = c + n * (r + ow);
	NORMAL = n;
	v_s = s;
	v_b = b;
	// see-through at the body, solid from about two metres out; gone right at the lens
	v_a = mix(a_root, 1.0, smoothstep(0.25, 2.3, s)) * smoothstep(1.6, 4.8, dist);
	v_tan = (VIEW_MATRIX * vec4(T, 0.0)).xyz;
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = v_a * v_a;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		vec3 n = normalize(NORMAL);
		vec3 tv = normalize(v_tan);
		vec3 vv = normalize(VIEW);
		vec3 vp = vv - tv * dot(vv, tv);
		vp = length(vp) > 0.05 ? normalize(vp) : vv;
		float ndv = clamp(dot(n, vp), 0.0, 1.0);
		float s = v_s - flow;
		float u = UV.x;
		vec3 col = c_deep;
		col = mix(col, c_mid, smoothstep(0.86, 0.82, ndv));
		float endon = smoothstep(0.7, 0.96, abs(dot(vv, tv)));
		col = mix(col, c_light, smoothstep(0.50, 0.46, ndv) * (1.0 - 0.8 * endon));
		// a band of lighter water winding along the arm, carried by the flow
		float wind = fract(u + s * 0.115 + 0.05 * sin(s * 0.9));
		float wband = smoothstep(0.0, 0.03, wind) * smoothstep(0.34, 0.31, wind);
		col = mix(col, mix(c_mid, c_light, 0.5), wband * smoothstep(0.22, 0.3, ndv) * 0.7);
		col = mix(col, c_foam, smoothstep(0.31, 0.325, wind) * smoothstep(0.36, 0.345, wind) * smoothstep(0.3, 0.4, ndv) * 0.7);
		// a row of sucker discs down one side
		vec2 sp = vec2((fract(u + 0.5) - 0.5) * 7.0, fract(v_s * 1.1) - 0.5);
		float sd = length(sp * vec2(1.0, 1.25));
		float ring = smoothstep(0.34, 0.3, sd) * smoothstep(0.17, 0.21, sd);
		col = mix(col, c_light, ring * 0.75 * smoothstep(0.35, 0.5, ndv));
		// bubbles carried by the flow
		vec2 bp = vec2(u * 5.0, s * 1.6 + 0.3 * u);
		vec2 cell = floor(bp);
		vec2 f = fract(bp) - 0.5;
		float hsh = hash(cell);
		vec2 off = vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.4 - 0.2;
		float br = mix(0.08, 0.24, hash(cell + 1.3)) * step(0.62, hsh);
		float bd = length((f - off) * vec2(1.0, 1.6));
		float bub = smoothstep(br, br - 0.03, bd) * smoothstep(br - 0.11, br - 0.07, bd);
		col = mix(col, c_light, bub * smoothstep(0.5, 0.6, ndv));
		// hauling: bright pulses race along the arm
		col = mix(col, c_light, smoothstep(0.45, 0.8, v_b) * smoothstep(0.5, 0.6, ndv) * 0.3);
		col = mix(col, mix(c_light, c_foam, 0.5), tense * smoothstep(0.7, 0.8, v_b) * smoothstep(0.35, 0.45, ndv));
		// drawn highlight: a broken glossy streak that flows with the water
		vec3 l = normalize(vec3(-0.45, 0.75, 0.5));
		float h = dot(n, l);
		float d = fract(s * 0.33 + 0.15 * sin(s * 0.7));
		float dm = smoothstep(0.0, 0.1, d) * smoothstep(0.72, 0.55, d);
		col = mix(col, c_foam, smoothstep(0.0, 0.02, h - mix(1.01, 0.88, dm)));
		ALBEDO = col;
		// translucent edge: the rim of the tube lets a little of the scene through
		ALPHA = v_a * mix(0.72, 1.0, smoothstep(0.1, 0.45, ndv));
	}
}
