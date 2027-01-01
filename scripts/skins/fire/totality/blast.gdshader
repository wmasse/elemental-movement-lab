shader_type spatial;
// One shell of the Phoenix impact fireball. The fire kit's fireball shader (scripts/looks/fire/fireball.gdshader)
// plus `near`: everything closer to the lens than that is cut away with a ragged drawn edge, so the
// chase camera, which flies straight through the blast, looks through a ring of flame, not at a wall.
// A sphere pushed out into drawn tongues, eaten away by noise as it dies.
// The eating pattern swirls faster as it ages (the curl that lingers).
render_mode unshaded, cull_back, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float spike = 0.5;
uniform float erode = 0.0;
uniform float seed = 0.0;
uniform float alpha = 1.0;
uniform float rise = 0.0;
uniform float swirl = 0.0;
uniform float rim = 0.42;
uniform float near = 0.0;
uniform vec4 col_a : source_color = vec4(1.0);
uniform vec4 col_b : source_color = vec4(1.0);

varying vec3 dir;

float hash3(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void vertex() {
	vec3 d = normalize(VERTEX);
	dir = d;
	// Big, medium and small tongues: one broad pattern plus a finer one.
	float n = noise3(d * 3.3 + vec3(seed * 9.0, 0.0, seed * 4.0));
	float n2 = noise3(d * 7.5 + vec3(seed * 3.0, seed * 7.0, 0.0));
	float tongue = smoothstep(0.45, 0.92, n);
	tongue = tongue * sqrt(tongue);
	float small = smoothstep(0.55, 0.95, n2);
	vec3 pos = d * (1.0 + spike * (tongue * 2.3 + small * small * 0.7));
	// Tongues lick upward as the ball ages.
	pos.y += rise * (0.3 + tongue);
	VERTEX = pos;
}

void fragment() {
	// Twist the pattern round the vertical axis, more away from the poles.
	float ang = swirl * (1.0 - abs(dir.y) * 0.6);
	float cs = cos(ang);
	float sn = sin(ang);
	vec3 q = vec3(dir.x * cs - dir.z * sn, dir.y, dir.x * sn + dir.z * cs);
	float n = noise3(q * 3.1 + vec3(seed * 5.0, -swirl * 0.6, seed * 2.0)) * 0.7
			+ noise3(q * 6.5 + vec3(0.0, -swirl * 1.2, seed)) * 0.3;
	if (n < erode) {
		discard;
	}
	if (length(VERTEX) < near * (0.75 + 0.5 * n)) {
		discard;
	}
	// Two flat tones per shell: the darker one on the turning edge and round the eaten holes.
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float lit = step(rim, facing + (n - 0.5) * 0.25) * step(erode + 0.08, n);
	vec3 c = mix(col_b.rgb, col_a.rgb, lit);
	// "Totality": dark shells carry a line of light round every hole that is eaten into them
	float dark = 1.0 - smoothstep(0.10, 0.22, max(c.r, max(c.g, c.b)));
	c = mix(c, vec3(1.0, 0.45, 0.05), dark * step(n, erode + 0.075) * step(0.01, erode));
	c = mix(c, vec3(1.0, 0.88, 0.50), dark * step(n, erode + 0.032) * step(0.01, erode));
	ALBEDO = c;
	ALPHA = alpha;
}
