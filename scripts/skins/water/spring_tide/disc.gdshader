shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;
// "Spring Tide": the rest of the moon inside his crescent. It fills when he raises the sea.
uniform float phase = 0.0;      // 0 only the crescent .. 1 full
uniform float fade = 1.0;
uniform vec3 c_lit : source_color = vec3(1.0, 0.95, 0.80);
uniform vec3 c_sea : source_color = vec3(0.74, 0.80, 0.97);
uniform vec3 c_line : source_color = vec3(0.90, 0.74, 0.38);
varying float v_near;

void vertex() {
	v_near = smoothstep(1.6, 3.2, length((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD));
}

void fragment() {
	// UV 0..1 over the disc; the crescent's belly is at the lower left of the plane
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	vec2 open = vec2(0.616, 0.788);
	float along = dot(p, open);
	float across = dot(p, vec2(-open.y, open.x));
	float lim = sqrt(max(1.0 - across * across, 0.0));
	float edge = mix(-1.05, 1.02, phase) * lim;
	float m = smoothstep(1.0, 0.985, r) * smoothstep(edge + 0.02, edge - 0.02, along);
	vec3 col = c_lit;
	float sea = smoothstep(0.24, 0.225, length(p - vec2(0.10, -0.22)));
	sea = max(sea, smoothstep(0.16, 0.148, length(p - vec2(0.36, 0.22))));
	sea = max(sea, smoothstep(0.11, 0.10, length(p - vec2(-0.22, 0.30))));
	sea = max(sea, smoothstep(0.08, 0.072, length(p - vec2(0.02, 0.60))));
	col = mix(col, c_sea, sea);
	col = mix(col, c_line, smoothstep(0.045, 0.03, abs(along - edge)) * step(phase, 0.995));
	ALBEDO = col;
	ALPHA = m * fade * v_near;
}
