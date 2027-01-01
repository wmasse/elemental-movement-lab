shader_type spatial;
// "Moth Hour": a pool of lamp light on the ground, in three flat steps like the rest of the painting.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 lamp : source_color = vec4(1.0, 0.82, 0.40, 1.0);
uniform float alpha = 1.0;

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float a = atan(q.y, q.x);
	float r = length(q) * (1.0 + 0.03 * sin(a * 7.0 + TIME * 1.1) + 0.02 * sin(a * 11.0 - TIME * 1.7));
	float w = fwidth(r) + 0.004;
	float k = 0.20 * (1.0 - smoothstep(0.96 - w, 0.96, r)) + 0.20 * (1.0 - smoothstep(0.68 - w, 0.68, r)) + 0.16 * (1.0 - smoothstep(0.40 - w, 0.40, r));
	ALBEDO = lamp.rgb;
	ALPHA = k * alpha * smoothstep(1.5, 4.0, length(VERTEX));
}
