shader_type spatial;
// The sea of cloud under Cloudrest: an opaque flat sheet painted as cumulus tops seen from
// above (rounded cells, a lit crown and a shaded hollow between them), drifting slowly.
// Self-lit: nothing casts a shadow down there. Hazed by the Style pass like everything else.
render_mode unshaded, shadows_disabled;

uniform vec3 lit_col : source_color = vec3(0.97, 0.96, 0.95);
uniform vec3 mid_col : source_color = vec3(0.89, 0.90, 0.94);
uniform vec3 shade_col : source_color = vec3(0.76, 0.79, 0.88);

varying vec3 v_wp;

vec2 hash2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

// distance to the nearest and second nearest cell centre
vec2 cells(vec2 x) {
	vec2 n = floor(x);
	vec2 f = fract(x);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 g = vec2(float(i), float(j));
			vec2 o = hash2(n + g);
			float d = length(g + o - f);
			if (d < d1) {
				d2 = d1;
				d1 = d;
			} else if (d < d2) {
				d2 = d;
			}
		}
	}
	return vec2(d1, d2);
}

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_wp.xz + vec2(TIME * 0.9, TIME * 0.35);
	vec2 big = cells(p / 62.0);
	vec2 small = cells(p / 23.0 + vec2(5.3, 1.7));
	// hollows where two billows meet, crowns in the middle of a billow
	float gap = min(big.y - big.x, (small.y - small.x) * 1.4 + 0.12);
	float crown = 1.0 - min(big.x * 1.5, 1.0);
	vec3 col = mid_col;
	col = mix(col, shade_col, 1.0 - smoothstep(0.05, 0.075, gap));
	col = mix(col, lit_col, smoothstep(0.42, 0.46, crown + (small.y - small.x) * 0.5));
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
