shader_type spatial;
// The ink chamber of a weapon or a chest: liquid colour behind thick glass. Opaque on purpose (the
// style outlines only opaque things): depth comes from a dark middle, a pale rim and slow swirls.
render_mode cull_back, ambient_light_disabled;

global uniform vec4 style_horizon;

uniform vec4 ink_color : source_color = vec4(0.25, 0.65, 0.95, 1.0);
uniform float glow = 0.55;
uniform float speed = 0.35;
uniform float grain = 26.0;        // swirls per metre

varying vec3 v_p;

float hash(vec3 p) {
	p = fract(p * 0.3183 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	v_p = VERTEX;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	float face = clamp(dot(n, VIEW), 0.0, 1.0);
	vec3 p = v_p * grain;
	p += 1.4 * noise(p * 0.6 + vec3(0.0, TIME * speed * 0.7, TIME * speed));
	float a = noise(p * vec3(1.0, 1.0, 0.55) + vec3(0.0, -TIME * speed, TIME * speed * 0.6));
	float swirl = smoothstep(0.42, 0.70, a);
	vec3 deep = ink_color.rgb * 0.30;
	vec3 body = mix(deep, ink_color.rgb, 0.30 + 0.70 * swirl);
	body = mix(body, mix(ink_color.rgb, vec3(1.0), 0.55), smoothstep(0.78, 0.9, a) * 0.8);
	float rim = pow(1.0 - face, 2.2);
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
	vec3 glass = style_horizon.rgb * (0.55 * smoothstep(0.35, 0.5, r.y) * (0.25 + 0.75 * rim) + 0.25 * rim);
	ALBEDO = body * 0.5 * mix(0.5, 1.0, COLOR.r);
	EMISSION = body * (0.30 + glow) * mix(0.6, 1.0, COLOR.r) + glass;
	ROUGHNESS = 0.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float nh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	SPECULAR_LIGHT += LIGHT_COLOR / PI * smoothstep(0.975, 0.99, nh) * 1.4 * ATTENUATION;
}
