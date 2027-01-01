shader_type spatial;
// (ALPHA is written, so these are drawn after the screen-space ink and keep their own thin line)
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// "Spring Tide": one moon on a plain sphere.
#include "res://scripts/skins/water/spring_tide/moon.gdshaderinc"
uniform float phase = 1.0;
uniform float outline = 0.0;
uniform float fade = 1.0;
uniform float near0 = 0.0;      // m from the eye where it is gone / whole
uniform float near1 = 0.001;
uniform vec3 c_lit : source_color = vec3(1.0, 0.96, 0.84);
uniform vec3 c_sea : source_color = vec3(0.70, 0.77, 0.95);
uniform vec3 c_night : source_color = vec3(0.10, 0.13, 0.36);
uniform vec3 c_rim : source_color = vec3(0.62, 0.78, 1.0);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);
varying vec3 v_no;
varying float v_near;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	float dist = length((MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz - CAMERA_POSITION_WORLD);
	v_near = smoothstep(near0, near1, dist);
	v_no = normalize(NORMAL);
	VERTEX += v_no * outline * max(0.006, dist * 0.0018) / max(size, 0.0001);
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		ALBEDO = moon_paint(normalize(NORMAL), normalize(v_no), phase, c_lit, c_sea, c_night, c_rim);
	}
	ALPHA = fade * v_near;
}
