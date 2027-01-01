shader_type spatial;
// "Moth Hour": a moth drawn in wing dust (the print of a jump, the blink of a dash, the wings of the
// storm). It beats (`flap`), and goes the way dust does: from the edge inward, grain by grain.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/moth_hour/wing.gdshaderinc"

uniform float flap = 0.0;         // rad the wings are raised toward +Z
uniform float alpha = 1.0;
uniform float fill = 0.5;         // how solid the fields between the drawn lines are
uniform float erode = 0.0;        // 0 whole .. 1 gone
uniform float gilt = 0.0;         // 1: all in lamp light
uniform float near = 3.0;         // m from the lens where it begins to thin out
uniform float view_clear = 0.0;   // 1: kept to the edges of the screen (the wearer's own storm)
uniform float grains = 46.0;

void vertex() {
	float a = flap * (COLOR.r > 0.5 ? 0.82 : 1.0) * (0.75 + 0.5 * min(abs(VERTEX.x), 1.0));
	float x = abs(VERTEX.x);
	VERTEX = vec3(sign(VERTEX.x) * x * cos(a), VERTEX.y, VERTEX.z + x * sin(a));
}

void fragment() {
	float w = fwidth(UV.y) * 0.8 + 0.004;
	vec4 c = wing_pattern(UV, COLOR.r, COLOR.b, fill, w);
	vec2 cell = vec2(UV.x * grains * (0.35 + 0.65 * min(UV.y, 2.0)) , UV.y * grains * 0.34);
	float g = grain(floor(cell) + COLOR.r * 31.0);
	vec2 q = fract(cell) - 0.5;
	// what is left shrinks into round grains before it goes
	float k = erode * 1.9 - (2.0 - UV.y) * 0.45 + 0.02;
	float left = clamp((g - k) * 2.5 + 0.55, 0.0, 1.0);
	if (erode > 0.001 && length(q) > left * 0.75) {
		discard;
	}
	c.rgb = mix(c.rgb, mix(gold.rgb, lamp.rgb * 1.08, smoothstep(0.25, 0.9, dot(c.rgb, vec3(0.34)))), gilt);
	c.rgb = mix(c.rgb, lamp.rgb, clamp(erode * 1.2 - 0.1, 0.0, 0.8));
	float d = length(VERTEX);
	vec2 sc = (SCREEN_UV - 0.5) * vec2(2.0, 1.7);
	float a = c.a * alpha * smoothstep(near * 0.45, near, d);
	a *= mix(1.0, smoothstep(0.34, 0.85, length(sc)), view_clear);
	ALBEDO = c.rgb;
	ALPHA = clamp(a, 0.0, 1.0);
}
