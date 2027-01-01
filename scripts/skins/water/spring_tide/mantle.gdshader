shader_type spatial;
// "Spring Tide": the arms grow out of a moon of water on his back.
// Same uniforms as looks/ult_water/mantle.gdshader.
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
#include "res://scripts/skins/water/spring_tide/moon.gdshaderinc"

uniform float outline = 0.0;
uniform float t = 0.0;
uniform float alpha = 0.86;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);

varying float v_fade;
varying vec3 v_no;

void vertex() {
	float dist = length((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD);
	v_no = normalize(NORMAL);
	VERTEX += NORMAL * 0.02 * sin(t * 2.0 + VERTEX.y * 7.0 + VERTEX.x * 5.0);
	VERTEX += NORMAL * outline * max(0.03, dist * 0.0028);
	v_fade = smoothstep(1.3, 3.2, dist);
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = alpha * v_fade;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		vec3 nv = normalize(NORMAL);
		float ca = cos(t * 0.5);
		float sa = sin(t * 0.5);
		vec3 no = normalize(v_no);
		no = vec3(no.x * ca + no.z * sa, no.y, no.z * ca - no.x * sa);
		vec3 col = moon_paint(nv, no, 1.0, c_foam, mix(c_light, c_mid, 0.25), c_deep, c_light);
		col = mix(col, c_sky, smoothstep(0.035, 0.02, abs(length(nv.xy) - 0.90)));
		ALBEDO = col;
		ALPHA = alpha * v_fade;
	}
}
