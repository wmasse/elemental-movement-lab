shader_type spatial;
// "Thousand Folds": a handful of torn paper instead of the cloud puff. The scraps burst apart, tumble and get
// smaller. Same uniforms as scripts/looks/air/puff.gdshader.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 core : source_color = vec4(1.0, 0.985, 0.95, 1.0);
uniform vec4 body : source_color = vec4(0.76, 0.78, 0.95, 1.0);
uniform vec4 ink : source_color = vec4(0.10, 0.12, 0.34, 1.0);
uniform vec4 verm : source_color = vec4(0.91, 0.25, 0.16, 1.0);
uniform vec4 indigo : source_color = vec4(0.20, 0.27, 0.66, 1.0);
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

float h1(float n) {
	return fract(sin(n * 127.1 + seed * 311.7) * 43758.5453);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float aa = fwidth(p.x) * 1.3;
	// the breath of air that carries them
	float r0 = length(p * vec2(1.0, 1.15));
	float haze = (1.0 - smoothstep(0.1, 0.80, r0)) * 0.34 * (1.0 - t);
	vec4 c = vec4(body.rgb, haze);
	for (int i = 0; i < 9; i++) {
		float n = float(i) + 1.0;
		float a = (n + h1(n)) * 2.39996;
		float go = 1.0 - pow(1.0 - t, 2.2);
		float r = (0.16 + 0.60 * h1(n + 20.0)) * mix(0.45, 1.0, go);
		vec2 at = vec2(cos(a), sin(a)) * r - vec2(0.0, 0.18 * t * t);
		float turn = h1(n + 40.0) * 6.28 + t * (5.0 - 10.0 * h1(n + 50.0));
		vec2 q = p - at;
		q = vec2(q.x * cos(turn) - q.y * sin(turn), q.x * sin(turn) + q.y * cos(turn));
		float squash = mix(0.25, 1.0, abs(cos(t * 7.0 + n * 1.7)));
		float s = (0.10 + 0.09 * h1(n + 60.0)) * (1.0 - smoothstep(0.45 + 0.3 * h1(n + 70.0), 1.0, t));
		vec2 e = vec2(s * squash, s * 1.15) - abs(q + vec2(q.y * 0.25, 0.0));
		float d = min(e.x, e.y);
		if (d > -aa && s > 0.012) {
			float pick = h1(n + 80.0);
			vec3 col = pick > 0.86 ? verm.rgb : (pick > 0.74 ? indigo.rgb : core.rgb);
			col = q.x * 1.3 + q.y > 0.0 ? col : mix(col * 0.72, body.rgb, 0.55);
			col = mix(ink.rgb, col, smoothstep(0.018, 0.018 + aa, d));
			c = mix(c, vec4(col, 1.0), smoothstep(-aa, 0.0, d));
		}
	}
	if (c.a < 0.01) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA = c.a * alpha * v_near;
}
