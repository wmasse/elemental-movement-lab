shader_type spatial;
// Weapons and chests: painted like everything else (vertex colours of tools/hero_lib.py), but made of
// metal and polymer: a soft reflection of the sky and the ground, worn bright edges, a tight highlight.
// The reflections are drawn from the style's own sky colours, so nothing is rendered twice for them.
// Vertex colour: R occlusion, G weight of the outline (hull), B painted wash, A worn edges (1 = flat).
render_mode cull_back, ambient_light_disabled;

global uniform vec4 style_shadow_tint;
global uniform vec4 style_horizon;
global uniform vec4 style_zenith;

uniform vec4 albedo : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform sampler2D paint : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform float metal = 0.0;         // 1 = its light comes from reflections, in its own colour
uniform float shine = 0.3;         // how strong the reflections are
uniform float dull = 0.3;          // 0 mirror .. 1 no form in them at all
uniform float spark = 0.5;         // the tight highlight of the sun
uniform float spark_size = 0.03;
uniform float edge = 0.6;          // worn edges
uniform vec4 edge_color : source_color = vec4(0.80, 0.83, 0.90, 1.0);
uniform vec4 tint : source_color = vec4(1.0);      // of the reflections (a scope's coating)

varying float v_ao;

void vertex() {
	v_ao = COLOR.r;
}

void fragment() {
	vec3 col = albedo.rgb * texture(paint, UV).rgb;
	float wash = 1.0 - COLOR.b;
	float worn = clamp((1.0 - COLOR.a) * 1.7, 0.0, 1.0);
	float ao = COLOR.r;
	col *= 1.0 - 0.60 * wash;
	col *= mix(vec3(0.34, 0.30, 0.42), vec3(1.0), ao);
	col = mix(col, edge_color.rgb, worn * edge * 0.55);
	vec3 n = normalize(NORMAL);
	float fr = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 4.0);
	// what it mirrors: ground below, a bright horizon, the sky above
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
	float soft = mix(0.06, 0.75, dull);
	vec3 low = style_shadow_tint.rgb * vec3(0.20, 0.17, 0.18);
	vec3 high = mix(style_horizon.rgb * 1.05, style_zenith.rgb * 0.75, smoothstep(0.10, 0.85 + soft * 0.3, r.y));
	vec3 env = mix(low, high, smoothstep(-soft, soft, r.y - 0.03));
	env *= mix(vec3(1.0), col * 1.7 + 0.10, metal) * tint.rgb;
	float much = shine * mix(0.35 + 0.65 * fr, 0.80 + 0.45 * fr, metal) * (0.25 + 0.75 * ao) * (1.0 - 0.5 * wash);
	ALBEDO = col * (1.0 - 0.55 * metal);
	ROUGHNESS = 0.0;               // the screen's ink pass draws no lines in here: the form does that
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = ALBEDO * style_shadow_tint.rgb * (0.62 + 0.38 * ao) + env * much;
}

void light() {
	float ndl = dot(NORMAL, LIGHT) - (1.0 - v_ao) * 0.35;
	float att = ATTENUATION;
	if (LIGHT_IS_DIRECTIONAL) {
		att = smoothstep(0.30, 0.70, att);
	}
	// two soft steps: a wash with a wet edge, not a gradient
	float s = 0.55 * smoothstep(-0.12, 0.16, ndl) + 0.45 * smoothstep(0.34, 0.74, ndl);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * s * att * (vec3(1.0) - style_shadow_tint.rgb * 0.62) * 1.5;
	float nh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
	float hl = smoothstep(1.0 - spark_size, 1.0 - spark_size * 0.45, nh) * step(0.0, ndl);
	SPECULAR_LIGHT += LIGHT_COLOR / PI * edge_color.rgb * hl * spark * att * v_ao;
}
