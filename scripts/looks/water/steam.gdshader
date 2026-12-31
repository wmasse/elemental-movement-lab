shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// Drawn steam wisps: wavy tapered ribbons that rise and thin out. One multimesh of quads.
uniform float t = 0.0;
uniform float rise = 3.0;
varying float v_seed;

void vertex() {
	v_seed = INSTANCE_CUSTOM.x;
	float tt = clamp(t * (0.8 + 0.4 * v_seed), 0.0, 1.0);
	vec3 v = VERTEX;
	v.x *= 0.9 + tt * 0.6;
	v.y = v.y * (0.6 + tt * 0.9) + rise * (1.0 - (1.0 - tt) * (1.0 - tt)) + 0.6;
	VERTEX = v;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], vec4(0.0, 1.0, 0.0, 0.0), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	float y = 1.0 - UV.y;            // 0 at the bottom, 1 at the top
	float tt = clamp(t * (0.8 + 0.4 * v_seed), 0.0, 1.0);
	float ph = v_seed * 6.28;
	float cx = 0.5 + 0.2 * sin(y * 5.5 + ph + tt * 4.0) * (0.3 + y * 0.7);
	float lo = tt * 0.75;
	float span = clamp((y - lo) / max(1.0 - lo, 0.01), 0.0, 1.0);
	float w = 0.12 * sin(3.14159 * span) * (1.0 - tt * 0.6);
	float d = abs(UV.x - cx);
	float aa = fwidth(d) * 1.2 + 0.001;
	float m = smoothstep(w + aa, w - aa, d) * step(0.001, span);
	vec3 col = mix(vec3(0.72, 0.86, 1.0), vec3(0.96, 0.99, 1.0), step(cx - 0.02, UV.x));
	ALBEDO = col;
	ALPHA = m * 0.85 * (1.0 - smoothstep(0.6, 1.0, tt));
}
