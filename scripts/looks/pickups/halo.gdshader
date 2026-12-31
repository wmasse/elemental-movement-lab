shader_type spatial;
// The drawn halo behind a pickup: a soft disc of its colour, an inked ring, and (while the
// pickup is regrowing) a dashed ghost ring that fills round like a clock. One material per
// pickup kind; per-pickup state comes through instance uniforms. Camera-facing quad.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec3 color : source_color = vec3(0.3, 0.9, 0.6);
uniform vec3 ink : source_color = vec3(0.13, 0.11, 0.16);
instance uniform float ghost = 0.0;      // 0 = live pickup, 1 = taken (regrowing)
instance uniform float progress = 0.0;   // 0..1 regrow progress
instance uniform float pulse = 0.0;      // seconds, per-pickup phase
instance uniform float size = 3.0;       // metres across

void vertex() {
	vec3 centre = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	vec3 wp = centre + (right * VERTEX.x + up * VERTEX.y) * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q);
	float ang = atan(q.x, q.y);                       // 0 at the top, clockwise
	float turn = fract(ang / 6.28318 + 1.0);
	// a slightly wobbly hand-drawn radius
	float wob = 0.012 * sin(ang * 5.0 + pulse * 1.3) + 0.008 * sin(ang * 11.0 - pulse * 2.1);
	float rr = r + wob;
	float breathe = 0.5 + 0.5 * sin(pulse * 2.6);
	// live: wash disc + ring
	float disc = smoothstep(0.78, 0.2, rr) * (0.26 + 0.1 * breathe);
	float ring_r = 0.8 + 0.03 * breathe;
	float ring = smoothstep(0.075, 0.045, abs(rr - ring_r));
	float ring_ink = smoothstep(0.115, 0.085, abs(rr - ring_r)) - ring;
	// two short tick marks orbiting the ring, so it reads as "alive" from far away
	float orbit = fract(turn - pulse * 0.12);
	float spark = smoothstep(0.06, 0.0, abs(fract(orbit * 2.0) - 0.5) - 0.44) * smoothstep(0.16, 0.1, abs(rr - 0.93));
	vec3 col_live = mix(color, vec3(1.0), 0.25 * ring + 0.6 * spark);
	float a_live = max(max(disc, ring * 0.95), spark * 0.9);
	col_live = mix(col_live, ink, clamp(ring_ink, 0.0, 1.0) * (1.0 - ring));
	a_live = max(a_live, ring_ink * 0.75);
	// ghost: thin dashed ring, filled solid up to `progress`, and a faint seed in the middle
	float gr = 0.55;
	float gband = smoothstep(0.05, 0.03, abs(rr - gr));
	float dash = step(0.5, fract(turn * 14.0));
	float filled = step(turn, progress);
	float a_ghost = gband * mix(dash * 0.4, 0.95, filled);
	float seed = smoothstep(0.16 * (0.4 + progress), 0.1 * (0.4 + progress), r) * (0.25 + 0.5 * progress);
	a_ghost = max(a_ghost, seed);
	vec3 col_ghost = mix(color, vec3(1.0), 0.35 * filled);
	ALBEDO = mix(col_live, col_ghost, ghost);
	ALPHA = mix(a_live, a_ghost, ghost);
}
