shader_type spatial;
// "Moth Hour": the blink of a dash. An eye spot as big as she is opens in the air in front of her, and shuts
// behind her. `lid` 0 shut .. 1 wide open. Faces the way the quad is laid.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 lamp : source_color = vec4(1.0, 0.82, 0.38, 1.0);
uniform vec4 gold : source_color = vec4(0.95, 0.64, 0.14, 1.0);
uniform vec4 cream : source_color = vec4(1.0, 0.95, 0.80, 1.0);
uniform vec4 plum : source_color = vec4(0.33, 0.20, 0.54, 1.0);
uniform vec4 ink : source_color = vec4(0.13, 0.07, 0.24, 1.0);
uniform float lid = 1.0;
uniform float alpha = 1.0;
uniform float near = 4.5;

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float x = clamp(abs(q.x) / 0.96, 0.0, 1.0);
	float h = (1.0 - pow(x, 1.7)) * 0.80 * lid + 0.018 * (1.0 - x);      // half height of the gap between the lids
	float d = abs(q.y) - h;
	float w = fwidth(q.y) + 0.004;
	float r = length(q);
	vec4 c = vec4(0.0);
	// iris, open in the middle so that she flies through a hole and not through a wall
	float in_eye = 1.0 - smoothstep(-w, 0.0, d);
	vec4 iris = vec4(cream.rgb, 0.16);
	iris = mix(iris, vec4(plum.rgb, 0.8), 1.0 - smoothstep(0.70, 0.70 + w, r));
	iris = mix(iris, vec4(gold.rgb, 0.8), 1.0 - smoothstep(0.64, 0.64 + w, r));
	iris = mix(iris, vec4(lamp.rgb, 0.8), 1.0 - smoothstep(0.55, 0.55 + w, r));
	iris = mix(iris, vec4(ink.rgb, 0.9), 1.0 - smoothstep(0.43, 0.43 + w, r));
	iris = mix(iris, vec4(ink.rgb, 0.0), 1.0 - smoothstep(0.39, 0.39 + w, r));
	c = mix(c, iris, in_eye);
	// the lids: a plum line with a gold one inside it
	c = mix(c, vec4(ink.rgb, 1.0), (1.0 - smoothstep(0.085, 0.085 + w, abs(d - 0.045))) * step(x, 0.999));
	c = mix(c, vec4(lamp.rgb, 1.0), (1.0 - smoothstep(0.030, 0.030 + w, abs(d - 0.040))) * step(x, 0.97));
	// lashes of fur
	float n = abs(fract(q.x * 7.0) - 0.5) * 2.0;
	float lash = (0.20 * (1.0 - x) + 0.05) * (1.0 - n);
	c = mix(c, vec4(cream.rgb, 1.0), step(0.12, d) * step(d, 0.12 + lash) * step(x, 0.95));
	if (c.a < 0.01) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA = c.a * alpha * smoothstep(near * 0.45, near, length(VERTEX));
}
