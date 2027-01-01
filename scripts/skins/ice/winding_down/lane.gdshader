shader_type spatial;
// "Winding Down": WHITEOUT. Over the newest stretch of dance floor big rosettes of light spin, one
// after the other, the wrong way round from each other. Same inputs as scripts/looks/ult_ice/lane.gdshader.
// UV: x across (-1..1), y metres along.   UV2.x: script clock (s) when it froze.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float clock = 0.0;
uniform float life = 2.4;
uniform float strength = 1.0;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);

varying float born;

void vertex() {
	born = UV2.x;
}

void fragment() {
	float age = clock - born;
	float f = smoothstep(0.02, 0.16, age) * (1.0 - smoothstep(life * 0.45, life, age));
	float u = abs(UV.x);
	float cell = floor(UV.y / 3.0);
	vec2 q = vec2(UV.x * 1.5, (fract(UV.y / 3.0) - 0.5) * 3.0);
	float dirn = mod(cell, 2.0) * 2.0 - 1.0;
	float r = length(q);
	float an = atan(q.y, q.x) + dirn * clock * 3.4;
	float w = fwidth(r) + 0.01;
	float petals = abs(cos(an * 4.0)) * 1.05 + 0.22;
	float ros = (1.0 - smoothstep(0.05, 0.05 + w, abs(r - petals))) + (1.0 - smoothstep(0.04, 0.04 + w, abs(r - petals * 0.55)));
	float teeth = step(0.0, sin(an * 18.0)) * smoothstep(1.16, 1.16 + w, r) * (1.0 - smoothstep(1.30, 1.30 + w, r));
	float rails = smoothstep(0.80, 0.86, u) * (1.0 - smoothstep(0.95, 1.0, u));
	float flash = 1.0 - smoothstep(0.1, 0.5, age);
	vec3 col = C_MINT * (0.05 + clamp(ros, 0.0, 1.0) * 0.85) + C_VIOLET * (teeth * 0.9 + rails * 0.9);
	col += C_FROST * flash * 0.5 * (1.0 - smoothstep(0.85, 1.0, u));
	// the floor under it is already pale: this only tints it
	ALBEDO = col * f * strength * 0.30;
	ALPHA = 1.0;
}
