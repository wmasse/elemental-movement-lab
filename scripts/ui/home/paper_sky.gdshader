shader_type sky;
// Home screen theme C ("sketchbook"): a sheet of paper behind the 3D figure. Flat paper
// colour, a faint dot grid like a sketchbook page and a soft darker edge. Static (no TIME).

uniform vec3 paper : source_color = vec3(0.96, 0.93, 0.85);
uniform vec3 mark : source_color = vec3(0.17, 0.16, 0.22);
uniform float cell = 30.0;      // dot spacing in pixels

void sky() {
	vec2 px = FRAGCOORD.xy;
	vec2 g = abs(fract(px / cell) - 0.5) * cell;
	float dot_a = (1.0 - smoothstep(cell * 0.035, cell * 0.075, length(g))) * 0.22;
	vec2 e = abs(SCREEN_UV - 0.5) * 2.0;
	float edge = smoothstep(0.75, 1.0, max(e.x, e.y)) * 0.07;
	COLOR = mix(paper, mark, clamp(dot_a + edge, 0.0, 1.0));
}
