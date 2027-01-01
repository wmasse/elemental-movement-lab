shader_type spatial;
// "Rose Window": the wall is an arcade of tall windows. Mesh: skin.gd _arcade().
// COLOR.b: 0 glass, 0.5 tracery stone, 1 sunk plinth, 0.75 a rib of the nave (ultimate only).
//   glass  UV = metres from the middle and from the sill, UV2.x = half width + 10 * height
//   rib    UV.x = 0..1 along it, UV2.x = metres along the bank, CUSTOM0.xy = across / out of the arch
render_mode ambient_light_disabled, specular_disabled;

#include "res://scripts/looks/ice/ice_common.gdshaderinc"
#include "res://scripts/skins/ice/rose_window/rose.gdshaderinc"

instance uniform vec4 life = vec4(-100.0, 1000000.0, 1000000.0, 0.0);   // born, expires, killed at, seed

varying vec3 wpos;
varying float born;
varying float ribface;   // 1 on the sides of a rib that show its glass

const float RIB_IN = 3.55;      // m from the foot of a bank to the middle of the lane
const float RIB_UP = 7.6;       // height of the nave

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
	if (COLOR.b > 0.6 && COLOR.b < 0.9) {
		// a rib: it climbs from the foot of its bank and leans in over the lane until it meets the one
		// from the other side. Worked out in world space, because the bank itself leans outward.
		float a = UV.x * clamp(g, 0.0, 1.0);
		vec3 up = MODEL_MATRIX[1].xyz;
		vec3 along = normalize(MODEL_MATRIX[0].xyz);
		vec3 inward = -vec3(up.x, 0.0, up.z);
		inward = length(inward) > 0.05 ? normalize(inward) : vec3(0.0);
		vec3 foot = (MODEL_MATRIX * vec4(0.0, -0.20, 0.0, 1.0)).xyz;
		float rise = RIB_UP * (1.0 - pow(1.0 - a, 1.35));
		vec3 at = foot + inward * (RIB_IN * pow(a, 2.1) - 0.30 * (1.0 - a)) + vec3(0.0, rise, 0.0) + along * UV2.x;
		float s2 = RIB_IN * 2.1 * pow(max(a, 0.01), 1.1);
		float u2 = RIB_UP * 1.35 * pow(max(1.0 - a, 0.001), 0.35);
		vec2 tan2 = normalize(vec2(s2 + 0.30, u2));
		vec3 nrm = vec3(0.0, tan2.x, 0.0) - inward * tan2.y;
		float thick = clamp(g * 1.2, 0.0, 1.0);
		vec3 w = at + (along * CUSTOM0.x + nrm * CUSTOM0.y) * thick;
		vec3 wn = normalize(along * CUSTOM0.z + nrm * CUSTOM0.w + vec3(0.0001));
		mat4 inv = inverse(MODEL_MATRIX);
		VERTEX = (inv * vec4(w, 1.0)).xyz;
		ribface = step(CUSTOM0.w, 0.5);
		NORMAL = normalize((inv * vec4(wn, 0.0)).xyz);
	} else {
		VERTEX.y -= UV2.y * (1.0 - g);
	}
	born = clock - life.x;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 V = normalize(CAMERA_POSITION_WORLD - wpos);
	vec3 Nw = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 T = normalize(cross(vec3(0.0, 1.0, 0.0), Nw) + vec3(0.0001, 0.0, 0.0));
	vec2 q = vec2(dot(wpos, T), wpos.y) * 1.7;
	float lod = ice_lod(wpos, CAMERA_POSITION_WORLD);
	vec4 nz = texture(noise_tex, q * 0.2);
	vec4 nz2 = texture(noise_tex, q * 0.06 + vec2(0.3, 0.7));
	float fr = 1.0 - clamp(dot(Nw, V), 0.0, 1.0);
	vec3 col;
	float glow = 0.0;
	if (COLOR.b < 0.25) {
		float h = floor(UV2.x * 0.1 + 0.0001) * 0.1;
		float hw = mod(UV2.x, 10.0);
		float aa = length(fwidth(UV)) * 0.7 + 0.002;
		float pane;
		float ord;
		float bev;
		col = lancet_glass(UV, hw, h, COLOR.g, aa, pane, ord, bev);
		float id = rw_hash(floor(UV * 3.1) + COLOR.g * 30.0);
		col *= mix(1.0, 0.85 + 0.35 * id, pane);
		col = mix(col, mix(col, C_FROST, 0.5), pane * band(nz.r * 0.6 + nz2.g * 0.4, 0.55, 0.04) * 0.35);
		col = mix(col, mix(col, C_SNOW, 0.5), pane * (1.0 - bev) * 0.30 * (1.0 - lod));
		// daylight comes through: brighter toward the top, and a beam that crosses as you walk past
		float beam = fract(dot(wpos.xz, vec2(0.11, 0.07)) + UV.y * 0.22 + dot(CAMERA_POSITION_WORLD.xz, vec2(0.03, 0.02)));
		beam = band(beam, 0.10, 0.02) * (1.0 - band(beam, 0.30, 0.02));
		glow = pane * (0.16 + 0.26 * bev + 0.12 * ord + 0.18 * beam);
		// it lights from the sill up
		float on = smoothstep(ord * 0.35, ord * 0.35 + 0.10, born - 0.12);
		glow = glow * on + pane * on * (1.0 - smoothstep(0.0, 0.4, born - 0.12 - ord * 0.35)) * 0.8;
		// frost creeping in from the stone
		float ed = lancet_in(UV, hw, h);
		col = mix(col, C_SNOW, (1.0 - band(ed + (nz.g - 0.5) * 0.30, 0.05, 0.02)) * 0.85);
	} else if (COLOR.b < 0.9) {
		col = mix(K_STONE * 0.62, K_STONE, band(dot(Nw, normalize(vec3(0.4, 0.8, 0.45))), 0.05, 0.05));
		col = mix(col, mix(C_CYAN, K_STONE, 0.35), band(nz2.g, 0.56, 0.04) * 0.30);
		col = mix(col, C_SNOW, band(fr, 0.72, 0.04) * 0.45);
		col = mix(col, C_SNOW, band(Nw.y + (nz.r - 0.5) * 0.3, 0.55, 0.03) * 0.85);      // snow on the ledges
		if (COLOR.b > 0.6) {
			// the ribs carry a string of small panes
			float k = fract(UV.x * 16.0) - 0.5;
			float gem = (1.0 - smoothstep(0.24, 0.28, abs(k)));
			vec3 g3 = mod(floor(UV.x * 16.0), 3.0) < 0.5 ? K_ROSE : (mod(floor(UV.x * 16.0), 3.0) < 1.5 ? C_CYAN : C_VIOLET);
			col = mix(col, g3, gem * ribface);
			glow = gem * ribface * 0.7 + 0.08;
		}
	} else {
		col = mix(C_DEEP, K_STONE, 0.45);
		col = mix(col, C_SNOW, (1.0 - smoothstep(1.1, 1.9, UV2.y + nz.r)) * 0.8);
	}

	float flash = clamp(1.0 - born / 0.45, 0.0, 1.0);
	col = mix(col, C_FROST, flash * 0.45);

	ALBEDO = col;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, 0.75);
	EMISSION = col * amb + C_FROST * flash * flash * 0.5 + col * glow;
}

void light() {
	DIFFUSE_LIGHT += ice_diffuse(NORMAL, LIGHT, ATTENUATION, LIGHT_IS_DIRECTIONAL, LIGHT_COLOR, 0.75);
}
