shader_type spatial;
// Ribbon left behind in flight. UV.x = age 0..1, UV.y = across, UV2.x = metres along the path.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform vec4 c0 : source_color = vec4(1.0, 0.82, 0.3, 1.0);
uniform vec4 c1 : source_color = vec4(1.0, 0.55, 0.12, 1.0);
uniform vec4 c2 : source_color = vec4(0.95, 0.2, 0.55, 1.0);
uniform vec4 c3 : source_color = vec4(0.55, 0.16, 0.75, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float age = UV.x;
	float c = abs(UV.y - 0.5) * 2.0;
	float side = sign(UV.y - 0.5);
	// Slow, uneven waves down each edge so it reads as a drawn lick of flame, not a strip.
	float n1 = vnoise(vec2(UV2.x * 0.35 - TIME * 0.9, side * 7.0 + 5.0));
	float n2 = vnoise(vec2(UV2.x * 1.3 - TIME * 1.6, UV.y * 2.0));
	float w = smoothstep(0.0, 0.05, age) * mix(1.0, 0.1, pow(age, 0.7)) * (0.55 + 0.6 * n1);
	if (c > w) {
		discard;
	}
	// Hot down the middle, cooler at the edges and with age: the same nesting as the flames.
	float k = age + c / max(w, 0.001) * 0.42 + (n2 - 0.5) * 0.12;
	vec3 col = c0.rgb;
	col = mix(col, c1.rgb, step(0.22, k));
	col = mix(col, c2.rgb, step(0.46, k));
	col = mix(col, c3.rgb, step(0.74, k));
	// Drawn edge: the outer rim is always the dark plasma, like the outline of a brush stroke.
	col = mix(col, mix(c3.rgb, vec3(0.3, 0.05, 0.4), 0.35), step(0.8, c / max(w, 0.001)) * step(age, 0.6));
	ALBEDO = col;
	// Never a wall of colour in the chase camera's face: fade out close to the lens.
	float near = smoothstep(2.5, 7.5, length(VERTEX));
	ALPHA = (1.0 - smoothstep(0.62, 1.0, age)) * 0.92 * near;
}
