shader_type spatial;
// One octopus arm of the water ultimate. The arm is a chain of 16 points worked out on the CPU
// (scripts/looks/ult_water/arms.gd: nearer together toward the tip, so the end can curl tight);
// this shader bends a tube lattice along a Catmull-Rom curve through them. The mesh holds the
// tube twice: UV2.x = 0 is the body (cobalt washes, a pale underside with two rows of sucker
// rings, a flowing highlight), UV2.x = 1 the ink hull drawn from its back faces.
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;

const int NP = 16;
uniform vec3 pts[16];
uniform vec3 nrm[16];          // "top" side of the arm at each point (the suckers are opposite)
uniform float q = 0.86;        // spacing ratio of the points (see arms.gd)
uniform float len = 6.0;       // m along the arm
uniform float r_root = 0.36;
uniform float r_tip = 0.04;
uniform float thick = 1.0;
uniform float pad = 0.0;       // 1 = the end is pressed flat on a surface (gripping)
uniform float flow = 0.0;
uniform float bulge = 0.22;
uniform float tense = 0.0;     // 1 = hauling: pulses race along the arm
uniform float a_root = 0.38;    // opacity where the arm leaves the body
uniform float far_k = 16.0;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_belly : source_color = vec3(0.62, 0.86, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

varying float v_s;
varying float v_b;
varying float v_a;
varying float v_ol;
varying float v_r;
varying vec3 v_tan;

void vertex() {
	float f = clamp(UV.y, 0.0, 1.0) * float(NP - 1);
	int i1 = int(min(floor(f), float(NP - 2)));
	float t = f - float(i1);
	int i0 = max(i1 - 1, 0);
	int i2 = i1 + 1;
	int i3 = min(i1 + 2, NP - 1);
	vec3 a = pts[i0];
	vec3 b = pts[i1];
	vec3 c = pts[i2];
	vec3 d = pts[i3];
	float t2 = t * t;
	float t3 = t2 * t;
	vec3 pos = 0.5 * ((2.0 * b) + (-a + c) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 + (-a + 3.0 * b - 3.0 * c + d) * t3);
	vec3 T = 0.5 * ((-a + c) + 2.0 * (2.0 * a - 5.0 * b + 4.0 * c - d) * t + 3.0 * (-a + 3.0 * b - 3.0 * c + d) * t2);
	T = normalize(T + vec3(0.0, 1e-5, 0.0));
	vec3 N = mix(nrm[i1], nrm[i2], t);
	N = normalize(N - T * dot(N, T) + vec3(1e-6));
	vec3 B = cross(T, N);

	float sf = (1.0 - pow(q, f)) / (1.0 - pow(q, float(NP - 1)));   // share of the length behind this point
	float s = sf * len;
	float d_tip = (1.0 - sf) * len;
	float r = mix(r_root, r_tip, pow(sf, 0.8));
	// muscle: swellings that travel along the arm
	float bw = pow(0.5 + 0.5 * sin((s - flow) * 1.5), 4.0);
	r *= 1.0 + bulge * bw * smoothstep(0.0, 1.2, s) * smoothstep(0.0, 1.0, d_tip);
	// gripping: the last stretch spreads on the surface
	float grip = pad * smoothstep(1.3, 0.25, d_tip);
	r *= sqrt(clamp(d_tip / 0.14, 0.0, 1.0));
	r *= thick;
	float dist = length(pos - CAMERA_POSITION_WORLD);
	r *= clamp(dist / far_k, 1.0, 2.2);
	float ang = UV.x * 6.28318;
	float ca = cos(ang);
	float sa = sin(ang);
	// a little flatter than round, flatter still where it grips
	vec3 n = N * ca * mix(0.88, 0.5, grip) + B * sa * mix(1.0, 1.55, grip);
	float ow = UV2.x * max(0.022, dist * 0.0018) * step(0.001, r);
	VERTEX = pos + n * r + normalize(n) * ow;
	NORMAL = normalize(N * ca + B * sa);
	v_s = s;
	v_b = bw;
	v_ol = UV2.x;
	v_r = r;
	v_a = mix(a_root, 1.0, smoothstep(0.3, 1.7, s)) * smoothstep(1.3, 3.6, dist);
	v_tan = (VIEW_MATRIX * vec4(T, 0.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	if (v_ol > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = v_a;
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
		float s = v_s - flow * 0.35;
		float u = UV.x;                      // 0 = top of the arm, 0.5 = underside
		float under = abs(u - 0.5) * 2.0;    // 0 at the middle of the underside, 1 on top
		// washes: deep at the edge of the form, mid, a lit band
		vec3 col = c_mid;
		col = mix(col, c_deep, smoothstep(0.55, 0.5, ndv));
		col = mix(col, c_light, smoothstep(0.86, 0.9, ndv) * 0.55);
		// darker saddle blotches along the top, in the wash
		float blot = smoothstep(0.55, 0.6, hash(vec2(floor(s * 0.9), floor(u * 3.0 + 0.5))));
		col = mix(col, c_deep, blot * 0.28 * smoothstep(0.55, 0.8, under));
		// pale underside with two rows of sucker rings
		float belly = smoothstep(0.36, 0.3, under);
		col = mix(col, c_belly, belly);
		float rows = 2.6 / max(v_r * 9.0, 0.35);
		vec2 sp = vec2((under - 0.15) * 11.0, fract(v_s * rows + step(0.5, u) * 0.5) - 0.5);
		float sd = length(sp * vec2(1.0, 1.0 / max(rows * 0.42, 0.2)) * vec2(1.0, 0.42 * rows));
		float disc = smoothstep(0.42, 0.36, sd);
		float hole = smoothstep(0.2, 0.15, sd);
		col = mix(col, c_foam, disc * belly);
		col = mix(col, c_mid, (smoothstep(0.42, 0.38, sd) - smoothstep(0.34, 0.3, sd)) * belly * 0.9);
		col = mix(col, c_mid, hole * belly * 0.75);
		// hauling: bright pulses race along the arm
		col = mix(col, mix(c_light, c_foam, 0.4), tense * smoothstep(0.55, 0.8, v_b) * smoothstep(0.5, 0.75, under) * 0.55);
		// drawn highlight: a broken glossy streak along the top
		float hs = fract(s * 0.3 + 0.12 * sin(s * 0.8));
		float hm = smoothstep(0.0, 0.08, hs) * smoothstep(0.7, 0.55, hs);
		float hl = smoothstep(0.045, 0.03, abs(under - 0.86)) * hm;
		col = mix(col, c_foam, hl * smoothstep(0.4, 0.6, ndv));
		ALBEDO = col;
		ALPHA = v_a * mix(0.8, 1.0, smoothstep(0.1, 0.45, ndv));
	}
}
