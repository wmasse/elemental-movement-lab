shader_type spatial;
// "Winding Down": the great clockwork rose that turns under her feet while Whiteout runs, and the
// small one that flashes under a dash. UV from the middle (-1..1).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float turn = 0.0;
uniform float open = 1.0;
uniform float strength = 1.0;
uniform vec4 mint : source_color = vec4(0.62, 1.0, 0.86, 1.0);
uniform vec4 brass : source_color = vec4(1.0, 0.74, 0.30, 1.0);

float line(float d, float w) {
	float f = fwidth(d) + 0.002;
	return 1.0 - smoothstep(w, w + f, abs(d));
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q) / max(open, 0.05);
	float an = atan(q.y, q.x);
	float a1 = an + turn;
	float a2 = an - turn * 1.6;
	vec3 col = mint.rgb * line(r - (0.42 + 0.22 * cos(a1 * 8.0)), 0.014);
	col += mint.rgb * line(r - (0.42 - 0.22 * cos(a1 * 8.0)), 0.008) * 0.7;
	float teeth = 0.80 + 0.05 * smoothstep(-0.2, 0.2, sin(a2 * 30.0));
	col += brass.rgb * (1.0 - smoothstep(teeth, teeth + 0.01, r)) * smoothstep(0.72, 0.73, r) * 0.8;
	col += brass.rgb * line(r - 0.94, 0.010);
	float notes = step(0.55, fract(sin(floor(a1 / 6.2832 * 40.0) * 12.9898) * 43758.5)) * step(abs(fract(a1 / 6.2832 * 40.0) - 0.5), 0.33);
	col += mint.rgb * notes * line(r - 0.875, 0.022);
	col += brass.rgb * line(r - 0.12, 0.016);
	col *= 1.0 - smoothstep(0.98, 1.0, r);
	ALBEDO = col * strength * 0.8;
}
