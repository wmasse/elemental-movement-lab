shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
// The banner on his shoulder. A flat strip, UV.x = away from the pole; the rig says which way it streams.

global uniform vec4 style_shadow_tint;

uniform vec3 cloth : source_color = vec3(0.85, 0.20, 0.19);
uniform vec3 shade_col : source_color = vec3(0.60, 0.12, 0.20);
uniform vec3 gold : source_color = vec3(0.97, 0.76, 0.28);
uniform vec3 ink : source_color = vec3(0.14, 0.08, 0.16);
uniform float wind = 0.3;      // 0 hangs, 1 streams out flat
uniform float phase = 0.0;

varying float v_wave;

void vertex() {
	float x = UV.x;
	float hang = 1.0 - wind;
	float s = phase - x * (4.5 + 2.0 * wind);
	float amp = mix(0.10, 0.060, wind) * smoothstep(0.0, 0.5, x);
	v_wave = cos(s);
	VERTEX.x += sin(s) * amp;
	VERTEX.y -= hang * 0.95 * x * x * length(vec2(0.44));
	VERTEX.z *= 1.0 - 0.45 * hang * x;
	VERTEX.y += sin(s * 1.3 + 1.0) * 0.02 * x;
}

float badge(vec2 p) {
	float body = step(abs(p.x), 0.72) * step(-0.8, p.y) * step(p.y, 0.35);
	float top = step(abs(p.x), 0.95) * step(0.35, p.y) * step(p.y, 0.62);
	float mer = step(0.62, p.y) * step(p.y, 0.95) * (step(abs(p.x), 0.24) + step(abs(abs(p.x) - 0.74), 0.21));
	float gate = step(abs(p.x), 0.27) * step(p.y, -0.15) + step(length(p - vec2(0.0, -0.15)), 0.27);
	return clamp(body + top + mer, 0.0, 1.0) * (1.0 - clamp(gate, 0.0, 1.0));
}

void fragment() {
	vec2 q = UV;
	float cut = 1.0 - q.x - max(0.0, 0.30 - abs(q.y - 0.5) * 0.60);
	if (cut < 0.0) {
		discard;
	}
	float border = min(min(q.y, 1.0 - q.y), cut * 1.5);
	vec3 col = mix(shade_col, cloth, step(-0.25, v_wave));
	vec3 g = mix(gold * 0.72, gold, step(-0.25, v_wave));
	col = mix(col, g, step(border, 0.13));
	col = mix(col, g, badge((q - vec2(0.36, 0.5)) * vec2(4.2, -3.0)));
	float fw = fwidth(q.y);
	col = mix(col, ink, step(border, max(0.045, fw * 1.2)));
	ALBEDO = col;
	ROUGHNESS = 0.0;
}
