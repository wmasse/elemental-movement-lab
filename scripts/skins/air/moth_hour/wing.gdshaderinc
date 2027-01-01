// "Moth Hour": the pattern of a moth's wing, the same as on the model (tools/skin_moth_hour_build.py).
// UV.x = round the wing, UV.y = 0 middle of the eye spot .. 1 its edge .. 2 edge of the wing. COLOR.r = 1 on the
// hind wings, COLOR.b = 1 on the body.
uniform vec4 lamp : source_color = vec4(1.0, 0.80, 0.34, 1.0);
uniform vec4 gold : source_color = vec4(0.95, 0.64, 0.14, 1.0);
uniform vec4 cream : source_color = vec4(1.0, 0.95, 0.80, 1.0);
uniform vec4 lilac : source_color = vec4(0.71, 0.56, 0.95, 1.0);
uniform vec4 plum : source_color = vec4(0.33, 0.20, 0.54, 1.0);
uniform vec4 ink : source_color = vec4(0.13, 0.07, 0.24, 1.0);

float grain(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// 1 below `edge`, 0 above, one pixel soft
float under(float s, float edge, float w) {
	return 1.0 - smoothstep(edge - w, edge + w, s);
}

// colour and how solid it is: the drawn lines are always solid, the fields only `fill`
vec4 wing_pattern(vec2 uv, float hind, float body, float fill, float w) {
	float s = uv.y + 0.02 * sin(uv.x * TAU * 13.0) * smoothstep(1.1, 1.4, uv.y) * (1.0 - smoothstep(1.85, 1.95, uv.y));
	vec4 c = vec4(gold.rgb, 1.0);
	c = mix(c, vec4(plum.rgb, max(fill, 0.55 * step(0.02, fill))), under(s, 1.91, w));
	c = mix(c, vec4(cream.rgb, 1.0), under(s, 1.60, w));
	c = mix(c, vec4(lilac.rgb, fill), under(s, 1.50, w));
	// veins
	float v = abs(fract(uv.x * 11.0 + 0.25) - 0.5) * 2.0;
	float vw = fwidth(uv.x * 11.0) * 2.0;
	c = mix(c, vec4(ink.rgb, max(c.a, 0.75)), (1.0 - smoothstep(0.05, 0.05 + vw, v)) * step(1.16, s) * step(s, 1.9) * step(vw, 0.9));
	c = mix(c, vec4(cream.rgb, 1.0), under(s, 1.16, w));
	c = mix(c, vec4(mix(gold.rgb, ink.rgb, hind), 1.0), under(s, 1.0, w));
	c = mix(c, vec4(mix(ink.rgb, gold.rgb, hind), 1.0), under(s, 0.85, w));
	c = mix(c, vec4(lamp.rgb, 1.0), under(s, 0.69, w));
	c = mix(c, vec4(ink.rgb, 1.0), under(s, 0.32, w));
	return mix(c, vec4(ink.rgb, 1.0), step(0.5, body));
}
