shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;
// "Stonebake": the ring of flour that rolls out from the slam. A ring of radius 1 (UV.x round it, UV.y round its
// section); t 0..1 opens it, swells it into puffs and eats it away.

instance uniform float t = 0.0;

uniform vec3 flour : source_color = vec3(1.0, 0.98, 0.93);
uniform vec3 shade : source_color = vec3(0.93, 0.84, 0.74);
uniform vec3 low : source_color = vec3(0.80, 0.66, 0.60);
uniform vec3 ink : source_color = vec3(0.42, 0.25, 0.22);
uniform float reach = 5.6;

varying float v_lump;
varying float v_dist;
varying vec3 v_n;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	float open = 1.0 - pow(1.0 - t, 2.6);
	float r = mix(0.9, reach, open);
	float a = UV.x * 6.2831853;
	float s = UV.y * 6.2831853;
	float id = UV.x * 22.0;
	float lump = abs(sin(id * 3.14159)) * (0.7 + 0.5 * hash(vec2(floor(id), 1.0)));
	float th = (0.18 + 0.30 * sin(min(t * 2.2, 1.0) * 1.5708)) * (0.55 + 0.75 * lump) * (1.0 - smoothstep(0.55, 1.0, t) * 0.9);
	// it turns over as it runs
	float curl = s - t * 5.0;
	float wob = 1.0 + 0.16 * sin(curl * 3.0 + id * 2.0);
	vec3 o = vec3(cos(a), 0.0, sin(a));
	vec3 n = o * cos(s) + vec3(0.0, 1.0, 0.0) * sin(s);
	VERTEX = o * r + n * th * wob + vec3(0.0, th * 0.7, 0.0);
	v_n = normalize(n + vec3(-sin(a), 0.0, cos(a)) * cos(id * 3.14159) * sign(sin(id * 3.14159)) * -0.6);
	NORMAL = v_n;
	v_lump = lump;
	v_dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	// the lens looks through it, never into it
	if (v_dist < 3.0) {
		discard;
	}
	vec2 g = vec2(UV.x * 48.0, UV.y * 7.0 - t * 4.0);
	vec2 i = floor(g);
	vec2 f = fract(g);
	f = f * f * (3.0 - 2.0 * f);
	float n = mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
	if (n < smoothstep(0.35, 1.0, t) * 1.1 - 0.1) {
		discard;
	}
	float l = dot(normalize(v_n), normalize(vec3(0.45, 0.85, 0.25)));
	vec3 col = mix(low, shade, step(-0.25, l + (n - 0.5) * 0.25));
	col = mix(col, flour, step(0.22, l + (n - 0.5) * 0.25));
	col = mix(col, ink, step(v_lump, 0.05) * 0.5);
	float rim = dot(normalize(NORMAL), VIEW);
	col = mix(col, ink, step(rim, 0.20) * 0.6);
	ALBEDO = col;
}
