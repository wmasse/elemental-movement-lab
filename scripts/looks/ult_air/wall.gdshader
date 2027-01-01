shader_type spatial;
// AIR ultimate: the body of the cyclone. A unit cylinder that the vertex stage shapes into a
// funnel (wide above the hero, a narrow tail down to the ground that bends behind when she
// moves) and the fragment stage fills with drawn, tapering wind streaks that wind round it.
// No solid tube: only the streaks and a faint wash at the silhouette, everything fading close
// to the lens and thinned in the band around the hero so she is never hidden.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 core : source_color = vec4(0.97, 0.95, 1.0, 1.0);
uniform vec4 body : source_color = vec4(0.72, 0.62, 0.97, 1.0);
uniform vec4 ink : source_color = vec4(0.37, 0.32, 0.60, 1.0);
uniform float alpha = 1.0;
uniform float reveal = 1.0;       // 0..1: drawn from the ground up
uniform float y_top = 5.0;        // metres above the hero
uniform float y_bot = -1.0;       // metres below (negative)
uniform float r_mid = 4.2;        // radius level with the hero
uniform float r_top = 5.6;
uniform float r_bot = 1.6;
uniform vec2 bend = vec2(0.0);    // sideways offset of the foot of the tail
uniform float spin = 0.0;         // accumulated turn (radians)
uniform float eye_dim = 0.45;     // strength left in the band around the hero
uniform float near_fade = 7.0;
uniform vec3 eye_pos = vec3(0.0, -10000.0, 0.0);   // world position of the hero
uniform float eye_inner = 1.5;
uniform float eye_outer = 3.2;
uniform float view_clear = 0.0;   // 1 = seen from inside (her own camera): kept to the edges of the screen

varying float v_y;
varying float v_h;
varying vec3 v_n;
varying vec3 v_v;
varying vec3 v_w;

void vertex() {
	float h = clamp(VERTEX.y + 0.5, 0.0, 1.0);   // 0 at the foot, 1 at the top (unit-height cylinder)
	float y = mix(y_bot, y_top, h);
	float r;
	vec2 off = vec2(0.0);
	if (y >= 0.0) {
		r = mix(r_mid, r_top, y / max(y_top, 0.01));
	} else {
		float k = clamp(y / min(y_bot, -0.01), 0.0, 1.0);
		r = mix(r_mid, r_bot, smoothstep(0.0, 1.0, k));
		off = bend * k * k;
	}
	vec2 d = normalize(VERTEX.xz + vec2(0.00001, 0.0));
	VERTEX = vec3(d.x * r + off.x, y, d.y * r + off.y);
	NORMAL = vec3(d.x, 0.0, d.y);
	v_y = y;
	v_h = h;
	v_n = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	v_v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float ang = UV.x;
	float turn = spin / 6.2831853;
	// Helical lanes (two starts, so the pattern closes round the seam) that climb slowly.
	float across = v_y * 0.42 + ang * 2.0 - TIME * 0.55;
	float lx = abs(fract(across) - 0.5) * 2.0;
	// Width along each lane: two sine trains running round the column at different rates
	// make streaks that swell and taper to points, never a continuous stripe.
	float a1 = (ang - turn) * 6.2831853;
	float m = sin(a1 * 2.0 + v_y * 0.9) * 0.62 + sin(a1 * 3.0 - v_y * 0.55 + TIME * 1.3) * 0.38;
	float w = smoothstep(0.05, 0.95, m * 0.5 + 0.5) * 0.46;
	float aa = fwidth(lx) * 1.5 + 0.002;
	float stroke = (w < 0.04) ? 0.0 : 1.0 - smoothstep(w - aa, w, lx);
	float inner = (w < 0.04) ? 0.0 : 1.0 - smoothstep(w * 0.45 - aa, w * 0.45, lx);
	float edge = (w < 0.04) ? 0.0 : smoothstep(w * 0.78 - aa, w * 0.78, lx);

	float rim = 1.0 - abs(dot(normalize(v_n), normalize(-v_v)));
	float dist = length(v_v);
	float near = smoothstep(near_fade * 0.35, near_fade, dist);
	// The eye window: nothing is drawn between the lens and the hero.
	vec3 ray = normalize(v_w - CAMERA_POSITION_WORLD);
	vec3 to_eye = eye_pos - CAMERA_POSITION_WORLD;
	float along = dot(to_eye, ray);
	vec3 offv = to_eye - ray * along;
	offv.y *= 0.7;
	near *= mix(1.0, smoothstep(eye_inner, eye_outer, length(offv)), step(dist, along - 0.3));
	vec2 sc = (SCREEN_UV - 0.5) * vec2(2.0, 1.6);
	near *= mix(1.0, smoothstep(0.7, 1.1, length(sc)) * 0.6, view_clear);
	float far = clamp((dist - 25.0) / 45.0, 0.0, 1.0);
	// Thinner in the band level with the hero: the eye.
	float eye = mix(eye_dim, 1.0, smoothstep(1.6, 3.4, abs(v_y - 0.4)));
	float env = smoothstep(0.0, 0.06, v_h) * (1.0 - smoothstep(0.72, 1.0, v_h)) * step(v_h, reveal + 0.001);
	float wash = (0.03 + 0.12 * pow(rim, 3.0)) * (1.0 + 1.5 * far);

	vec3 col = mix(body.rgb, core.rgb, inner);
	col = mix(col, ink.rgb, edge * stroke * 0.8);
	col = mix(body.rgb, col, stroke);
	ALBEDO = col;
	ALPHA = clamp((stroke * 0.5 + wash) * env * eye * near * alpha, 0.0, 1.0);
}
