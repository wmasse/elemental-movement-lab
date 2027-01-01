shader_type spatial;
// "Thousand Folds": a great envelope thrown open in front of a dash. Four flaps on a striped frame; she goes
// through the middle. The mesh gives UV.x = along the edge 0..1, UV.y = 0 the hinge .. 1 the point of the flap,
// COLOR.r = which side (0, .25, .5, .75), COLOR.g = 1 on the frame (UV.y = across it).
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
#include "res://scripts/skins/air/thousand_folds/paper.gdshaderinc"

uniform float open = 0.0;         // 0 shut .. 1 thrown open
uniform float alpha = 1.0;
uniform float near = 4.5;
uniform float burst = 0.0;        // 0..1: the flaps fly off

void vertex() {
	float side = floor(COLOR.r * 4.0 + 0.5);
	float a = side * PI * 0.5;
	vec2 n = vec2(cos(a), sin(a));             // from the middle to this edge
	vec2 t = vec2(-n.y, n.x);
	float s = (UV.x - 0.5) * 2.0;
	if (COLOR.g > 0.5) {
		float r = 1.0 + UV.y * 0.14;
		VERTEX = vec3((n + t * s) * r * (1.0 + 0.25 * burst), 0.0);
	} else {
		// each flap waits a little for the one before
		float o = clamp(open * 1.45 - side * 0.15, 0.0, 1.0);
		float ang = o * 2.55;
		float h = UV.y * 1.02;
		vec2 p = n * (1.0 - h * cos(ang)) + t * s * (1.0 - UV.y);
		VERTEX = vec3(p * (1.0 + 0.35 * burst), -h * sin(ang) - burst * 0.5);
	}
}

void fragment() {
	float side = floor(COLOR.r * 4.0 + 0.5);
	float odd = mod(side, 2.0);
	vec3 ground = mix(paper.rgb, fold_c.rgb, odd);
	vec3 c = ground;
	if (COLOR.g > 0.5) {
		c = stripes(UV.x * 20.0, UV.y * 1.0, paper.rgb);
		float w = fwidth(UV.y) + 0.01;
		c = mix(ink.rgb, c, smoothstep(0.10, 0.10 + w, min(UV.y, 1.0 - UV.y)));
	} else {
		float s = abs(UV.x - 0.5) * 2.0 * (1.0 - UV.y);
		float d = (1.0 - UV.y) - s;              // distance from the slanted edge
		float w = fwidth(d) + 0.004;
		c = d < 0.17 ? stripes(UV.y * 12.0, d * 4.0, ground) : c;
		float wr = script_at(vec2(UV.x * 22.0, UV.y * 13.0)) * step(0.30, d) * step(0.10, UV.y);
		c = mix(c, written.rgb, wr);
		c = mix(ink.rgb, c, smoothstep(0.035, 0.035 + w, d));
		c = mix(ink.rgb, c, smoothstep(0.02, 0.035, UV.y));
	}
	ALBEDO = c;
	ALPHA = alpha * (1.0 - burst) * smoothstep(near * 0.45, near, length(VERTEX));
}
