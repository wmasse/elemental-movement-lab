shader_type spatial;
// Tube around the player, seen from inside: drawn streaks rushing past.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

uniform float amount = 0.0;
uniform vec4 col : source_color = vec4(1.0, 0.86, 0.9, 1.0);

float hash1(float x) {
	return fract(sin(x * 91.345) * 47453.5453);
}

void fragment() {
	float cells = 34.0;
	float id = floor(UV.x * cells);
	float f = fract(UV.x * cells);
	float r = hash1(id);
	float r2 = hash1(id + 57.0);
	float ph = fract(UV.y * (0.7 + r2 * 0.6) + TIME * (2.2 + r * 2.0) + r * 9.0);
	float streak = smoothstep(0.0, 0.06, ph) * (1.0 - smoothstep(0.22, 0.42, ph));
	float line = step(abs(f - 0.5), 0.05 + 0.07 * r2) * step(0.5, r);
	float ends = sin(UV.y * PI);
	float a = line * step(0.5, streak) * ends * amount;
	if (a < 0.02) {
		discard;
	}
	ALBEDO = col.rgb;
	ALPHA = a * 0.75;
}
