shader_type spatial;
// AIR: a drawn cloud puff on a camera-facing quad. A handful of overlapping circles with a
// pale wash, a lilac shade crescent and a violet-grey ink line. `t` (0..1) is its life:
// the bumps shrink apart instead of just fading.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 core : source_color = vec4(0.95, 0.92, 1.0, 1.0);
uniform vec4 body : source_color = vec4(0.74, 0.65, 0.97, 1.0);
uniform vec4 ink : source_color = vec4(0.37, 0.32, 0.60, 1.0);
uniform float t = 0.0;
uniform float seed = 0.0;
uniform float alpha = 1.0;

varying float v_near;

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sc.x, INV_VIEW_MATRIX[1] * sc.y,
			INV_VIEW_MATRIX[2] * sc.z, MODEL_MATRIX[3]);
	v_near = smoothstep(1.2, 3.5, length((VIEW_MATRIX * MODEL_MATRIX[3]).xyz));
}

float cloud(vec2 p, float shrink) {
	float d = 10.0;
	for (int i = 0; i < 6; i++) {
		float fi = float(i);
		float a = fi * 1.047 + seed * 6.283 + sin(fi * 2.4 + seed * 17.0) * 0.35;
		float rr = (i == 0) ? 0.0 : 0.36 + 0.07 * sin(fi * 3.1 + seed * 9.0);
		vec2 c = vec2(cos(a), sin(a) * 0.8) * rr;
		float r = (i == 0) ? 0.46 : 0.27 + 0.06 * sin(fi * 1.7 + seed * 23.0);
		// Later bumps shrink first so the puff breaks up from the edge.
		r -= shrink * (0.30 + 0.07 * fi);
		d = min(d, length(p - c) - r);
	}
	return d;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float shrink = smoothstep(0.25, 1.0, t);
	float grow = mix(0.6, 1.0, smoothstep(0.0, 0.2, t));
	float d = cloud(p / grow, shrink);
	float aa = fwidth(d) * 1.2 + 0.002;
	float a = 1.0 - smoothstep(-aa, 0.0, d);
	if (a < 0.01) {
		discard;
	}
	// Shade crescent on the lower side, light from upper left.
	float d2 = cloud((p + vec2(-0.09, 0.13)) / grow, shrink);
	vec3 col = mix(core.rgb, body.rgb, smoothstep(-0.03, -0.03 + aa, d2));
	col = mix(col, ink.rgb, smoothstep(-0.075 - aa, -0.075, d) * ink.a);
	ALBEDO = col;
	ALPHA = a * alpha * v_near * (1.0 - smoothstep(0.85, 1.0, t));
}
