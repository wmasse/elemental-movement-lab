shader_type spatial;
// "Shadow Play": one cut-out on its stick (fx.gd): the grinning sun, its rays, the bird's head, the light
// that falls through a rosette. A quad, -1..1 in UV.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform float cell = 4.0;
uniform float face = 1.0;            // 1 = turns to the camera
uniform float roll = 0.0;
uniform float flip = 1.0;
uniform float alpha = 1.0;
uniform float erode = 0.0;
uniform float seed = 0.0;
uniform float see = 0.0;             // 1 = the holes are open, 0 = light shines in them
uniform float near_from = 2.0;
uniform float near_to = 6.0;
uniform float squash = 1.0;          // a card turned on its stick
uniform vec4 edge : source_color = vec4(1.0, 0.50, 0.10, 1.0);
uniform vec4 hide : source_color = vec4(0.62, 0.11, 0.07, 1.0);
uniform vec4 inlay : source_color = vec4(1.0, 0.60, 0.14, 1.0);
uniform vec4 light : source_color = vec4(1.0, 0.94, 0.70, 1.0);
uniform vec4 line : source_color = vec4(0.12, 0.04, 0.05, 1.0);

void vertex() {
	if (face > 0.5) {
		float sx = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sx * squash, INV_VIEW_MATRIX[1] * sx, INV_VIEW_MATRIX[2] * sx, MODEL_MATRIX[3]);
	}
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y) * 2.0;
	p = vec2(p.x * cos(roll) + p.y * sin(roll), -p.x * sin(roll) + p.y * cos(roll));
	p.x *= flip;
	vec3 d = cut(cell, p);
	float a = inside(d.x);
	float hole = inside(d.y);
	vec3 c = mix(edge.rgb, hide.rgb, inside(d.x + 0.014));
	c = mix(c, inlay.rgb, inside(d.z));
	c = mix(c, line.rgb, inside(d.y - 0.014));
	c = mix(c, light.rgb, hole);
	a *= 1.0 - see * hole;
	if (erode > 0.0) {
		float en = noise2(p * 5.0 + seed * 7.0) * 0.6 + noise2(p * 13.0 + seed) * 0.25 + 0.15 * (1.0 - length(p));
		float left = en - erode;
		if (left < 0.0) {
			discard;
		}
		c = mix(c, light.rgb, step(left, 0.03));
		c = mix(c, line.rgb, step(0.03, left) * step(left, 0.055));
	}
	ALBEDO = c;
	ALPHA = a * alpha * smoothstep(near_from, near_to, length(VERTEX));
	if (ALPHA < 0.01) {
		discard;
	}
}
