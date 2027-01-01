shader_type spatial;
// "Winding Down": the light her open eyes leave behind. UV.x age 0..1, UV.y across 0..1.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 glow : source_color = vec4(0.45, 0.95, 0.76, 1.0);
uniform vec4 core : source_color = vec4(0.90, 1.0, 0.95, 1.0);

void fragment() {
	float across = abs(UV.y - 0.5) * 2.0;
	ALBEDO = mix(core.rgb, glow.rgb, smoothstep(0.30, 0.42, across));
	ALPHA = (1.0 - smoothstep(0.88, 1.0, across)) * (1.0 - UV.x * 0.5);
}
