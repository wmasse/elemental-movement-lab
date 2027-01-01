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
	// "Winding Down": a folding screen of mirrors. COLOR.b: 0 glass, 0.5 brass, 1 lacquer.
	// UV: across and up the pane (0..1); UV2.x: the pane's width in metres.
	float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
	vec4 nz = texture(noise_tex, q * 0.2);
	vec4 nz2 = texture(noise_tex, q * 0.06 + vec2(0.3, 0.7));
	float fr = 1.0 - clamp(dot(Nw, V), 0.0, 1.0);
	vec3 col;
	if (COLOR.b < 0.25) {
		// glass: what it reflects is painted, and slides as you walk past
		vec3 R = reflect(-V, Nw);
		float sky = clamp(R.y * 1.1 + 0.45 + (nz2.r - 0.5) * 0.25, 0.0, 1.0);
		col = mix(C_DEEP, C_CYAN * 0.55, band(sky, 0.30, 0.03));
		col = mix(col, C_CYAN, band(sky, 0.50, 0.03));
		col = mix(col, C_MINT, band(sky, 0.72, 0.03));
		float d = dot(R, normalize(vec3(0.6, 0.35, 0.72))) * 2.2 + UV.x * 0.55 + UV.y * 0.9;
		float b1 = fract(d);
		float gl = band(b1, 0.10, 0.02) * (1.0 - band(b1, 0.26, 0.02)) + band(b1, 0.31, 0.015) * (1.0 - band(b1, 0.35, 0.015));
		col = mix(col, C_SNOW, gl * 0.55);
		// one pane in the row has cracked, and something like a dancer stands in each
		float cr = crack_line(texture(noise_tex, UV * vec2(0.55, 1.5) + COLOR.g).b, 0.0) * step(0.62, COLOR.g);
		col = mix(col, C_INK, cr * 0.75);
		vec2 dq = (vec2(UV.x - 0.5 + par.x * 0.03, UV.y - 0.55)) * vec2(UV2.x, 3.6);
		float head = length((dq - vec2(0.0, 0.62)) * vec2(1.0, 0.9)) - 0.12;
		float bun = length(dq - vec2(0.0, 0.79)) - 0.055;
		float bodyd = abs(dq.x) - 0.07 - 0.05 * smoothstep(0.1, 0.45, dq.y);
		bodyd = max(bodyd, max(dq.y - 0.48, -0.05 - dq.y));
		// arms in a ring over her head, a wide tutu, one leg bent to the knee
		float ring = max(abs(length((dq - vec2(0.0, 0.84)) * vec2(1.15, 1.0)) - 0.34) - 0.035, 0.45 - dq.y);
		float tutu = max(abs(dq.y - 0.02 + abs(dq.x) * 0.22) - 0.10 + abs(dq.x) * 0.10 - 0.012 * sin(dq.x * 46.0), abs(dq.x) - 0.46);
		float leg = max(abs(dq.x) - 0.05 + 0.02 * smoothstep(-0.2, -1.0, dq.y), max(dq.y, -1.15 - dq.y));
		leg = min(leg, max(abs(dq.y + 0.30 + dq.x * 0.9) - 0.055, max(-dq.x, dq.x - 0.24)));
		leg = min(leg, max(abs(dq.y + 0.53 - dq.x * 0.1) - 0.05, max(-dq.x, dq.x - 0.26)));
		leg = min(leg, ring);
		float who = min(min(min(head, bun), bodyd), min(tutu, leg));
		col = mix(col, C_INK, (1.0 - smoothstep(-0.01, 0.02, who)) * 0.5);
		// frost creeping in from the frame
		float ed = min(min(UV.x, 1.0 - UV.x) * UV2.x, min(UV.y, (1.0 - UV.y)) * 3.6);
		col = mix(col, C_SNOW, (1.0 - band(ed + (nz.g - 0.5) * 0.35, 0.12, 0.02)) * 0.85);
	} else if (COLOR.b < 0.75) {
		col = mix(C_VIOLET * 0.62, C_VIOLET * 1.15, band(dot(Nw, normalize(vec3(0.4, 0.8, 0.45))), 0.1, 0.05));
		col = mix(col, C_SNOW, band(fr, 0.72, 0.04) * 0.45);
		col = mix(col, C_SNOW, band(Nw.y + (nz.r - 0.5) * 0.3, 0.62, 0.03) * 0.75);      // rime on top
	} else {
		col = mix(C_DEEP, C_INK, 0.4);
		col = mix(col, C_CYAN, band(fr, 0.66, 0.05) * 0.5);
		col = mix(col, C_SNOW, (1.0 - smoothstep(1.1, 1.9, UV2.y + nz.r)) * 0.7);
	}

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
