shader_type spatial;
// "Moth Hour": wing dust instead of the cloud puff: a loose heap of little round scales, lamp-lit in the
// middle and plum at the edge, that thins out as it drifts. Same uniforms as scripts/looks/air/puff.gdshader.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 core : source_color = vec4(1.0, 0.90, 0.62, 1.0);
uniform vec4 body : source_color = vec4(0.72, 0.57, 0.95, 1.0);
uniform vec4 ink : source_color = vec4(0.16, 0.08, 0.28, 1.0);
uniform vec4 lamp : source_color = vec4(1.0, 0.78, 0.30, 1.0);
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

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;
	float open = mix(0.55, 1.0, smoothstep(0.0, 0.25, t));
	vec2 g = p / open * 4.6 + seed * 37.0;
	vec2 cell = floor(g);
	vec4 c = vec4(0.0);
	float aa = fwidth(g.x) * 1.2;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = cell + vec2(float(i), float(j));
			vec2 h = hash2(id);
			vec2 at = id + 0.5 + (h - 0.5) * 0.9;
			vec2 wp = (at - seed * 37.0) / 4.6;             // where this scale lies in the heap, -1..1
			float far = length(wp * vec2(1.0, 1.2)) + (h.x - 0.5) * 0.25;
			float r = 0.52 * smoothstep(0.92, 0.20, far) * (0.55 + 0.6 * h.y);
			r *= 1.0 - smoothstep(0.15 + 0.5 * h.x, 0.55 + 0.45 * h.x, t);
			float d = length(g - at) - r;
			if (r > 0.03 && d < 0.0 + aa) {
				vec3 col = h.y > 0.72 ? lamp.rgb : mix(core.rgb, body.rgb, smoothstep(0.15, 0.60, far + 0.2 * h.x));
				col = mix(col, ink.rgb, smoothstep(-0.10 - aa, -0.10, d) * 0.85);
				float a = 1.0 - smoothstep(0.0, aa, d);
				c = mix(c, vec4(col, 1.0), a);
			}
		}
	}
	// a little haze holds the grains together
	float haze = (1.0 - smoothstep(0.1, 0.85, length(p / open))) * 0.30 * (1.0 - t) ;
	c = mix(vec4(body.rgb, haze), c, c.a);
	if (c.a < 0.01) {
		discard;
	}
	ALBEDO = c.rgb;
	ALPHA = c.a * alpha * v_near;
}
