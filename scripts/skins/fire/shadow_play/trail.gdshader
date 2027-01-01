shader_type spatial;
// "Shadow Play": the ribbon left in flight is a long strip of pierced hide with flame hooks down both
// edges. UV.x = age 0..1, UV.y = across, UV2.x = metres along the path.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform vec4 c0 : source_color = vec4(1.0, 0.94, 0.70, 1.0);      // the light in the holes
uniform vec4 c1 : source_color = vec4(1.0, 0.62, 0.15, 1.0);      // inlay
uniform vec4 c2 : source_color = vec4(0.66, 0.13, 0.08, 1.0);      // hide
uniform vec4 c3 : source_color = vec4(0.36, 0.06, 0.07, 1.0);      // the cut edge

void fragment() {
	float age = UV.x;
	float c = abs(UV.y - 0.5) * 2.0;
	float w = smoothstep(0.0, 0.05, age) * mix(1.0, 0.16, pow(age, 0.8));
	float s = UV2.x * 0.85;
	float f = fract(s);
	float hook = mix(0.55, 1.0, pow(f, 1.7));
	float d = c - w * hook;
	if (d > 0.0) {
		discard;
	}
	vec3 col = c2.rgb;
	col = mix(col, c1.rgb, step(c, w * 0.46));
	// an eye in every link, a dot between them
	float e = length(vec2((f - 0.5) / 0.36, c / max(w * 0.30, 0.001))) - 1.0;
	float dot_ = length(vec2((abs(f - 0.5) - 0.5) / 0.07, c / max(w * 0.16, 0.001))) - 1.0;
	float h = min(e, dot_);
	col = mix(col, c3.rgb, step(h, 0.35));
	col = mix(col, c0.rgb, step(h, 0.0));
	col = mix(col, c3.rgb, step(-w * 0.10, d));
	ALBEDO = col;
	float near = smoothstep(2.5, 7.5, length(VERTEX));
	ALPHA = (1.0 - smoothstep(0.62, 1.0, age)) * 0.94 * near;
}
