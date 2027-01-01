shader_type spatial;
// "Shadow Play": a flame cut out of hide. The normal flame is three nested tubes; here each tube is
// pressed flat into a card that turns round the jet's axis to face the camera. Behind: oxblood with an
// amber inlay and light in its holes. In front: a smaller amber one, and a drop of light.
// Two drawings take turns, eight times a second, as if somebody flipped the card on its stick.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "cuts.gdshaderinc"

uniform float power = 1.0;
uniform float len = 2.4;
uniform float radius = 0.28;
uniform float seed = 0.0;
uniform float lobes = 5.0;          // 5, 4, 3: which of the three this is
uniform float twist = 0.6;
uniform float base_len = 0.4;
uniform float soft = 0.0;
uniform float speed = 1.0;
uniform float wobble = 0.12;
uniform float split = 0.5;
uniform float alpha = 1.0;
uniform float stepped = 1.0;
uniform float licks = 1.0;
uniform vec3 bend = vec3(0.0);
uniform vec4 col_a : source_color = vec4(1.0);
uniform vec4 col_b : source_color = vec4(1.0);
uniform vec4 rim : source_color = vec4(1.0, 0.50, 0.10, 1.0);
uniform vec4 light : source_color = vec4(1.0, 0.93, 0.66, 1.0);
uniform vec4 inlay : source_color = vec4(1.0, 0.56, 0.11, 1.0);

varying vec2 at;
varying flat float role;            // 0 the card behind, 1 the one in front, 2 the drop of light
varying flat float frame;

void vertex() {
	role = soft > 0.01 ? 0.0 : ((lobes < 3.5 && base_len < 0.47) ? 2.0 : 1.0);
	float beat = floor(TIME * 8.0 + seed * 2.3);
	frame = mod(beat + role, 2.0);
	float jump = hash1(beat + seed * 7.0);
	at = vec2(min(UV.x * 2.0, 1.0) * 2.0 - 1.0, UV.y * 2.0 - 1.0);
	float v = UV.y;
	float L = len * power * (role < 0.5 ? mix(0.96, 1.10, jump) : mix(0.90, 1.12, jump));
	float half_w = max(radius * 2.1, L * 0.20) * min(1.0, 0.35 + power);
	if (role > 1.5) {
		half_w *= 0.62;
	}
	vec3 cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 to = cam - vec3(0.0, 0.0, L * 0.45);
	vec3 side = vec3(to.y, -to.x, 0.0);
	float sl = length(side);
	side = sl > 0.001 ? side / sl : vec3(1.0, 0.0, 0.0);
	// seen along the jet a card would be a line: lay it over a little, towards whoever looks
	vec3 face = vec3(-side.y, side.x, 0.0);
	float along = smoothstep(0.80, 0.97, abs(to.z) / max(length(to), 0.001));
	vec3 up = normalize(vec3(0.0, 0.0, 1.0) + face * 0.55 * along);
	float sway = (jump - 0.5) * 0.16 * v * v;
	VERTEX = side * (at.x * half_w + sway * L) + up * (v * L) + bend * (v * v * L) + normalize(to) * 0.02 * role;
}

void fragment() {
	vec3 c;
	float a;
	if (role > 1.5) {
		// the drop of light at the nozzle
		vec2 q = vec2(at.x, at.y * 0.5 + 0.5);
		float w = 0.62 * sqrt(max(q.y, 0.0) * 1.9) * pow(max(1.0 - q.y / 0.95, 0.0), 0.9) * 1.5;
		float d = abs(q.x) - w;
		a = inside(d * 0.5);
		c = mix(col_b.rgb, col_a.rgb, inside(d * 0.5 + 0.10));
	} else {
		vec2 q = vec2(frame > 0.5 ? -at.x : at.x, at.y);
		vec3 d = cut(frame, q);
		a = inside(d.x);
		if (role < 0.5) {
			c = mix(col_b.rgb, col_a.rgb, step(at.y, 0.1));
			c = mix(rim.rgb * (0.4 + col_a.r), c, inside(d.x + 0.018));
			c = mix(c, mix(col_a.rgb, inlay.rgb, 0.85), inside(d.z));
			c = mix(c, col_b.rgb * 0.45, inside(d.y - 0.016));
			c = mix(c, light.rgb, inside(d.y));
		} else {
			c = mix(col_b.rgb, col_a.rgb, inside(d.x + 0.030));
			a *= 1.0 - inside(d.y);          // real holes: the card behind shows through
		}
	}
	// next to the lens it gets out of the way
	float near = smoothstep(0.9, 2.4, length(VERTEX));
	ALBEDO = c;
	ALPHA = a * alpha * near;
	if (ALPHA < 0.01) {
		discard;
	}
}
