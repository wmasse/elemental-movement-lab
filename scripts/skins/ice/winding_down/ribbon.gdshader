shader_type spatial;
// "Winding Down": the satin ribbon of a pirouette. UV.x along 0..1, UV.y across 0..1.
render_mode unshaded, blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled, fog_disabled;

uniform float t = 0.0;            // 0..1 over its life
uniform vec4 front : source_color = vec4(0.56, 0.88, 0.77, 1.0);
uniform vec4 back : source_color = vec4(0.96, 0.93, 0.87, 1.0);
uniform vec4 edge : source_color = vec4(0.11, 0.09, 0.15, 1.0);

void fragment() {
	float head = smoothstep(0.0, 0.42, t) * 1.1;
	float tail = smoothstep(0.28, 1.0, t) * 1.1;
	float across = abs(UV.y - 0.5) * 2.0;
	float taper = smoothstep(tail - 0.02, tail + 0.22, UV.x) * (1.0 - smoothstep(head - 0.10, head, UV.x));
	if (across > taper || taper <= 0.01) {
		discard;
	}
	vec3 c = FRONT_FACING ? front.rgb : back.rgb;
	float sheen = smoothstep(0.55, 0.75, sin(UV.x * 46.0) * 0.5 + 0.5);
	c = mix(c, vec3(1.0), sheen * 0.35);
	c = mix(c, edge.rgb, smoothstep(0.72, 0.80, across / max(taper, 0.05)));
	ALBEDO = c;
}
