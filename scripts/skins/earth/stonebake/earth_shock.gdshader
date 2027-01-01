shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// "Stonebake": the ground mark as flour shaken over a stencil. Ears of wheat stand clear in it all round, rings as a
// proving basket leaves them outside, a scalloped cloud runs ahead, and a few cuts open in the middle.
// Same uniforms and timing as scripts/looks/earth/earth_shock.gdshader.

instance uniform float t = 0.0;
instance uniform float radius = 7.0;
instance uniform float seed = 0.0;
instance uniform float cracks = 1.0;

uniform vec3 ink : source_color = vec3(0.34, 0.16, 0.12);
uniform vec3 flour : source_color = vec3(1.0, 0.975, 0.92);
uniform vec3 shade : source_color = vec3(0.93, 0.83, 0.70);
uniform vec3 crust : source_color = vec3(0.82, 0.47, 0.17);
uniform vec3 deep : source_color = vec3(0.50, 0.22, 0.10);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// grain of wheat at c, leaning by a; l long, w wide
float grain(vec2 p, vec2 c, float a, float l, float w) {
	p -= c;
	p = vec2(p.x * cos(a) + p.y * sin(a), -p.x * sin(a) + p.y * cos(a));
	return length(p / vec2(w, l)) - 1.0;
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * radius * 1.3;
	float r = length(p);
	float k = radius / 7.0;
	float grow = 1.0 - pow(1.0 - clamp(t / 0.32, 0.0, 1.0), 3.0);
	float front = radius * grow;
	float ang = atan(p.y, p.x) + seed * 6.283;

	// the front: a scalloped cloud
	float lobes = 20.0;
	float sc = abs(sin(ang * lobes * 0.5)) * 0.34 * k + 0.12 * k * sin(ang * 7.0 + seed * 20.0);
	float edge = front + sc - r;
	float band = mix(0.35, 1.15, k) * (1.0 - smoothstep(0.30, 0.80, t));
	float cloud = step(0.0, edge) * step(edge, band + sc * 0.4);

	// the floured ground behind it
	float fl = step(0.0, front - r) * step(0.30, noise(p * 2.6 / max(k, 0.35)) + 0.55 - 0.45 * r / radius);
	// ears standing clear
	float n = 9.0;
	float sec = fract(ang / 6.2831853 * n) - 0.5;
	vec2 q = vec2(sin(sec / n * 6.2831853) * r, cos(sec / n * 6.2831853) * r) / radius;
	q.y -= 0.24;
	float ear = 9.0;
	for (int i = 0; i < 4; i++) {
		float y = 0.10 + 0.095 * float(i);
		ear = min(ear, grain(vec2(abs(q.x), q.y), vec2(0.040, y), -0.45, 0.066, 0.026));
	}
	ear = min(ear, grain(q, vec2(0.0, 0.51), 0.0, 0.070, 0.026));
	ear = min(ear, (max(abs(q.x) - 0.007, max(-q.y - 0.02, q.y - 0.44))) / 0.03);
	float line = step(ear, 0.0) * step(-0.34, ear);
	// basket rings near the rim
	float ring = step(0.60, fract(r / (0.085 * radius))) * step(0.80 * radius, r);
	float al = fl * (1.0 - step(ear, 0.0)) * (1.0 - ring);
	vec3 col = mix(flour, shade, step(0.62, noise(p * 1.7 / max(k, 0.35) + 9.0)));
	col = mix(col, crust, line * fl);
	al = max(al, line * fl);

	// cuts opening in the middle
	if (cracks > 0.0) {
		float a5 = ang * 5.0 / 6.2831853;
		float s5 = (fract(a5) - 0.5) / 5.0 * 6.2831853 * r;
		float reach = radius * 0.235;
		float x = clamp(r / reach, 0.0, 1.0);
		float w = 0.15 * k * sin(x * 3.14159) * cracks * smoothstep(0.0, 0.1, t);
		float c = abs(s5) - w;
		float on = step(r, reach);
		col = mix(col, deep, on * step(c, 0.05 * k));
		col = mix(col, vec3(1.0, 0.72, 0.34), on * step(c, 0.0));
		al = max(al, on * step(c, 0.05 * k));
	}
	// the cloud lies over everything
	vec3 puff = mix(flour, shade, step(edge, 0.30 * band + sc * 0.5));
	puff = mix(puff, ink, step(edge, 0.05 * k + 0.02) + step(abs(edge - band - sc * 0.4), 0.02));
	col = mix(col, puff, cloud);
	al = max(al, cloud);

	// blown away in patches, not faded like a light
	float gone = smoothstep(0.50, 1.0, t) * 1.15;
	al *= step(gone, noise(p * 3.4 / max(k, 0.35) + 31.0) + 0.08);
	ALBEDO = col;
	// flour lies over the bumps of the ground, it is not cut off by them
	vec4 near = PROJECTION_MATRIX * vec4(VERTEX * (1.0 - min(0.28 / length(VERTEX), 0.5)), 1.0);
	DEPTH = near.z / near.w;
	ALPHA = al * (1.0 - smoothstep(0.85, 1.0, t));
}
