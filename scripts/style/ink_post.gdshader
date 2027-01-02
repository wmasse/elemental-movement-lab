shader_type spatial;
// One full-screen pass: ink outlines from depth + normals, and distance haze.
// Drawn as the first thing in the transparent pass (render_priority -128), alpha blended
// over the opaque scene, so transparent effects draw on top and are never outlined.
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, blend_mix;

uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
uniform sampler2D nr_tex : hint_normal_roughness_texture, filter_linear, repeat_disable;

global uniform vec4 style_horizon;
global uniform vec4 style_zenith;
global uniform vec4 style_haze;   // x density, y start, z max, w line tremor in px
global uniform vec4 style_ink;    // rgb colour, a strength
global uniform vec4 style_ink_p;  // x width (px at 720p), y crease fade start, z crease fade end, w debug

float p_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float p_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(p_hash(i), p_hash(i + vec3(1, 0, 0)), f.x),
			mix(p_hash(i + vec3(0, 1, 0)), p_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(p_hash(i + vec3(0, 0, 1)), p_hash(i + vec3(1, 0, 1)), f.x),
			mix(p_hash(i + vec3(0, 1, 1)), p_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// Figure lines (wash option "figure", written as roughness 0.6): the edge test again with
// taps `o` apart. x = depth contour, y = normal crease.
vec2 p_edges(vec2 uv, vec2 o, float rc, vec3 nc) {
	float rl = texture(depth_tex, uv - vec2(o.x, 0.0)).r;
	float rr = texture(depth_tex, uv + vec2(o.x, 0.0)).r;
	float ru = texture(depth_tex, uv - vec2(0.0, o.y)).r;
	float rd = texture(depth_tex, uv + vec2(0.0, o.y)).r;
	float rmax = max(max(max(rl, rr), max(ru, rd)), rc);
	float rel = (abs(rl + rr - 2.0 * rc) + abs(ru + rd - 2.0 * rc)) / max(rmax, 1e-7);
	float ed = smoothstep(0.02, 0.06, rel);
	vec3 nl = normalize(texture(nr_tex, uv - vec2(o.x, 0.0)).xyz * 2.0 - 1.0);
	vec3 nr = normalize(texture(nr_tex, uv + vec2(o.x, 0.0)).xyz * 2.0 - 1.0);
	vec3 nu = normalize(texture(nr_tex, uv - vec2(0.0, o.y)).xyz * 2.0 - 1.0);
	vec3 nd = normalize(texture(nr_tex, uv + vec2(0.0, o.y)).xyz * 2.0 - 1.0);
	float dn = 1.0 - min(min(dot(nc, nl), dot(nc, nr)), min(dot(nc, nu), dot(nc, nd)));
	return vec2(ed, smoothstep(0.1, 0.28, dn));
}

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec2 uv0 = SCREEN_UV;
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float res = VIEWPORT_SIZE.y / 720.0;

	// Hand tremor: nudge where the edges are looked up by about a pixel. The nudge is a
	// function of the view ray's world direction, so it does not slide when the camera
	// moves (only turns with the world when the camera turns): no crawl at speed.
	vec4 v0 = INV_PROJECTION_MATRIX * vec4(uv0 * 2.0 - 1.0, 0.5, 1.0);
	vec3 vdir = normalize(mat3(INV_VIEW_MATRIX) * normalize(v0.xyz / v0.w));
	vec3 tq = vdir * 15.0;
	vec2 tremor = vec2(p_noise(tq), p_noise(tq + vec3(19.0, 7.0, 3.0))) - 0.5;
	vec2 uv = uv0 + tremor * px * res * style_haze.w;

	float rc = texture(depth_tex, uv).r;      // reverse-z: 0 = sky, proportional to 1/distance
	bool sky = rc < 1e-7;

	// View / world position of this pixel.
	vec4 vp = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, max(rc, 1e-6), 1.0);
	vp.xyz /= vp.w;
	float dist = sky ? 4000.0 : length(vp.xyz);
	vec3 wp = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;

	// Line weight: thick close up, thinning to about a pixel far away, and wandering a
	// little along the line (anchored to the world so it does not crawl on screen).
	float wob = sky ? 0.5 : p_noise(wp * 0.55);
	float w = style_ink_p.x * res * mix(1.5, 0.55, smoothstep(4.0, 60.0, dist)) * (0.72 + 0.56 * wob);
	w = max(w, 0.85 * res);
	vec2 o = px * w;

	vec2 uv_l = uv - vec2(o.x, 0.0);
	vec2 uv_r = uv + vec2(o.x, 0.0);
	vec2 uv_u = uv - vec2(0.0, o.y);
	vec2 uv_d = uv + vec2(0.0, o.y);
	float rl = texture(depth_tex, uv_l).r;
	float rr = texture(depth_tex, uv_r).r;
	float ru = texture(depth_tex, uv_u).r;
	float rd = texture(depth_tex, uv_d).r;

	// Raw depth is linear across a flat surface in screen space, so its second difference
	// is zero on planes at any angle (no false lines at grazing angles) and jumps at
	// silhouettes.
	float rmax = max(max(max(rl, rr), max(ru, rd)), rc);
	float lap = abs(rl + rr - 2.0 * rc) + abs(ru + rd - 2.0 * rc);
	float rel = lap / max(rmax, 1e-7);
	float e_depth = smoothstep(0.035, 0.09, rel);
	// Line hierarchy, as in comics: bold contour where an object stands in front of
	// something far behind it, lighter line for small steps and inner creases.
	e_depth *= mix(0.72, 1.0, smoothstep(0.12, 0.6, rel));

	// The nearest of the samples owns the line (its distance, and its ink flag).
	vec2 uv_n = uv;
	float rn = rc;
	if (rl > rn) { rn = rl; uv_n = uv_l; }
	if (rr > rn) { rn = rr; uv_n = uv_r; }
	if (ru > rn) { rn = ru; uv_n = uv_u; }
	if (rd > rn) { rn = rd; uv_n = uv_d; }
	vec4 vn = INV_PROJECTION_MATRIX * vec4(uv_n * 2.0 - 1.0, max(rn, 1e-6), 1.0);
	float dist_n = length(vn.xyz / vn.w);

	vec4 nc4 = texture(nr_tex, uv);
	vec4 nn4 = texture(nr_tex, uv_n);
	float e_norm = 0.0;
	if (!sky) {
		vec3 nc = normalize(nc4.xyz * 2.0 - 1.0);
		vec3 nl = normalize(texture(nr_tex, uv_l).xyz * 2.0 - 1.0);
		vec3 nr = normalize(texture(nr_tex, uv_r).xyz * 2.0 - 1.0);
		vec3 nu = normalize(texture(nr_tex, uv_u).xyz * 2.0 - 1.0);
		vec3 nd = normalize(texture(nr_tex, uv_d).xyz * 2.0 - 1.0);
		float dn = 1.0 - min(min(dot(nc, nl), dot(nc, nr)), min(dot(nc, nu), dot(nc, nd)));
		e_norm = smoothstep(0.1, 0.28, dn);
		// Creases are detail: let them go with distance so far geometry stays calm.
		e_norm *= 1.0 - smoothstep(style_ink_p.y, style_ink_p.z, dist);
		e_norm *= 0.72;
	}

	float edge = max(e_depth, e_norm);
	// A surface that asks for no line (roughness 0: guns, outline hulls) must not get one at its rim. There
	// its flag is mixed with the one behind it (by the filter, and by the anti-aliasing before that), which
	// left loose dots round every outline. So one clean texel of such a surface beside the lookup, no farther
	// off than what owns the line, is enough to say no.
	float flag = nn4.a;
	if (edge > 0.01) {
		ivec2 nr_size = textureSize(depth_tex, 0);
		ivec2 corner = ivec2(floor(uv_n * vec2(nr_size) - 0.5));
		ivec2 mid = corner;                       // the nearest of the four texels the lookup is made of
		float top = -1.0;
		for (int i = 0; i < 4; i++) {
			ivec2 q = clamp(corner + ivec2(i % 2, i / 2), ivec2(0), nr_size - 1);
			float z = texelFetch(depth_tex, q, 0).r;
			if (z > top) {
				top = z;
				mid = q;
			}
		}
		for (int i = 0; i < 9; i++) {
			ivec2 q = clamp(mid + ivec2(i % 3 - 1, i / 3 - 1), ivec2(0), nr_size - 1);
			if (texelFetch(nr_tex, q, 0).a < 0.03 && texelFetch(depth_tex, q, 0).r > rn * 0.9) {
				flag = 0.0;
			}
		}
		// A hero's own outline is only 1 to 2 pixels wide and the lookups above go farther than that (3 pixels
		// at 900 lines, 5 at 1440), so they can step right over it. Walk the same four ways texel by texel.
		ivec2 here = ivec2(floor(uv * vec2(nr_size)));
		int far = clamp(int(ceil(w)) + 1, 2, 8);
		for (int i = 1; i <= far && flag > 0.0; i++) {
			for (int k = 0; k < 4; k++) {
				ivec2 q = here + (k < 2 ? ivec2(k * 2 - 1, 0) : ivec2(0, k * 2 - 5)) * i;
				q = clamp(q, ivec2(0), nr_size - 1);
				if (texelFetch(nr_tex, q, 0).a < 0.03 && texelFetch(depth_tex, q, 0).r > rn * 0.9) {
					flag = 0.0;
				}
			}
		}
	}
	float ink_flag = smoothstep(0.08, 0.4, flag);

	// Figures (characters): a line whose weight is fixed on screen is a hair close up but
	// a wide, half-see-through smear over a hero who is only ~130 px tall in the gameplay
	// camera. When the surface that owns the line is flagged as a figure, the line gets a
	// width fixed in the WORLD instead (about 1.1 cm, never wider than a normal line),
	// is drawn fully opaque, and inner creases let go as the figure gets small.
	// (the flag is also read one step further in: right at the silhouette the lookup is a
	// blend of the figure and what is behind it)
	float fa2 = texture(nr_tex, uv + (uv_n - uv) * 2.0).a;
	float figure = max(smoothstep(0.47, 0.53, nn4.a) * (1.0 - smoothstep(0.9, 0.97, nn4.a)),
		smoothstep(0.5, 0.55, fa2) * (1.0 - smoothstep(0.66, 0.72, fa2)));
	float fig_boost = 0.0;
	if (figure > 0.5 && edge > 0.0) {
		float wpx = 0.011 * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5 / max(dist_n, 0.5);
		float wf = min(max(wpx, 0.85 * res), w);
		vec2 e2 = p_edges(uv, px * wf, rc, sky ? vec3(0.0, 0.0, 1.0) : normalize(nc4.xyz * 2.0 - 1.0));
		float crease = sky ? 0.0 : e2.y * 0.72 * smoothstep(0.9, 2.6, wpx / res);
		edge = max(e2.x, crease);
		fig_boost = 1.0;
	}

	// Haze, for this pixel (undisturbed lookup) and for the surface that owns the line.
	float r0 = texture(depth_tex, uv0).r;
	vec4 p0 = INV_PROJECTION_MATRIX * vec4(uv0 * 2.0 - 1.0, max(r0, 1e-6), 1.0);
	float dist0 = length(p0.xyz / p0.w);
	float hz = r0 < 1e-7 ? 0.0 : min(1.0 - exp(-max(dist0 - style_haze.y, 0.0) * style_haze.x), style_haze.z);
	float hz_n = min(1.0 - exp(-max(dist_n - style_haze.y, 0.0) * style_haze.x), style_haze.z);
	vec3 haze_col = mix(style_horizon.rgb, style_zenith.rgb, smoothstep(0.05, 0.7, vdir.y) * 0.6);

	float a_ink = edge * ink_flag * style_ink.a * (0.9 + 0.1 * wob);
	a_ink = mix(a_ink, edge * ink_flag * max(style_ink.a, 0.97) * step(0.001, style_ink.a), fig_boost);
	a_ink *= 1.0 - hz_n * 0.85;                               // lines sink into the haze
	a_ink *= mix(1.0, 0.6, smoothstep(30.0, 160.0, dist_n));  // and lighten with distance
	vec3 ink_col = mix(style_ink.rgb, haze_col, hz_n * 0.5);

	float a = 1.0 - (1.0 - hz) * (1.0 - a_ink);
	vec3 c = (haze_col * hz * (1.0 - a_ink) + ink_col * a_ink) / max(a, 1e-4);
	if (style_ink_p.w > 0.5) {   // debug: show the line mask on white
		c = vec3(1.0 - a_ink);
		a = 1.0;
	}
	ALBEDO = c;
	ALPHA = a;
}
