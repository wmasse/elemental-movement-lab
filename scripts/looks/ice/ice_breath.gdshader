shader_type spatial;
// Frost breath: a drawn stream of cold mist from the hand into the ice being built.
// One strip, placed along a curve by the vertex shader.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, world_vertex_coords;

uniform vec3 pa;
uniform vec3 pb;
uniform vec3 pc;
uniform float strength = 0.0;
uniform float clock = 0.0;
uniform float w0 = 0.1;
uniform float w1 = 1.1;

const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_SNOW = vec3(0.940, 0.970, 1.000);
const vec3 C_SNOW_SH = vec3(0.560, 0.620, 0.940);
const vec3 C_VIOLET = vec3(0.420, 0.380, 0.900);

void vertex() {
	float t = UV.y;
	float s = UV.x * 2.0 - 1.0;
	vec3 c = mix(mix(pa, pb, t), mix(pb, pc, t), t);
	vec3 tan = normalize(mix(pb - pa, pc - pb, t) + vec3(0.0, 0.0001, 0.0));
	vec3 side = normalize(cross(tan, c - CAMERA_POSITION_WORLD) + vec3(0.0001));
	float w = mix(w0, w1, pow(t, 1.25));
	c += side * sin(t * 8.0 - clock * 11.0) * 0.16 * t * (1.0 - t * 0.5);
	VERTEX = c + side * s * w;
}

float band(float x, float e, float w) {
	return smoothstep(e - w, e + w, x);
}

void fragment() {
	float t = UV.y;
	float s = UV.x * 2.0 - 1.0;
	float f = t * 3.2 - clock * 5.5;                 // flows from the hand to the ice
	float sway = 0.22 * sin(f * 3.7) * smoothstep(0.0, 0.3, t);
	float x = abs(s + sway);
	// scalloped cloud edge: lobes travel down the stream
	float lobes = 0.5 + 0.5 * sin(f * 6.283 + s * 2.2);
	float lobes2 = 0.5 + 0.5 * sin(f * 6.283 * 2.3 - s * 3.0 + 1.3);
	float edge = 0.92 - 0.3 * lobes - 0.14 * lobes2;
	edge *= mix(1.0, 0.8, t);
	float a = 1.0 - smoothstep(edge - 0.07, edge, x);
	// tones: white core line, pale body, violet-blue outer fringe
	vec3 col = mix(C_SNOW, C_FROST, band(x, edge * 0.3, 0.04));
	col = mix(col, mix(C_SNOW_SH, C_MINT, 0.25), band(x, edge * 0.68, 0.05));
	// curl marks: darker commas riding the flow
	float curl = band(sin(f * 6.283 + x * 5.0 + 1.0), 0.82, 0.05) * band(x, edge * 0.3, 0.05);
	col = mix(col, C_VIOLET, curl * 0.35);
	// breaks into separate puffs toward the far end
	float gap = band(0.5 + 0.5 * sin(f * 6.283 * 0.5 + 0.7), mix(0.02, 0.42, t), 0.08);
	a *= mix(1.0, gap, smoothstep(0.35, 0.9, t));
	a *= smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.72, 1.0, t));
	a *= mix(0.92, 0.62, t) * strength;
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
