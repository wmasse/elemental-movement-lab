shader_type spatial;
// "Thousand Folds": a folded paper tape. A copy of scripts/looks/ult_air/stroke.gdshader with the same uniforms: the
// stroke is creased along its length, light and shaded in turn, and its leading end is red.
// AIR ultimate: the air brush stroke (scripts/looks/air/ribbon.gdshader) plus an EYE WINDOW:
// whatever part of a stroke passes between the lens and the hero is cut away, for any camera,
// so the cyclone never hides her.
// AIR: a drawn brush stroke. The mesh is a zero-width strip along a curve (tangent stored
// in NORMAL, UV.x along the curve, UV.y across, UV2.x a baked width taper). The vertex
// stage fattens it toward the camera; the fragment stage cuts a tapering stroke shape with
// a pale core, a lilac body and a violet-grey ink edge, so it reads on bright and dark.
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform, shadows_disabled;

uniform vec4 core : source_color = vec4(0.97, 0.95, 1.0, 1.0);
uniform vec4 body : source_color = vec4(0.70, 0.58, 0.97, 1.0);
uniform vec4 ink : source_color = vec4(0.30, 0.25, 0.56, 1.0);
uniform vec4 verm : source_color = vec4(0.91, 0.25, 0.16, 1.0);
uniform float folds = 12.0;       // creases along the whole stroke (even, so that a ring closes)
uniform float width = 0.14;
uniform float alpha = 1.0;
// Visible window along the stroke, in UV.x.
uniform float head = 1.0;
uniform float tail = 0.0;
uniform float soft_head = 0.04;
uniform float soft_tail = 0.3;
// Dashes: 0 = one solid stroke.
uniform float dash_count = 0.0;
uniform float dash_fill = 0.7;
uniform float scroll = 0.0;
uniform float edge = 0.34;        // share of the half width taken by the ink edge
uniform float tip_bright = 0.8;
uniform float far_boost = 0.0;    // > 0: widen with distance so it stays readable far away
uniform float near_fade = 2.6;    // fully visible beyond this distance from the lens
uniform float max_ang = 0.05;     // widest the stroke may look: width <= distance * max_ang, so a
                                  // stroke passing the lens never balloons into a soft slab

uniform vec3 eye_pos = vec3(0.0, -10000.0, 0.0);   // world position of the hero
uniform float eye_inner = 1.3;    // strokes passing nearer than this to the line lens -> hero are invisible
uniform float eye_outer = 2.7;    // ...and fully visible beyond this (metres)
// The view from inside the storm (her own chase camera): 1 = strokes are kept to the edges of the
// screen, so the middle, where she is going, stays clear. 0 = drawn everywhere (seen from outside).
uniform float view_clear = 0.0;
uniform float view_inner = 0.62;  // share of the half screen that is kept clear ...
uniform float view_outer = 1.02;  // ... strokes are at full strength beyond this

varying float v_near;

void vertex() {
	// Done by hand (not world_vertex_coords) so stretched streaks keep a true tangent.
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = normalize(mat3(MODEL_MATRIX) * NORMAL);
	vec3 to_cam = CAMERA_POSITION_WORLD - wp;
	float dist = length(to_cam);
	vec3 side = cross(t, to_cam / max(dist, 0.001));
	float l = length(side);
	side = l > 0.0001 ? side / l : vec3(0.0);
	float w = width * (1.0 + far_boost * max(dist - 12.0, 0.0));
	w = min(w, dist * max_ang);
	// Fade out right in front of the lens (the camera flies through its own wake).
	v_near = smoothstep(near_fade * 0.3, near_fade, dist);
	// The eye window: only the part in FRONT of the hero is cut.
	vec3 ray = -to_cam / max(dist, 0.001);
	vec3 to_eye = eye_pos - CAMERA_POSITION_WORLD;
	float along = dot(to_eye, ray);
	vec3 off = to_eye - ray * along;
	off.y *= 0.7;                       // she is taller than she is wide
	float win = smoothstep(eye_inner, eye_outer, length(off));
	v_near *= mix(1.0, win, step(dist, along - 0.3));
	vec4 clip = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(wp, 1.0));
	vec2 ndc = clip.xy / max(clip.w, 0.001);
	float edge_k = smoothstep(view_inner, view_outer, length(ndc * vec2(1.0, 0.8)));
	v_near *= mix(1.0, edge_k, view_clear);
	wp += side * (UV.y - 0.5) * w;
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float u = UV.x;
	float v = abs(UV.y * 2.0 - 1.0);
	float w = UV2.x;
	w *= smoothstep(tail, tail + max(soft_tail, 0.0001), u);
	w *= 1.0 - smoothstep(head - max(soft_head, 0.0001), head, u);
	if (dash_count > 0.0) {
		float d = fract(u * dash_count - scroll);
		float e = min(d, dash_fill - d);
		w *= clamp(e / (0.3 * dash_fill) + max(dash_fill - 1.0, 0.0) * 4.0, 0.0, 1.0);
	}
	w = pow(clamp(w, 0.0, 1.0), 0.6);
	if (w < 0.16) {
		discard;
	}
	float aa = fwidth(v) * 1.5 + 0.001;
	float a = 1.0 - smoothstep(w - aa, w, v);
	float e0 = w * (1.0 - edge * 0.72);
	// the tape is folded to and fro: every length of it slants the other way
	float lane = u * folds + (UV.y - 0.5) * 0.9;
	float odd = step(0.5, fract(lane * 0.5));
	vec3 col = mix(core.rgb, body.rgb, odd);
	float fw = fwidth(lane);
	float crease = 1.0 - smoothstep(0.03, 0.03 + fw, min(fract(lane), 1.0 - fract(lane)));
	col = mix(col, mix(body.rgb, ink.rgb, 0.55), crease * step(fw, 0.5));
	// the end that leads
	float tip = step(head - 0.055, u) * step(0.01, tip_bright);
	col = mix(col, verm.rgb, tip);
	col = mix(col, ink.rgb, smoothstep(e0 - aa, e0, v) * ink.a);
	ALBEDO = col;
	ALPHA = a * alpha * v_near;
}
