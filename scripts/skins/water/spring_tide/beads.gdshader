shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// "Spring Tide": moons (collar 0) or crescent collars (collar 1) threaded on the tendril's Bezier.
// Instance 0 is the one nearest the far end. The moons wax from the hand to the hold.
#include "res://scripts/skins/water/spring_tide/moon.gdshaderinc"
uniform vec3 p0;
uniform vec3 p1;
uniform vec3 p2;
uniform vec3 p3;
uniform float len = 10.0;
uniform float end_gap = 0.0;
uniform float pitch = 1.4;
uniform float collar = 0.0;
uniform float outline = 0.0;
uniform float power = 0.0;      // 1: just gripped, a wave of light runs along
uniform vec3 c_lit : source_color = vec3(1.0, 0.96, 0.84);
uniform vec3 c_sea : source_color = vec3(0.70, 0.77, 0.95);
uniform vec3 c_night : source_color = vec3(0.10, 0.13, 0.36);
uniform vec3 c_rim : source_color = vec3(0.62, 0.78, 1.0);
uniform vec3 c_gold : source_color = vec3(0.93, 0.74, 0.34);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);
varying vec3 v_n;
varying vec3 v_no;
varying float v_t;
varying float v_kind;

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
	float s = len - end_gap - (id + 0.5) * pitch;
	float t = clamp(s / len, 0.0, 1.0);
	vec3 c = bez(t);
	float dist = length(c - CAMERA_POSITION_WORLD);
	float size = smoothstep(0.1, 0.9, s) * smoothstep(1.0, 3.5, dist) * clamp(dist / 11.0, 1.0, 2.6);
	vec3 T = normalize(dbez(t) + vec3(0.0, 1e-4, 0.0));
	vec3 ref = abs(T.y) > 0.93 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
	vec3 B = normalize(cross(T, ref));
	vec3 N = cross(T, B);
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (collar > 0.5) {
		// each one turned a little further than the last: seen down the line they make a turning spiral;
		// and leaning, so that they are seen from the side too
		float a = id * 0.75 + TIME * 5.0;
		float l = 0.55;
		v.yz = vec2(v.y * cos(l) - v.z * sin(l), v.y * sin(l) + v.z * cos(l));
		n.yz = vec2(n.y * cos(l) - n.z * sin(l), n.y * sin(l) + n.z * cos(l));
		v.xy = vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a));
		n.xy = vec2(n.x * cos(a) - n.y * sin(a), n.x * sin(a) + n.y * cos(a));
	} else {
		float wave = power * pow(max(0.0, 1.0 - abs(t - (1.0 - power)) * 4.0), 2.0);
		v *= 0.30 * (0.80 + 0.20 * sin(id * 2.4)) * (0.72 + 0.45 * t) * (1.0 + 0.8 * wave);
	}
	v *= size;
	v += n * outline * max(0.014, dist * 0.0018) * step(0.01, size);
	VERTEX = c + B * v.x + N * v.y + T * v.z;
	v_n = normalize(B * n.x + N * n.y + T * n.z);
	NORMAL = v_n;
	v_no = NORMAL;
	v_t = t;
	v_kind = COLOR.r;
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		if (collar > 0.5) {
			float l = dot(normalize(v_n), normalize(vec3(-0.35, 0.80, 0.35)));
			vec3 col = mix(c_sea, c_lit, smoothstep(-0.25, -0.15, l));
			col = mix(col, c_gold, step(0.5, v_kind));
			ALBEDO = col;
		} else {
			ALBEDO = moon_paint(normalize(NORMAL), normalize(v_no), 0.16 + 0.84 * v_t + power * 0.5, c_lit, c_sea, c_night, c_rim);
		}
	}
	ALPHA = 1.0;
}
