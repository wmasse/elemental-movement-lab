shader_type spatial;
// "Rose Window": the normal storm, with slivers of coloured glass in the snow.
// WHITEOUT squall: every flake and gust streak of the snow storm around the skater, in one
// draw call. Nothing is simulated: each quad finds its own place from its seed.
//   stream flakes  live in a box that travels with the skater and wrap around inside it, so
//                  the skater flies THROUGH standing snow (it streaks past at her speed)
//   orbit streaks  circle her in a leaning vortex
// A corridor between the camera and the skater is kept clear so she is never hidden.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 center;            // the skater (world)
uniform vec3 offset;            // how far the snow has slid through the box (m, wrapped by the script)
uniform vec3 wind;              // velocity of the snow as the skater sees it (m/s)
uniform float strength = 0.0;   // 0..1 overall
uniform float open = 1.0;       // vortex radius scale (the burst opens it from nothing)
uniform vec3 box = vec3(11.0, 6.0, 11.0);

const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_VIOLET = vec3(0.300, 0.230, 0.820);
const vec3 C_MINT = vec3(0.400, 0.920, 0.720);
const vec3 C_FROST = vec3(0.780, 0.960, 0.950);
const vec3 C_SNOW = vec3(0.940, 0.970, 1.000);
const vec3 C_SNOW_SH = vec3(0.470, 0.540, 0.930);

const vec3 K_ROSE = vec3(0.905, 0.085, 0.290);

varying vec4 cd;
varying vec2 q;
varying float fade;

void vertex() {
	cd = INSTANCE_CUSTOM;
	q = VERTEX.xy;
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 pos;
	vec3 dir;
	float len;
	float wid;
	float f = 1.0;
	float r1 = fract(cd.w * 13.7);
	float r2 = fract(cd.w * 31.3);
	if (cd.w < 0.66) {
		vec3 b2 = box * 2.0;
		vec3 rel = mod(cd.xyz * b2 - offset, b2) - box;
		rel += vec3(sin(TIME * 1.7 + cd.x * 40.0), sin(TIME * 2.3 + cd.y * 40.0), cos(TIME * 1.9 + cd.z * 40.0)) * 0.3;
		f *= 1.0 - smoothstep(0.72, 1.0, length(rel / box));
		pos = center + rel;
		float sp = length(wind);
		dir = wind / max(sp, 0.001);
		len = clamp(sp * 0.032, 0.2, 2.1) * (0.55 + 0.9 * r2);
		wid = 0.028 + 0.034 * r1;
	} else {
		float rate = 2.2 + 1.6 * cd.y;
		float ang = cd.x * 6.2832 + TIME * rate;
		float rad = (2.1 + 2.7 * cd.z) * open;
		float hgt = -0.75 + 3.3 * r1 + 0.3 * sin(TIME * 1.3 + cd.x * 20.0);
		vec3 rel = vec3(cos(ang) * rad, hgt, sin(ang) * rad);
		vec3 tang = vec3(-sin(ang), 0.1, cos(ang));
		// the top of the vortex is blown back by her speed
		rel += wind * 0.018 * (hgt + 0.75);
		pos = center + rel;
		dir = normalize(tang * rad * rate + wind * 0.3);
		len = (1.2 + 1.5 * cd.y) * min(open, 1.0);
		wid = 0.036 + 0.036 * r2;
	}
	// keep her readable: nothing in the corridor camera -> skater, nothing in the lens
	vec3 ab = center - cam;
	float t = clamp(dot(pos - cam, ab) / max(dot(ab, ab), 0.01), 0.0, 1.2);
	f *= smoothstep(0.9, 2.2, length(pos - (cam + ab * t)));
	f *= smoothstep(1.4, 4.0, distance(pos, cam));
	vec3 side = normalize(cross(dir, pos - cam) + vec3(0.0001));
	VERTEX = pos + dir * q.y * len + side * q.x * wid * 2.0;
	fade = f * strength;
}

void fragment() {
	float u = abs(q.x) * 2.0;
	float v = q.y + 0.5;                       // 0 tail .. 1 head
	// a drawn streak: blunt head, long pointed tail
	float w = pow(max(sin(3.14159 * pow(v, 0.6)), 0.0), 0.7);
	float a = 1.0 - smoothstep(w - 0.3, w, u);
	vec3 col = C_SNOW;
	float k = fract(cd.w * 7.77);
	float glass = step(k, 0.42);
	if (k < 0.16) {
		col = C_CYAN;
	} else if (k < 0.27) {
		col = C_VIOLET;
	} else if (k < 0.35) {
		col = K_ROSE;
	} else if (k < 0.42) {
		col = C_MINT;
	} else {
		// white snow carries its blue-violet shadow on the edge, or it vanishes over pale sand
		col = mix(C_SNOW, C_SNOW_SH, smoothstep(0.45, 0.75, u / max(w, 0.05)));
	}
	// a sliver: straight sides, two facets, cut to a point at both ends
	float sl = 0.9 * min(1.0, min(v * 3.0, (1.0 - v) * 5.0));
	a = mix(a, 1.0 - smoothstep(sl - 0.15, sl, u), glass);
	col = mix(col, mix(col, C_SNOW, 0.6), glass * step(q.x, 0.0));
	ALBEDO = col;
	ALPHA = a * fade * 0.92;
}
