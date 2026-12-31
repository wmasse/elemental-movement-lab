shader_type spatial;
render_mode unshaded, depth_draw_always, blend_mix;
uniform vec3 c_deep : source_color = vec3(0.04, 0.17, 0.60);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.88, 0.97, 1.0);
varying float v_pale;

void vertex() {
	v_pale = COLOR.r;
	// Spray is left behind by the player, which means it flies at the chase camera:
	// beads shrink away before they can become big blobs in front of the lens.
	float cd = distance((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz, CAMERA_POSITION_WORLD);
	VERTEX *= smoothstep(1.5, 5.0, cd);
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float ndv = clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
	vec3 col = mix(c_mid, c_light, v_pale);
	col = mix(col, mix(c_deep, c_mid, v_pale), smoothstep(0.42, 0.36, ndv));
	float h = dot(n, normalize(vec3(-0.45, 0.75, 0.5)));
	col = mix(col, c_foam, smoothstep(0.80, 0.84, h));
	ALBEDO = col;
	ALPHA = 1.0;
}
