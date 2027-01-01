shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// "Stonebake": a drawn puff of steam from the chimney, or a spark. Particles: COLOR.rgb fill, COLOR.a what is
// left of its life (1 new, 0 gone), INSTANCE_CUSTOM is not used.

uniform vec3 ink : source_color = vec3(0.45, 0.30, 0.30);
uniform float spark = 0.0;

varying float v_rnd;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	v_rnd = fract(float(INSTANCE_ID) * 0.617);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float age = 1.0 - COLOR.a;
	float d;
	if (spark > 0.5) {
		d = abs(p.x) + abs(p.y) - 0.9 * COLOR.a;
	} else {
		float j = v_rnd * 6.283;
		d = length(p - vec2(0.0, 0.16)) - 0.44;
		d = min(d, length(p - vec2(0.36 * cos(j), -0.14)) - 0.36);
		d = min(d, length(p - vec2(-0.36, -0.10 + 0.1 * sin(j))) - 0.34);
		d = min(d, length(p - vec2(0.05, -0.36)) - 0.30);
		// eaten from below as it cools
		d = max(d, 0.95 * smoothstep(0.35, 1.0, age) - length(p - vec2(0.25 * cos(j), -0.5)));
	}
	if (d > 0.0) {
		discard;
	}
	vec3 col = COLOR.rgb * mix(vec3(0.86, 0.80, 0.84), vec3(1.0), step(-0.18, p.y + 0.25 * p.x));
	if (spark < 0.5) {
		col = mix(col, ink, step(-0.085, d));
	}
	ALBEDO = col;
}
