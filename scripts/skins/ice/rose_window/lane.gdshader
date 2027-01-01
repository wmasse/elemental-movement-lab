shader_type spatial;
// "Rose Window": WHITEOUT. The light that falls through the windows of the nave onto the floor: long
// pointed patches of colour that lean across the lane. Same inputs as scripts/looks/ult_ice/lane.gdshader.
// UV: x across (-1..1), y metres along.   UV2.x: script clock (s) when it froze.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float clock = 0.0;
uniform float life = 2.4;
uniform float strength = 1.0;

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_DEEP = vec3(0.030, 0.200, 0.600);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);
const vec3 K_ROSE = vec3(0.905, 0.085, 0.290);

varying float born;

void vertex() {
	born = UV2.x;
}

void fragment() {
	float age = clock - born;
	float f = smoothstep(0.02, 0.16, age) * (1.0 - smoothstep(life * 0.45, life, age));
	float u = abs(UV.x);
	// one pointed light every 2 m from each side, its point past the middle
	float y = UV.y + UV.x * 1.3 + clock * 0.9;
	float cell = floor(y / 2.0);
	float side = mod(cell, 2.0) * 2.0 - 1.0;
	float x = UV.x * side * 0.5 + 0.5;                 // 0 at its wall, 1 at the other
	float hw = 0.78 * (1.0 - pow(clamp((x - 0.35) / 0.5, 0.0, 1.0), 1.8));
	float d = hw - abs((fract(y / 2.0) - 0.5) * 2.0);
	float w = fwidth(y) + 0.03;
	float in_l = smoothstep(0.0, w, d) * smoothstep(0.02, 0.05, x);
	float bars = smoothstep(0.02, 0.02 + w, abs(fract(x * 5.0) - 0.5) * 0.4) * smoothstep(0.02, 0.02 + w, abs(hw - d));
	float k = mod(cell, 3.0);
	vec3 c = k < 0.5 ? C_CYAN : (k < 1.5 ? C_VIOLET * 1.3 : mix(K_ROSE, C_VIOLET, 0.35));
	c = mix(c, C_MINT, step(0.0, d - hw * 0.55) * 0.35);
	float flash = 1.0 - smoothstep(0.1, 0.5, age);
	vec3 col = c * in_l * (0.35 + 0.65 * bars);
	col += C_FROST * flash * 0.12 * (1.0 - smoothstep(0.85, 1.0, u));
	ALBEDO = col * f * strength * 0.30 * (1.0 - smoothstep(0.90, 1.0, u));
	ALPHA = 1.0;
}
