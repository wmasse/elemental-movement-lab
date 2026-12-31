shader_type spatial;
// AIR: a drawn cloud puff on a camera-facing quad. A handful of overlapping circles with a
// pale wash, a lilac shade crescent and a violet-grey ink line. `t` (0..1) is its life.
// It does not shrink into a ball: it is hollowed out from one side by a growing bite (and
// nicked by a second), so it thins into a curled crescent and then a pair of arcs, the way
// hand-drawn smoke is dissipated, while the whole shape slowly rolls.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 core : source_color = vec4(0.97, 0.95, 1.0, 1.0);
uniform vec4 body : source_color = vec4(0.72, 0.62, 0.97, 1.0);
uniform vec4 ink : source_color = vec4(0.30, 0.25, 0.56, 1.0);
uniform float t = 0.0;
uniform float seed = 0.0;
uniform float alpha = 1.0;

varying float v_near;

void vertex() {
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sc.x, INV_VIEW_MATRIX[1] * sc.y,
			INV_VIEW_MATRIX[2] * sc.z, MODEL_MATRIX[3]);
	v_near = smoothstep(1.5, 4.5, length((VIEW_MATRIX * MODEL_MATRIX[3]).xyz));
}

float cloud(vec2 p, float shrink) {
	float d = 10.0;
	for (int i = 0; i < 6; i++) {
		float fi = float(i);
		float a = fi * 1.047 + seed * 6.283 + sin(fi * 2.4 + seed * 17.0) * 0.35;
		float rr = (i == 0) ? 0.0 : 0.36 + 0.07 * sin(fi * 3.1 + seed * 9.0);
		vec2 c = vec2(cos(a), sin(a) * 0.8) * rr;
		float r = (i == 0) ? 0.46 : 0.27 + 0.06 * sin(fi * 1.7 + seed * 23.0);
		r -= shrink * 0.07;
		d = min(d, length(p - c) - r);
	}
	return d;
}

// The puff with its bites taken out. e = 0..1 erosion.
float shape(vec2 p, float e) {
	float d = cloud(p, e);
	float ha = seed * 31.0;
	vec2 hd = vec2(cos(ha), sin(ha));
	float bite = length(p - hd * (1.15 - 0.72 * e)) - (0.2 + 0.72 * e);
	vec2 hd2 = vec2(-hd.y, hd.x) * (fract(seed * 7.3) > 0.5 ? 1.0 : -1.0);
	float e2 = smoothstep(0.35, 1.0, e);
	float nick = length(p - (hd2 * (1.0 - 0.3 * e2) - hd * 0.25)) - (0.1 + 0.36 * e2);
	return max(d, -min(bite, nick));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float e = smoothstep(0.18, 1.0, t);
	float grow = mix(0.6, 1.0, smoothstep(0.0, 0.2, t));
	// Slow roll, each puff its own way.
	float ra = (fract(seed * 13.7) - 0.5) * 2.4 * t;
	vec2 q = mat2(vec2(cos(ra), sin(ra)), vec2(-sin(ra), cos(ra))) * p / grow;
	float d = shape(q, e);
	float aa = fwidth(d) * 1.2 + 0.002;
	float a = 1.0 - smoothstep(-aa, 0.0, d);
	if (a < 0.01) {
		discard;
	}
	// Shade crescent on the lower side, light from upper left.
	float d2 = cloud(q + vec2(-0.09, 0.13), e);
	vec3 col = mix(core.rgb, body.rgb, smoothstep(-0.03, -0.03 + aa, d2));
	col = mix(col, ink.rgb, smoothstep(-0.075 - aa, -0.075, d) * ink.a);
	ALBEDO = col;
	ALPHA = a * alpha * v_near * (1.0 - smoothstep(0.88, 1.0, t));
}
