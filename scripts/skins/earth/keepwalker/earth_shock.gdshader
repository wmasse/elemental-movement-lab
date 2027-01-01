shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// "Keepwalker": the ground mark as a courtyard laid in rings. Wedge-shaped paving stones light up as the front
// passes, stand proud, and sink again; the joints crack open along a few spokes. Same uniforms and timing as
// scripts/looks/earth/earth_shock.gdshader.

instance uniform float t = 0.0;
instance uniform float radius = 7.0;
instance uniform float seed = 0.0;
instance uniform float cracks = 1.0;

uniform vec3 ink : source_color = vec3(0.20, 0.10, 0.13);
uniform vec3 pale : source_color = vec3(1.0, 0.95, 0.80);
uniform vec3 stone : source_color = vec3(0.93, 0.87, 0.77);
uniform vec3 ochre : source_color = vec3(0.95, 0.72, 0.30);
uniform vec3 terracotta : source_color = vec3(0.82, 0.42, 0.27);
uniform vec3 blue : source_color = vec3(0.20, 0.42, 0.84);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * radius * 1.3;
	float r = length(p);
	float grow = 1.0 - pow(1.0 - clamp(t / 0.32, 0.0, 1.0), 3.0);
	float front = radius * grow;
	float fade = 1.0 - smoothstep(0.60, 1.0, t);

	// rings of wedge stones, each ring turned by half a stone
	float rw = mix(0.62, 1.0, clamp(radius / 7.0, 0.0, 1.0));
	float ring = floor(r / rw);
	float n = max(6.0, floor((ring + 0.5) * rw * 6.2831853 / (rw * 1.35)));
	float a = (atan(p.y, p.x) / 6.2831853 + 0.5) + seed;
	float sa = a * n + 0.5 * mod(ring, 2.0);
	float id = floor(sa);
	float rnd = hash(vec2(id, ring + seed * 31.0));
	float er = (0.5 - abs(fract(r / rw) - 0.5)) * rw;
	float ea = (0.5 - abs(fract(sa) - 0.5)) / n * 6.2831853 * r;
	float e = min(er, ea);
	float rc = (ring + 0.5) * rw;

	vec3 col = vec3(0.0);
	float al = 0.0;
	float behind = front - rc;
	float wide = mix(0.8, 3.0, clamp(radius / 7.0, 0.0, 1.0)) * (1.0 - smoothstep(0.35, 0.85, t));
	float k = clamp(behind / max(wide, 0.01), 0.0, 1.0);
	float on = step(0.0, behind) * step(behind, wide) * step(rc, radius * 1.02);
	float gap = 0.045 + 0.22 * k * k;
	float tile = on * step(gap, e);
	vec3 c = mix(stone, terracotta, step(0.62, rnd));
	c = mix(c, ochre, step(0.84, rnd));
	c = mix(c, blue, step(0.95, rnd));
	c = mix(pale, c, smoothstep(0.0, 0.35, k));
	c = mix(c, c * 0.78, step(er, gap + 0.10) * step(fract(r / rw), 0.5));
	col = c;
	al = tile;
	float rim = on * step(gap - 0.05, e) * (1.0 - step(gap, e));
	col = mix(col, ink, rim);
	al = max(al, rim);

	// the front: a drawn line with merlons on it
	float rwid = mix(0.045, 0.12, clamp((radius - 2.5) / 4.5, 0.0, 1.0)) * (1.0 - smoothstep(0.35, 0.8, t));
	float mn = floor(radius * 6.0);
	float mer = step(0.5, fract(a * mn)) * rwid * 2.6;
	float d = r - front;
	float line = step(-rwid, d) * step(d, rwid + mer);
	float core = step(-rwid * 0.35, d) * step(d, rwid * 0.35 + mer * 0.62) * step(0.07, rwid);
	col = mix(col, ink, line);
	col = mix(col, ochre, core);
	al = max(al, line);

	if (cracks > 0.0) {
		float ss = a * 7.0 + seed * 3.0 + sin(r * 0.9 + seed * 9.0) * 0.14;
		float sid = floor(ss);
		float lateral = abs(fract(ss) - 0.5) / 7.0 * 6.2831853 * r;
		float reach = radius * (0.45 + 0.50 * hash(vec2(sid, seed)));
		float mask = step(lateral, 0.45) * step(r, reach) + step(r, radius * 0.2);
		mask = clamp(mask, 0.0, 1.0) * step(r, front);
		float w = (0.10 - 0.06 * r / radius) * cracks * (1.0 - smoothstep(0.45, 1.0, t));
		float crack = mask * step(e, w);
		col = mix(col, ink, crack);
		al = max(al, crack);
	}
	float flash = step(r, radius * 0.24) * step(t, 0.07);
	col = mix(col, pale, flash);
	al = max(al, flash);
	ALBEDO = col;
	ALPHA = al * fade;
}
