shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;
// The light of the lantern: an open cone along z (UV.y 0 at the lens, 1 at the end), in three flat steps.
uniform vec3 col : source_color = vec3(1.0, 0.92, 0.60);
uniform float power = 0.5;
varying float v_near;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_near = smoothstep(1.2, 3.0, length(w - CAMERA_POSITION_WORLD));
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float ndv = abs(dot(n, normalize(VIEW)));
	float y = UV.y;
	float a = (1.0 - smoothstep(0.0, 1.0, y)) * smoothstep(0.02, 0.30, ndv);
	// paper layers instead of a smooth fade
	a = 0.45 * smoothstep(0.10, 0.14, a) + 0.30 * smoothstep(0.36, 0.40, a) + 0.25 * smoothstep(0.66, 0.70, a);
	// looking down the axis both walls of the cone lie over everything: let it go
	vec3 axis = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
	float along = abs(dot(axis, normalize(VIEW)));
	ALBEDO = col;
	ALPHA = a * power * v_near * (1.0 - 0.92 * smoothstep(0.66, 0.95, along));
}
