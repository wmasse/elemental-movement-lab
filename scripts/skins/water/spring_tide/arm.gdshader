shader_type spatial;
// "Spring Tide": one of the eight arms, each with one phase of the moon. Night-blue water along the back
// with stars joined up in gold, pearl underneath, and every sucker a small moon that waxes toward the tip.
// Bending and uniforms are those of looks/ult_water/arm.gdshader:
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
uniform float phase = 1.0;      // which moon this arm carries
uniform float glow = 0.0;       // 1: it has just gripped
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_belly : source_color = vec3(0.62, 0.86, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);

varying float v_s;
varying float v_b;
varying float v_a;
varying float v_ol;
varying float v_r;
varying float v_w;      // arm widths passed since the root: keeps the suckers round as the arm thins
varying float v_rl;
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
	v_rl = max(mix(r_root, r_tip, sf), 0.01) * thick;
	v_w = len / max((r_root - r_tip) * thick, 0.01) * log(r_root / max(mix(r_root, r_tip, sf), 0.01));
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
		float along = clamp(v_s / max(len, 0.1), 0.0, 1.0);
		// washes: night along the spine, silver-blue at the sides, a lit band; paler toward the tip
		vec3 col = mix(c_mid, c_light, 0.10 + 0.25 * along);
		col = mix(col, mix(c_deep, c_mid, 0.25 + 0.35 * along), smoothstep(0.52, 0.60, under));
		col = mix(col, c_deep, smoothstep(0.46, 0.40, ndv) * 0.75);
		col = mix(col, c_light, smoothstep(0.88, 0.92, ndv) * 0.30 * smoothstep(0.6, 0.5, under));
		// a pearl line where the night begins
		col = mix(col, c_foam, smoothstep(0.030, 0.018, abs(under - 0.545)) * 0.9);
		// stars along the back, joined by a gold thread
		float cell = floor(s * 1.25);
		vec2 sq = vec2((under - (0.80 + 0.10 * sin(cell * 2.1))) * 3.6 * step(0.0, 1.0), fract(s * 1.25) - 0.5);
		float side = u < 0.5 ? 1.0 : -1.0;
		float d4 = abs(sq.x) + abs(sq.y) + 3.0 * min(abs(sq.x), abs(sq.y));
		float thread = smoothstep(0.014, 0.006, abs(under - (0.80 + 0.10 * sin((s * 1.25 - 0.5) * 2.1)))) * step(0.0, side);
		col = mix(col, c_sky, thread * smoothstep(0.35, 0.5, ndv));
		col = mix(col, c_foam, smoothstep(0.30, 0.25, d4) * step(0.0, side) * smoothstep(0.3, 0.45, ndv));
		// gold bands, like the rings of an armillary, further apart toward the root
		float bd = abs(fract(v_s * 0.55 + 0.25) - 0.5) * 2.0;
		float band = smoothstep(0.945, 0.955, bd) * smoothstep(0.5, 1.2, v_s) * smoothstep(0.03, 0.06, 1.0 - along);
		col = mix(col, c_sky, band);
		// pearl underside; the suckers are moons in gold rings, new near him, full at the tip
		float belly = smoothstep(0.38, 0.33, under);
		col = mix(col, mix(c_belly, c_foam, 0.35), belly);
		vec2 sp = vec2((under - 0.16) * 10.0, (fract(v_w * 0.85 + step(0.5, u) * 0.5) - 0.5) * 3.7 * v_rl / max(v_r, 0.01));
		float sd = length(sp);
		float ph = clamp(0.10 + along * 1.05 + glow * 0.5, 0.0, 1.0);
		vec2 mq = sp / 0.78;
		float lim = cos(3.14159 * ph) * sqrt(max(1.0 - mq.x * mq.x, 0.0));
		vec3 mc = mix(mix(c_deep, c_ink, 0.3), c_foam, smoothstep(lim - 0.08, lim + 0.08, mq.y));
		col = mix(col, c_sky, smoothstep(1.06, 0.98, sd) * belly);
		col = mix(col, mc, smoothstep(0.82, 0.76, sd) * belly);
		// hauling: light runs along the arm
		col = mix(col, mix(c_sky, c_foam, 0.6), tense * smoothstep(0.60, 0.82, v_b) * smoothstep(0.5, 0.75, under) * 0.60);
		// drawn highlight: a broken streak along the top
		float hs = fract(s * 0.3 + 0.12 * sin(s * 0.8));
		float hm = smoothstep(0.0, 0.08, hs) * smoothstep(0.6, 0.45, hs);
		col = mix(col, c_light, smoothstep(0.040, 0.026, abs(under - 0.93)) * hm * smoothstep(0.4, 0.6, ndv));
		ALBEDO = col;
		ALPHA = v_a * mix(0.8, 1.0, smoothstep(0.1, 0.45, ndv));
	}
}
