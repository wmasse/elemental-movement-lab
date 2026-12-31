shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// EARTH ground mark, drawn on a flat quad lying on the surface: a bold shock ring made of
// hexagonal tiles that flash as the front passes, with inked cracks that follow the hex
// grid outward along a few spokes. Used big for the slam and small where a piece erupts.

instance uniform float t = 0.0;        // 0..1 over the mark's life
instance uniform float radius = 7.0;   // metres the ring reaches
instance uniform float seed = 0.0;
instance uniform float cracks = 1.0;   // 0 = ring only

uniform vec3 ink : source_color = vec3(0.19, 0.09, 0.10);
uniform vec3 pale : source_color = vec3(1.0, 0.91, 0.72);
uniform vec3 ochre : source_color = vec3(0.93, 0.66, 0.33);
uniform vec3 terracotta : source_color = vec3(0.80, 0.40, 0.26);
uniform vec3 teal : source_color = vec3(0.32, 0.64, 0.60);

const vec2 HS = vec2(1.0, 1.7320508);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// xy: position inside the hex cell, zw: cell id
vec4 hex_cell(vec2 p) {
	vec4 hc = floor(vec4(p, p - vec2(0.5, 1.0)) / HS.xyxy) + 0.5;
	vec4 h = vec4(p - hc.xy * HS, p - (hc.zw + 0.5) * HS);
	return dot(h.xy, h.xy) < dot(h.zw, h.zw) ? vec4(h.xy, hc.xy) : vec4(h.zw, hc.zw + 0.5);
}

float hex_edge(vec2 p) {
	p = abs(p);
	return 0.5 - max(dot(p, HS * 0.5), p.x);
}

void fragment() {
	vec2 p = (UV * 2.0 - 1.0) * radius * 1.3;
	float r = length(p);
	// The front snaps out fast and eases to its full size: the pop is over early.
	float grow = 1.0 - pow(1.0 - clamp(t / 0.32, 0.0, 1.0), 3.0);
	float front = radius * grow;
	float fade = 1.0 - smoothstep(0.55, 1.0, t);

	float cell = mix(0.95, 1.35, clamp(radius / 7.0, 0.0, 1.0));
	float ang0 = seed * 6.283;
	vec2 q = mat2(vec2(cos(ang0), sin(ang0)), vec2(-sin(ang0), cos(ang0))) * p / cell;
	vec4 hc = hex_cell(q);
	float e = hex_edge(hc.xy) * cell;              // metres to the nearest hex edge
	float rc = length(hc.zw * HS) * cell;          // this tile's distance from the centre
	float rnd = hash(hc.zw + seed);

	vec3 col = vec3(0.0);
	float a = 0.0;

	// Tiles flash pale as the front crosses them, then cool to ochre and terracotta.
	float behind = front - rc;
	float band_w = mix(0.5, 2.3, clamp(radius / 7.0, 0.0, 1.0)) * (1.0 - smoothstep(0.25, 0.7, t));
	float tile = step(0.0, behind) * step(behind, band_w) * step(rc, radius * 1.02);
	float gap = 0.07 + 0.25 * clamp(behind / max(band_w, 0.01), 0.0, 1.0);
	tile *= step(gap, e);
	vec3 tile_col = mix(pale, mix(ochre, terracotta, step(0.55, rnd)), smoothstep(0.0, 0.6, behind / max(band_w, 0.01)));
	tile_col = mix(tile_col, teal, step(0.93, rnd) * 0.8);
	col = tile_col;
	a = tile;

	// Bold drawn ring riding the front.
	float ring_w = mix(0.035, 0.12, clamp((radius - 2.5) / 4.5, 0.0, 1.0)) * (1.0 - smoothstep(0.3, 0.8, t));
	float wob = sin(atan(p.y, p.x) * 9.0 + seed * 20.0) * 0.06;
	float ring = step(abs(r - front + wob), ring_w);
	col = mix(col, ink, ring);
	a = max(a, ring);

	// Cracks: hex edges, kept only near a few wandering spokes plus the shattered centre.
	if (cracks > 0.0) {
		float n_spokes = 7.0;
		float ang = atan(p.y, p.x) / 6.2831853 + 0.5;
		float sa = ang * n_spokes + seed * 3.0 + sin(r * 0.8 + seed * 9.0) * 0.12;
		float sid = floor(sa);
		float lateral = abs(fract(sa) - 0.5) / n_spokes * 6.2831853 * r;
		float reach = radius * (0.5 + 0.48 * hash(vec2(sid, seed)));
		float near_spoke = step(lateral, 0.42 + 0.25 * hash(vec2(sid, 3.0 + seed)));
		float mask = max(near_spoke * step(r, reach), step(r, radius * 0.2));
		mask *= step(r, front);
		float w = (0.11 - 0.07 * r / radius) * cracks * (1.0 - smoothstep(0.45, 1.0, t));
		float crack = mask * step(e, w);
		col = mix(col, ink, crack);
		a = max(a, crack);
	}

	// One bright frame at the very centre for the hit itself.
	float flash = step(r, radius * 0.24) * step(t, 0.07);
	col = mix(col, pale, flash);
	a = max(a, flash);

	ALBEDO = col;
	ALPHA = a * fade;
}
