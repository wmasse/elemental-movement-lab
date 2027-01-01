shader_type spatial;
// Ink contour of a hero: the "inverted hull". tools/hero_lib.py writes a second, welded copy
// of the figure with its faces turned inside out; here every vertex is pushed outward, so the
// copy shows only as a rim round the figure and round every part that stands in front of
// another. The line's weight is painted per vertex (vertex colour G: 0 none, 0.5 standard,
// 1 double), is sized in the world close up, and never gets thinner than `min_px` pixels, so
// the hero keeps a confident outline when small on screen.
render_mode cull_back, shadows_disabled, fog_disabled, ambient_light_disabled, specular_disabled;

global uniform vec4 style_ink;
global uniform vec4 style_haze;
global uniform vec4 style_horizon;

uniform float width = 0.0075;     // metres at standard weight
uniform float min_px = 1.25;      // pixels at standard weight
uniform float max_px = 5.0;

void vertex() {
	float wt = COLOR.g * 2.0;
	float dist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	float px = dist * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);   // metres per pixel there
	float scale = length(MODEL_MATRIX[0].xyz);
	float w = clamp(width, px * min_px, px * max_px) * wt / max(scale, 0.001);
	VERTEX -= NORMAL * w;      // the faces are flipped, so the normals point inward
}

void fragment() {
	float dist = length(VERTEX);
	float hz = min(1.0 - exp(-max(dist - style_haze.y, 0.0) * style_haze.x), style_haze.z);
	ALBEDO = vec3(0.0);
	EMISSION = mix(style_ink.rgb, style_horizon.rgb, hz * 0.5);
	ROUGHNESS = 0.0;      // the screen-space ink pass leaves this surface alone
	METALLIC = 0.0;
	SPECULAR = 0.0;
}

void light() {
	DIFFUSE_LIGHT += vec3(0.0);
}
