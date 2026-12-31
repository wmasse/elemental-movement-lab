shader_type spatial;
// Frost breath: cold mist blown from the hand into the ice being built.
// One strip, placed along a curve by the vertex shader. It is MIST, not a beam: no hard
// outline and no repeating bands; soft billows of noise drift down it and tear it into
// separate puffs toward the far end. Two flat tones (lit / blue-violet shade) keep it drawn.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, world_vertex_coords;

uniform vec3 pa;
uniform vec3 pb;
uniform vec3 pc;
uniform float strength = 0.0;
uniform float clock = 0.0;
uniform float w0 = 0.1;
uniform float w1 = 1.1;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

const vec3 C_FROST = vec3(0.700, 0.930, 0.960);
const vec3 C_SNOW = vec3(0.950, 0.975, 1.000);
const vec3 C_SNOW_SH = vec3(0.470, 0.540, 0.930);

varying float dist_len;

void vertex() {
	float t = UV.y;
	float s = UV.x * 2.0 - 1.0;
	vec3 c = mix(mix(pa, pb, t), mix(pb, pc, t), t);
	vec3 tan = normalize(mix(pb - pa, pc - pb, t) + vec3(0.0, 0.0001, 0.0));
	vec3 side = normalize(cross(tan, c - CAMERA_POSITION_WORLD) + vec3(0.0001));
	float w = mix(w0, w1, pow(t, 0.8));
	// a slow drift, not a wave
	c += side * sin(t * 4.0 - clock * 3.0) * 0.1 * t;
	VERTEX = c + side * s * w;
	dist_len = distance(pa, pc);
}

void fragment() {
	float t = UV.y;
	float s = UV.x * 2.0 - 1.0;
	// noise in metres along the stream, drifting from the hand to the ice
	vec2 q = vec2(s * mix(0.25, 1.0, t), t * dist_len * 0.3 - clock * 1.5);
	float n1 = texture(noise_tex, q * vec2(0.42, 0.35)).r;
	float n2 = texture(noise_tex, q * vec2(0.95, 0.8) + vec2(0.31, clock * -0.35)).g;
	float n = n1 * 0.62 + n2 * 0.38;
	// density: full along the centre line, feathered to nothing at the sides, eaten by the noise
	float across = 1.0 - s * s;
	float dens = across * mix(1.25, 0.8, t) - (1.0 - n) * mix(0.35, 1.15, t);
	float a = smoothstep(0.0, 0.42, dens);
	// two flat tones with a soft step between: lit billow tops, blue-violet hollows
	vec3 col = mix(C_SNOW_SH, mix(C_FROST, C_SNOW, 0.6), smoothstep(0.42, 0.66, dens + (n2 - 0.5) * 0.3));
	a *= smoothstep(0.0, 0.07, t) * (1.0 - smoothstep(0.6, 1.0, t));
	a *= mix(0.85, 0.6, t) * strength;
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
