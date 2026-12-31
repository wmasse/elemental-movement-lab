shader_type sky;
// Duskwater sky: a low sun in a rose and apricot band under a dusty violet-blue dome, with
// long flat stratus streaks lit from below. Static (no TIME): rendered once.

uniform vec3 horizon_col : source_color = vec3(0.97, 0.80, 0.66);
uniform vec3 band_col : source_color = vec3(0.86, 0.60, 0.62);
uniform vec3 zenith_col : source_color = vec3(0.30, 0.34, 0.54);
uniform vec3 ground_col : source_color = vec3(0.62, 0.52, 0.58);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.84, 0.70);
uniform vec3 cloud_shade : source_color = vec3(0.56, 0.47, 0.62);
uniform vec3 sun_col : source_color = vec3(1.0, 0.93, 0.78);
uniform vec3 sun_dir = vec3(-0.85, 0.38, -0.35);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	float az = atan(dir.x, dir.z);
	float up = max(dir.y, 0.0);

	// three flat washes with soft joins: apricot at the horizon, a rose band, violet-blue above
	vec3 col = mix(horizon_col, band_col, smoothstep(0.03, 0.2, up));
	col = mix(col, zenith_col, smoothstep(0.16, 0.62, pow(up, 0.8)));
	col = mix(col, zenith_col * 0.9, 0.5 * step(0.7, up));
	if (dir.y < 0.0) {
		col = mix(horizon_col, ground_col, smoothstep(0.0, -0.06, dir.y));
	}

	vec3 sd = normalize(sun_dir);
	float sdot = dot(dir, sd);
	// the sky warms toward the sun
	col = mix(col, horizon_col, 0.45 * smoothstep(0.55, 1.0, sdot) * (1.0 - smoothstep(0.0, 0.7, up)));
	col = mix(col, mix(col, sun_col, 0.3), smoothstep(0.9890, 0.9896, sdot));
	col = mix(col, mix(col, sun_col, 0.45), smoothstep(0.9945, 0.9950, sdot));
	col = mix(col, sun_col, smoothstep(0.9975, 0.9979, sdot));

	if (dir.y > -0.01) {
		for (int layer = 0; layer < 3; layer++) {
			float fl = float(layer);
			float cells = 7.0 + fl * 4.0;
			float base = 0.30 - fl * 0.105;
			float x = (az + PI) / TAU * cells;
			float id0 = floor(x);
			for (int j = -1; j <= 1; j++) {
				float idr = id0 + float(j);
				float id = mod(idr + cells, cells);
				float seed = id * 17.3 + fl * 53.1;
				if (hash(vec2(seed, 1.0)) < 0.3) {
					continue;
				}
				float cxr = (idr + 0.5 + (hash(vec2(seed, 2.0)) - 0.5) * 0.6) / cells * TAU - PI;
				float daz = mod(az - cxr + PI, TAU) - PI;
				float len = (0.34 + 0.3 * hash(vec2(seed, 3.0))) * (1.0 - fl * 0.2);
				float thick = (0.026 + 0.022 * hash(vec2(seed, 5.0))) * (1.0 - fl * 0.25);
				float e0 = base + (hash(vec2(seed, 4.0)) - 0.5) * 0.07;
				vec2 p = vec2(daz * cos(elev) / len, (elev - e0) / thick);
				// a long lens with a flat underside and two lumps on top
				float top = 1.0 - p.x * p.x;
				top += 0.35 * (1.0 - smoothstep(0.0, 0.3, abs(p.x - 0.3 * (hash(vec2(seed, 6.0)) - 0.5) * 2.0)));
				float d = min(top - max(p.y, 0.0) * 1.0, p.y + 0.55 * (1.0 - p.x * p.x));
				float a = smoothstep(0.0, 0.06, d);
				if (a > 0.0) {
					// lit from below by the low sun: warm belly, cool violet top
					float sh = smoothstep(-0.1, 0.25, p.y - 0.15 * top);
					vec3 c = mix(cloud_lit, cloud_shade, sh);
					c = mix(c, col, 0.18 + fl * 0.2);
					col = mix(col, c, a);
				}
			}
		}
	}
	COLOR = col;
}
