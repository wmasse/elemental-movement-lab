shader_type spatial;
// "Moth Hour": one scale of the dust that falls from her wings (particles on the rig).
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float d = abs(q.x) * 1.35 + abs(q.y);
	if (d > 1.0) {
		discard;
	}
	ALBEDO = mix(COLOR.rgb, vec3(0.03, 0.01, 0.07), step(0.66, d) * 0.9);
	ALPHA = COLOR.a * smoothstep(1.0, 2.6, length(VERTEX));
}
