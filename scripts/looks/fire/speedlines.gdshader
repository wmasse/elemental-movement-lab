shader_type spatial;
// Tube around the player, seen from inside: drawn flame darts rushing past. Each dart is a tapered
// stroke (fat head, thin tail) in ember or plasma colours, not a white ruler line.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float amount = 0.0;
uniform vec4 col : source_color = vec4(1.0, 0.86, 0.55, 1.0);
uniform vec4 col2 : source_color = vec4(1.0, 0.45, 0.62, 1.0);

float hash1(float x) {
	return fract(sin(x * 91.345) * 47453.5453);
}

void fragment() {
	float cells = 22.0;
	float id = floor(UV.x * cells);
	float f = fract(UV.x * cells) - 0.5;
	float r = hash1(id);
	float r2 = hash1(id + 57.0);
	float ph = fract(UV.y * (0.6 + r2 * 0.5) + TIME * (1.9 + r * 1.8) + r * 9.0);
	// Along the dart: 0 at the tail, 1 at the head. Only part of each lane holds a dart.
	float span = 0.07 + 0.07 * r2;
	float k = ph / span;
	float on = step(k, 1.0) * step(0.42, r);
	// Tapered width with a rounded head and a slight curve.
	float w = (0.05 + 0.1 * r2) * pow(k, 0.6) * (1.0 - smoothstep(0.86, 1.0, k));
	float bend = (r - 0.7) * 0.5 * (1.0 - k) * (1.0 - k);
	float d = abs(f - bend);
	float ends = sin(UV.y * PI);
	float a = on * step(d, w) * ends;
	if (a * amount < 0.02) {
		discard;
	}
	// Hot centre line in the fatter darts.
	vec3 c = mix(col2.rgb, col.rgb, step(0.5, r2));
	c = mix(c, vec3(1.0, 0.97, 0.85), step(d, w * 0.35) * step(0.6, k));
	ALBEDO = c;
	ALPHA = a * amount * 0.8;
}
