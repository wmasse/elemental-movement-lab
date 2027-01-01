shader_type spatial;
// "Moth Hour": a moon ring. A band standing on edge round the updraft: two gold lines, and between
// them the moon from new to full and back.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 lamp : source_color = vec4(1.0, 0.84, 0.44, 1.0);
uniform vec4 gold : source_color = vec4(0.95, 0.64, 0.14, 1.0);
uniform vec4 cream : source_color = vec4(1.0, 0.95, 0.80, 1.0);
uniform vec4 ink : source_color = vec4(0.16, 0.08, 0.28, 1.0);
uniform float alpha = 1.0;
uniform float aspect = 36.0;      // length of the band over its height
uniform float moons = 12.0;
uniform float near = 5.5;
uniform float draw = 1.0;         // 0..1: how far round it has been drawn

void fragment() {
	float y = UV.y * 2.0 - 1.0;
	float lane = UV.x * moons;
	float id = floor(lane);
	vec2 q = vec2((fract(lane) - 0.5) * 2.0 * aspect / moons, y);
	float w = fwidth(y) + 0.01;
	float line = abs(abs(y) - 0.80);
	vec4 c = vec4(0.0);
	float l = 1.0 - smoothstep(0.12, 0.12 + w, line);
	c = mix(c, vec4(ink.rgb, 1.0), 1.0 - smoothstep(0.20, 0.20 + w, line));
	c = mix(c, vec4(gold.rgb, 1.0), l);
	float r = length(q);
	c = mix(c, vec4(ink.rgb, 1.0), 1.0 - smoothstep(0.60, 0.60 + w, r));
	// the lit part: a disc minus a disc that slides across it
	float ph = id / moons * 2.0;                            // 0 new .. 1 full .. 2 new
	float side = ph < 1.0 ? 1.0 : -1.0;
	float k = 1.0 - abs(ph - 1.0);
	float term = mix(1.0, -1.0, k) * sqrt(max(0.27 - q.y * q.y, 0.0));
	float lit = (1.0 - smoothstep(0.52, 0.52 + w, r)) * smoothstep(-w, w, q.x * side - term);
	c = mix(c, vec4(mix(lamp.rgb, cream.rgb, 0.45), 1.0), lit);
	ALBEDO = c.rgb;
	ALPHA = c.a * alpha * smoothstep(near * 0.4, near, length(VERTEX)) * step(UV.x, draw);
}
