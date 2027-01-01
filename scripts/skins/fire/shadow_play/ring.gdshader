shader_type spatial;
// "Shadow Play": the hoops are fretted bands: flat, with teeth outside and lozenges cut through them.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform vec4 col : source_color = vec4(1.0, 0.2, 0.1, 1.0);
uniform vec4 col2 : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float alpha = 1.0;
uniform float thin = 0.0;
uniform float gaps = 0.0;
uniform float seed = 0.0;

varying vec2 band;       // x = round (0..1), y = across (-1 inside .. 1 outside)

void vertex() {
	float r = length(VERTEX.xz);
	vec2 d = VERTEX.xz / max(r, 0.0001);
	band = vec2(0.0, (r - 0.96) / 0.04);
	float wide = mix(0.15, 0.06, clamp(thin / 0.036, 0.0, 1.0));
	r = 0.93 + band.y * wide;
	VERTEX = vec3(d.x * r, VERTEX.y * 0.05, d.y * r);
}

void fragment() {
	vec3 w = (inverse(MODEL_MATRIX) * INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float a = atan(w.z, w.x) / TAU + 0.5;
	float s = a * 30.0;
	float id = floor(s);
	float f = abs(fract(s) - 0.5) * 2.0;
	if (hash1(floor(id / 2.0) + seed * 3.7) < gaps) {
		discard;
	}
	float y = band.y;
	float edge = mix(0.95, 0.30, f);                        // teeth
	float hole = f * 0.5 / 0.30 + abs(y + 0.25) / 0.42 - 1.0;      // a lozenge in every one
	if (y > edge || y < -0.95 || hole < 0.0) {
		discard;
	}
	vec3 c = mix(col.rgb, col2.rgb, step(hole, 0.42));
	c = mix(c, col.rgb * 0.45, step(edge - 0.16, y));
	ALBEDO = c;
	ALPHA = alpha * smoothstep(1.2, 4.5, length(VERTEX));
}
