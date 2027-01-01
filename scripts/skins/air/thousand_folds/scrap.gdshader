shader_type spatial;
// "Thousand Folds": a scrap of paper that comes off her blades at speed (particles on the rig).
// INSTANCE_CUSTOM.x = its turn, .y = its age.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

varying float v_s;

void vertex() {
	float a = INSTANCE_CUSTOM.x;
	float s = length(MODEL_MATRIX[0].xyz);
	float tumble = cos(a * 1.7);
	v_s = tumble;
	vec2 q = vec2(VERTEX.x * mix(0.18, 1.0, abs(tumble)), VERTEX.y);
	q = vec2(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a));
	VERTEX = vec3(q, 0.0);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 e = min(UV, 1.0 - UV);
	vec3 c = COLOR.rgb * (UV.x + UV.y * 0.6 > 0.8 ? 1.0 : 0.80);
	c *= v_s > 0.0 ? 1.0 : 0.86;
	ALBEDO = mix(vec3(0.01, 0.012, 0.09), c, step(0.13, min(e.x, e.y)));
	ALPHA = COLOR.a * smoothstep(1.0, 2.6, length(VERTEX));
}
