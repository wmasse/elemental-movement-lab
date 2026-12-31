shader_type spatial;
// AIR: the faint body of an updraft. Thin rising dashes on a cylinder, strongest at the
// silhouette, so the column has a readable mass from far away without being a solid tube.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.80, 0.72, 0.98, 1.0);
uniform float alpha = 1.0;
uniform float reveal = 1.0;
uniform float time_off = 0.0;

varying vec3 v_n;
varying vec3 v_v;

void vertex() {
	v_n = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	v_v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float h = 1.0 - UV.y;   // 0 at the base, 1 at the top
	float lanes = 14.0;
	float lane = floor(UV.x * lanes);
	float lx = abs(fract(UV.x * lanes) - 0.5) * 2.0;
	float rnd = fract(sin(lane * 12.9898) * 43758.5453);
	float sp = 0.10 + 0.08 * rnd;
	float d = fract(h * (1.6 + rnd) - (TIME + time_off) * sp * 2.0 + rnd * 7.0);
	float len = 0.45;
	float e = min(d, len - d) / (0.5 * len);
	float w = pow(clamp(e, 0.0, 1.0), 0.6) * 0.16;
	float aa = fwidth(lx) * 1.5 + 0.001;
	float stroke = 1.0 - smoothstep(w - aa, w, lx);
	if (w < 0.01) {
		stroke = 0.0;
	}
	float rim = 1.0 - abs(dot(normalize(v_n), normalize(-v_v)));
	float env = smoothstep(0.0, 0.08, h) * (1.0 - smoothstep(0.75, 1.0, h)) * step(h, reveal);
	// From far away the strokes get small, so the body carries more of the read.
	float far = clamp((length(v_v) - 25.0) / 45.0, 0.0, 1.0);
	float wash = (0.05 + 0.16 * pow(rim, 3.0)) * (1.0 + 1.6 * far);
	ALBEDO = tint.rgb;
	ALPHA = clamp((stroke * 0.5 + wash) * env * alpha, 0.0, 1.0);
}
