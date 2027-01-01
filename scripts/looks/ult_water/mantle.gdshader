shader_type spatial;
// The water mantle on the hero's back that the octopus arms of the water ultimate grow from:
// a small bell of cobalt water in the same flat washes as the arms, with a drawn highlight.
// Its ink line is the second pass (outline = 1: the back faces, pushed out).
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;

uniform float outline = 0.0;
uniform float t = 0.0;
uniform float alpha = 0.78;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

varying float v_fade;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float dist = length(wp - CAMERA_POSITION_WORLD);
	// a slow wobble, so it reads as held water
	VERTEX += NORMAL * 0.03 * sin(t * 2.3 + VERTEX.y * 7.0 + VERTEX.x * 5.0);
	VERTEX += NORMAL * outline * max(0.03, dist * 0.0028);
	v_fade = smoothstep(1.3, 3.2, dist);
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = alpha * v_fade;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		vec3 col = c_mid;
		col = mix(col, c_deep, smoothstep(0.5, 0.45, ndv));
		col = mix(col, c_light, smoothstep(0.84, 0.88, ndv) * 0.5);
		vec3 l = normalize((VIEW_MATRIX * vec4(-0.45, 0.75, 0.5, 0.0)).xyz);
		float h = dot(normalize(NORMAL), l);
		col = mix(col, c_foam, smoothstep(0.9, 0.92, h));
		ALBEDO = col;
		ALPHA = alpha * v_fade * mix(0.8, 1.0, smoothstep(0.1, 0.5, ndv));
	}
}
