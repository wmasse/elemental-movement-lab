shader_type spatial;
// (ALPHA is written, so these are drawn after the screen-space ink and keep their own thin line)
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// Links of a chain, or lengths of kelp, threaded on a cubic Bezier. Instance 0 is the one nearest the
// far end. The mesh of one link lies along z; COLOR.r: 0 iron / stem, 0.5 leaf, 1 float.
uniform vec3 p0;
uniform vec3 p1;
uniform vec3 p2;
uniform vec3 p3;
uniform float len = 10.0;
uniform float end_gap = 0.0;
uniform float pitch = 0.4;
uniform float kelp = 0.0;
uniform float outline = 0.0;
uniform vec3 c_iron : source_color = vec3(0.27, 0.34, 0.43);
uniform vec3 c_iron_dk : source_color = vec3(0.09, 0.16, 0.22);
uniform vec3 c_iron_lt : source_color = vec3(0.66, 0.80, 0.84);
uniform vec3 c_wet : source_color = vec3(0.16, 0.62, 0.62);
uniform vec3 c_weed : source_color = vec3(0.16, 0.55, 0.35);
uniform vec3 c_weed_dk : source_color = vec3(0.05, 0.29, 0.25);
uniform vec3 c_weed_lt : source_color = vec3(0.66, 0.84, 0.40);
uniform vec3 c_pod : source_color = vec3(0.95, 0.72, 0.20);
uniform vec3 c_foam : source_color = vec3(0.97, 0.97, 0.88);
uniform vec3 c_ink : source_color = vec3(0.025, 0.085, 0.12);
varying vec3 v_n;
varying float v_kind;
varying float v_id;

vec3 bez(float t) {
	float u = 1.0 - t;
	return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3;
}

vec3 dbez(float t) {
	float u = 1.0 - t;
	return 3.0 * u * u * (p1 - p0) + 6.0 * u * t * (p2 - p1) + 3.0 * t * t * (p3 - p2);
}

void vertex() {
	float id = float(INSTANCE_ID);
	float back = end_gap + (id + 0.5) * pitch;              // m from the far end
	float s = len - back;
	float dist0 = length(bez(clamp(s / len, 0.0, 1.0)) - CAMERA_POSITION_WORLD);
	float size = smoothstep(0.0, 0.35, s) * smoothstep(1.0, 5.0, dist0);   // never a wall of iron in the lens
	float far = clamp(dist0 / 11.0, 1.0, 2.4);              // stays readable at the far end
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (kelp > 0.5) {
		float sway = sin(TIME * 7.0 + id * 1.7 + v.z * 5.0) * 0.09 * smoothstep(0.05, 0.4, length(v.xy));
		v.y += sway;
	}
	v += n * outline * max(0.016, dist0 * 0.0017);
	float t = clamp((s + v.z) / len, 0.0, 1.0);
	vec3 T = normalize(dbez(t) + vec3(0.0, 1e-4, 0.0));
	vec3 ref = abs(T.y) > 0.93 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 B = normalize(cross(T, ref));
	vec3 N = cross(T, B);
	// every other link stands across the one before; the kelp winds
	float a = kelp > 0.5 ? id * 1.15 : 0.55 + mod(id, 2.0) * 1.5708;
	vec3 X = B * cos(a) + N * sin(a);
	vec3 Y = N * cos(a) - B * sin(a);
	VERTEX = bez(t) + (X * v.x + Y * v.y) * far * size;
	v_n = normalize(X * n.x + Y * n.y + T * n.z);
	NORMAL = v_n;
	v_kind = COLOR.r;
	v_id = id;
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
	} else {
		vec3 n = normalize(v_n) * (FRONT_FACING ? 1.0 : -1.0);
		float l = dot(n, normalize(vec3(-0.35, 0.80, 0.35)));
		vec3 col;
		if (kelp < 0.5) {
			col = mix(c_iron_dk, c_iron, smoothstep(-0.28, -0.22, l));
			col = mix(col, c_wet, smoothstep(-0.55, -0.62, l) * 0.8);      // the sea shines up from below
			col = mix(col, c_iron_lt, smoothstep(0.62, 0.68, l));
			col = mix(col, c_foam, smoothstep(0.90, 0.93, l));
		} else {
			float leaf = step(0.25, v_kind) * step(v_kind, 0.75);
			float pod = step(0.75, v_kind);
			col = mix(c_weed_dk, c_weed, max(smoothstep(-0.2, -0.14, l), leaf * 0.55));
			col = mix(col, c_weed_lt, leaf * smoothstep(0.55, 0.62, abs(UV.x - 0.5) * 2.0) * 0.8);
			col = mix(col, c_weed_dk, leaf * smoothstep(0.12, 0.08, abs(UV.x - 0.5) * 2.0));
			col = mix(col, mix(c_weed_lt, c_pod, 0.6), pod * smoothstep(-0.3, -0.2, l));
			col = mix(col, c_foam, smoothstep(0.86, 0.90, l) * (1.0 - leaf * 0.5));
		}
		ALBEDO = col;
	}
	ALPHA = 1.0;
}
