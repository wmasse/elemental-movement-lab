shader_type sky;
// Line & Wash sky: a flat gradient wash, a hard sun disc and drawn flat-bottomed cumulus
// painted on a cylinder around the horizon (they stay upright like a backdrop painting).
// Static (no TIME) so the sky is not re-rendered every frame.

uniform vec3 horizon_col : source_color = vec3(0.98, 0.89, 0.76);
uniform vec3 zenith_col : source_color = vec3(0.33, 0.60, 0.72);
uniform vec3 ground_col : source_color = vec3(0.90, 0.84, 0.74);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.97, 0.90);
uniform vec3 cloud_shade : source_color = vec3(0.86, 0.80, 0.84);
uniform vec3 sun_col : source_color = vec3(1.0, 0.96, 0.82);
uniform vec3 sun_dir = vec3(-0.5, 0.72, 0.48);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// One cumulus in local space: x across (about -1..1), y up from its flat base.
float puff(vec2 p, float seed, out float inner) {
	float d = -1.0;
	for (int k = 0; k < 5; k++) {
		float fk = float(k);
		float h1 = hash(vec2(seed, fk * 1.7 + 0.3));
		float h2 = hash(vec2(fk * 2.3 + 1.1, seed));
		float cx = (fk - 2.0) * 0.42 + (h1 - 0.5) * 0.16;
		float r = 0.40 - abs(fk - 2.0) * 0.09 + h2 * 0.13;
		float cy = r * 0.45;
		d = max(d, r - length(p - vec2(cx, cy)));
	}
	inner = d;
	return min(d, p.y);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = asin(clamp(dir.y, -1.0, 1.0));
	float az = atan(dir.x, dir.z);

	float up = max(dir.y, 0.0);
	vec3 col = mix(horizon_col, zenith_col, smoothstep(0.0, 1.0, pow(up, 0.55)));
	// Two faint wash steps so the gradient reads as painted bands, not a smooth ramp.
	col = mix(col, zenith_col, 0.10 * step(0.34, up) + 0.08 * step(0.62, up));
	if (dir.y < 0.0) {
		col = mix(horizon_col, ground_col, smoothstep(0.0, -0.05, dir.y));
	}

	vec3 sd = normalize(sun_dir);
	float sdot = dot(dir, sd);
	col = mix(col, mix(col, sun_col, 0.28), smoothstep(0.9960, 0.9964, sdot));
	col = mix(col, sun_col, smoothstep(0.9984, 0.9987, sdot));

	if (dir.y > -0.02) {
		for (int layer = 0; layer < 3; layer++) {
			float fl = float(layer);
			float cells = 9.0 + fl * 6.0;
			float base = 0.33 - fl * 0.125;
			float scale = 0.19 - fl * 0.06;
			float x = (az + PI) / TAU * cells;
			float id0 = floor(x);
			for (int j = -1; j <= 1; j++) {
				float idr = id0 + float(j);
				float id = mod(idr + cells, cells);
				float seed = id * 13.7 + fl * 71.3;
				if (hash(vec2(seed, 1.0)) < 0.34) {
					continue;
				}
				float cxr = (idr + 0.5 + (hash(vec2(seed, 2.0)) - 0.5) * 0.5) / cells * TAU - PI;
				float daz = mod(az - cxr + PI, TAU) - PI;
				float s = scale * (0.55 + 0.75 * hash(vec2(seed, 3.0)));
				float e0 = base + (hash(vec2(seed, 4.0)) - 0.5) * 0.09;
				vec2 p = vec2(daz * cos(elev), elev - e0) / s;
				p.y *= 1.25;
				float inner;
				float d = puff(p, seed, inner);
				float aa = 0.0025 / s;
				float a = smoothstep(0.0, aa, d);
				if (a > 0.0) {
					// lit rim on top, shaded belly: offset the shade test away from the sun side
					float inner2;
					float d2 = puff(p + vec2(0.07 * sign(sd.x * dir.z - sd.z * dir.x), 0.17), seed, inner2);
					float sh = smoothstep(0.0, aa, min(inner2, inner - 0.05));
					vec3 c = mix(cloud_lit, cloud_shade, sh);
					c = mix(c, horizon_col, fl * 0.22);
					col = mix(col, c, a);
				}
			}
		}
	}
	COLOR = col;
}
