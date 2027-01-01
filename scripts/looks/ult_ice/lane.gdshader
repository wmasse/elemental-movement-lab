shader_type spatial;
// WHITEOUT lane sheen: a ribbon laid just above the freshly frozen path that makes it glow
// while it is new. Glowing rails along both edges and chevrons racing forward down the lane.
// UV: x across (-1..1), y metres along.   UV2.x: script clock (s) when it froze.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float clock = 0.0;
uniform float life = 2.4;
uniform float strength = 1.0;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);

varying float born;

void vertex() {
	born = UV2.x;
}

void fragment() {
	float age = clock - born;
	float f = smoothstep(0.02, 0.16, age) * (1.0 - smoothstep(life * 0.45, life, age));
	float u = abs(UV.x);
	float rails = smoothstep(0.74, 0.84, u) * (1.0 - smoothstep(0.93, 1.0, u));
	float c = fract(UV.y * 0.11 + u * 0.55 - clock * 1.9);
	float chev = smoothstep(0.0, 0.06, c) * (1.0 - smoothstep(0.16, 0.22, c)) * (1.0 - smoothstep(0.6, 0.78, u));
	// the freeze front: a white flash right where the ice is newest
	float flash = 1.0 - smoothstep(0.1, 0.5, age);
	vec3 col = mix(C_CYAN, C_MINT, smoothstep(0.2, 0.9, u)) * (0.16 + rails * 0.95 + chev * 0.7);
	col += C_FROST * flash * 0.55 * (1.0 - smoothstep(0.85, 1.0, u));
	ALBEDO = col * f * strength;
	ALPHA = 1.0;
}
