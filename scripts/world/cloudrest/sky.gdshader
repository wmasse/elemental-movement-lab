shader_type sky;
// Cloudrest sky: thin, cold, high-altitude air. A pale milky horizon under a deep
// periwinkle dome, a small hard sun and a few combed cirrus strokes. Static (no TIME).

uniform vec3 horizon_col : source_color = vec3(0.88, 0.91, 0.93);
uniform vec3 zenith_col : source_color = vec3(0.36, 0.48, 0.70);
uniform vec3 ground_col : source_color = vec3(0.93, 0.93, 0.94);
uniform vec3 cloud_col : source_color = vec3(0.97, 0.97, 0.98);
uniform vec3 sun_col : source_color = vec3(1.0, 0.98, 0.90);
uniform vec3 sun_dir = vec3(0.45, 0.7, 0.55);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	float az = atan(dir.x, dir.z);
	float up = max(dir.y, 0.0);

	vec3 col = mix(horizon_col, zenith_col, smoothstep(0.0, 1.0, pow(up, 0.5)));
	col = mix(col, zenith_col * 0.92, 0.10 * step(0.3, up) + 0.10 * step(0.6, up));
	if (dir.y < 0.0) {
		col = mix(horizon_col, ground_col, smoothstep(0.0, -0.05, dir.y));
	}

	vec3 sd = normalize(sun_dir);
	float sdot = dot(dir, sd);
	col = mix(col, mix(col, sun_col, 0.25), smoothstep(0.9968, 0.9972, sdot));
	col = mix(col, sun_col, smoothstep(0.9989, 0.9991, sdot));

	// cirrus: long thin strokes, each a tapered lens tilted a few degrees
	if (dir.y > 0.02) {
		for (int layer = 0; layer < 2; layer++) {
			float fl = float(layer);
			float cells = 6.0 + fl * 5.0;
			float x = (az + PI) / TAU * cells;
			float id0 = floor(x);
			for (int j = -1; j <= 1; j++) {
				float idr = id0 + float(j);
				float id = mod(idr + cells, cells);
				float seed = id * 23.7 + fl * 31.9;
				if (hash(vec2(seed, 1.0)) < 0.35) {
					continue;
				}
				float cxr = (idr + 0.5 + (hash(vec2(seed, 2.0)) - 0.5) * 0.6) / cells * TAU - PI;
				float daz = mod(az - cxr + PI, TAU) - PI;
				float e0 = 0.42 - fl * 0.17 + (hash(vec2(seed, 4.0)) - 0.5) * 0.12;
				float tilt = (hash(vec2(seed, 7.0)) - 0.5) * 0.5;
				vec2 p = vec2(daz * cos(elev), elev - e0);
				p = vec2(p.x * cos(tilt) + p.y * sin(tilt), -p.x * sin(tilt) + p.y * cos(tilt));
				float len = 0.30 + 0.25 * hash(vec2(seed, 3.0));
				p.x /= len;
				for (int s = 0; s < 3; s++) {
					float fs = float(s);
					float off = (fs - 1.0) * 0.022 + (hash(vec2(seed, 9.0 + fs)) - 0.5) * 0.01;
					float sx = p.x + (hash(vec2(seed, 12.0 + fs)) - 0.5) * 0.6;
					float wth = 0.0045 * (1.0 - sx * sx);
					float a = smoothstep(0.0, 0.0015, wth - abs(p.y - off - 0.03 * sx * sx));
					col = mix(col, cloud_col, a * (0.85 - fl * 0.25));
				}
			}
		}
	}
	COLOR = col;
}
