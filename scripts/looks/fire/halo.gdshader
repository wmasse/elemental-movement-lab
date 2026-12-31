shader_type spatial;
// Camera-facing soft glow (fake light) with an optional drawn four-point star for flashes.
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled, fog_disabled;

uniform vec4 col : source_color = vec4(1.0, 0.5, 0.2, 1.0);
uniform float intensity = 1.0;
uniform float star = 0.0;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float d = length(q);
	float g = pow(clamp(1.0 - d, 0.0, 1.0), 2.0);
	float sp = clamp(1.0 - (abs(q.x) * abs(q.y) * 60.0 + d * 0.9), 0.0, 1.0);
	float a = g + star * step(0.25, sp) * (0.6 + 0.4 * step(0.6, sp));
	ALBEDO = col.rgb;
	ALPHA = clamp(a * intensity, 0.0, 1.0);
}
