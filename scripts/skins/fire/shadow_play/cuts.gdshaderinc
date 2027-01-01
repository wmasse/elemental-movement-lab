// The cut-out drawings of "Shadow Play" (assets/skins/shadow_play/cuts.png, made by
// tools/skin_shadow_play_cut.py): 4 x 2 cells of distances. skin.gd gives the texture to every shader.
// Cells: 0, 1 flame (two drawings) 2 feather 3 tongue 4 sun face 5 sun rays 6 bird 7 rosette
uniform sampler2D cuts : filter_linear, repeat_disable;

// p = -1..1 in the drawing, y up. x = outline, y = holes, z = inlay; negative inside.
vec3 cut(float cell, vec2 p) {
	vec2 q = clamp(vec2(p.x, -p.y) * 0.5 + 0.5, vec2(0.008), vec2(0.992));
	q = (q + vec2(mod(cell, 4.0), floor(cell / 4.0))) / vec2(4.0, 2.0);
	vec3 d = (0.5 - textureLod(cuts, q, 0.0).rgb) * 0.16;
	d.x = max(d.x, max(abs(p.x), abs(p.y)) - 0.995);
	return d;
}

// How much of the pixel is inside an edge.
float inside(float d) {
	float w = max(fwidth(d), 0.0005) * 0.75;
	return 1.0 - smoothstep(-w, w, d);
}

float hash1(float x) {
	return fract(sin(x * 91.345 + 4.7) * 47453.5453);
}

float hash2(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
			mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}
