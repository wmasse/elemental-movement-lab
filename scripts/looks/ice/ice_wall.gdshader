shader_type spatial;
// Ice wall: a row of crystals that flash-grows out of the ground.
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"

instance uniform vec4 life = vec4(-100.0, 1000000.0, 1000000.0, 0.0);   // born, expires, killed at, seed

varying vec3 wpos;
varying float born;

void vertex() {
	// Centre crystals first, the rest a beat behind; each overshoots, then settles.
	float t = clamp((clock - life.x - COLOR.r * 0.15) / 0.19, 0.0, 1.0);
	float t1 = t - 1.0;
	float g = 1.0 + 3.2 * t1 * t1 * t1 + 2.2 * t1 * t1;
	// Out of time: crystals sink back, staggered.
	float m = clamp((life.y - clock - COLOR.g * 0.3) / 0.4, 0.0, 1.0);
	g *= m * m * (3.0 - 2.0 * m);
	// Shattered or melted.
	float k = clamp((clock - life.z - COLOR.g * 0.05) / 0.14, 0.0, 1.0);
	g *= 1.0 - k;
	VERTEX.y -= UV2.y * (1.0 - g);
	born = clock - life.x;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 Nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), Nw) + vec3(0.0001, 0.0, 0.0));
	vec2 q = vec2(dot(wpos, T), wpos.y) * 1.7;
	float nv = max(dot(Nw, V), 0.3);
	vec2 par = vec2(dot(-V, T), -V.y) / nv;
	float crack;
	vec3 col = ice_glass(q, par, ice_lod(wpos, CAMERA_POSITION_WORLD), crack);
	vec4 nz = texture(noise_tex, q * 0.2);
	float h = UV.y;
	float seed = COLOR.g;

	// every crystal leans to its own hue: cyan, violet or mint
	col = mix(col, C_VIOLET, band(seed, 0.72, 0.02) * 0.45);
	col = mix(col, mix(C_CYAN, C_MINT, 0.8), (1.0 - band(seed, 0.3, 0.02)) * 0.45);
	// deep at the foot, frosted and pale at the tips
	col = mix(col, mix(C_DEEP, C_VIOLET, 0.35), (1.0 - smoothstep(0.2, 0.6, h + (nz.r - 0.5) * 0.25)) * 0.6);
	col = mix(col, C_FROST, band(h + (nz.g - 0.5) * 0.3, 0.8, 0.03) * 0.65);
	col = mix(col, C_FROST, COLOR.b * 0.3);
	col = mix(col, C_FROST, crack * 0.4);
	// snow caught on anything that faces up
	col = mix(col, C_SNOW, band(Nw.y + (nz.r - 0.5) * 0.2, 0.33, 0.03) * 0.9);
	// drawn ridge lines along every crystal edge
	float e = min(UV.x, 1.0 - UV.x) * UV2.x;
	float lw = 0.028 + fwidth(e);
	col = mix(col, C_SNOW, (1.0 - smoothstep(lw * 0.5, lw, e)) * 0.8 * (1.0 - COLOR.b * 0.5));
	// mint rim
	float fr = 1.0 - clamp(dot(Nw, V), 0.0, 1.0);
	col = mix(col, C_MINT, band(fr, 0.7, 0.05) * 0.5);

	float flash = clamp(1.0 - born / 0.45, 0.0, 1.0);
	col = mix(col, C_FROST, flash * 0.75);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, 0.75);
	EMISSION = col * amb + C_FROST * flash * flash * 0.7;
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.75);
}
