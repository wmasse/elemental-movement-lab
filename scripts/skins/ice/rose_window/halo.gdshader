shader_type spatial;
// "Rose Window": the glass of the window behind her head, all panes in one mesh (glass.gd).
// COLOR rgb: the pane's colour (linear).  UV: x 0 at the lead .. 1 in the middle, y the turn in which it
// lights (0..1).  CUSTOM0: xyz the middle of the pane, w a random number.
render_mode unshaded, blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled, fog_disabled;

uniform float lit = 0.3;         // share of the panes that burn
uniform float power = 0.0;       // the ultimate: all of them, much brighter
uniform float together = 1.0;    // 0 = scattered and gone, 1 = every pane in its place
uniform float slide = 0.0;       // a dash: the panes stand out from the lead and turn
uniform float sweep = 0.0;       // where the walking light is (turns)
uniform float beat = 0.0;
instance uniform float ghost = 0.0;

varying float ord;
varying float mid;
varying float here;

void vertex() {
	vec3 c = CUSTOM0.xyz;
	float rnd = CUSTOM0.w;
	ord = UV.y;
	mid = UV.x;
	// each pane flies in on its own beat and sets with a small overshoot
	float k = clamp(together * 2.0 - ord, 0.0, 1.0);
	float e = 1.0 - pow(1.0 - k, 3.0);
	here = smoothstep(0.0, 0.25, k);
	vec3 out_d = normalize(vec3(c.xy, 0.0) + vec3(0.0001));
	vec3 off = out_d * (0.9 + rnd) + vec3(sin(rnd * 40.0), cos(rnd * 31.0), 1.2 + rnd) * 0.5;
	float a = (1.0 - e) * (3.0 + rnd * 5.0) + slide * (0.5 + rnd * 0.7) * (rnd > 0.5 ? 1.0 : -1.0);
	vec3 v = VERTEX - c;
	// turn the pane about its own radius
	v = v * cos(a) + cross(out_d, v) * sin(a) + out_d * dot(out_d, v) * (1.0 - cos(a));
	float sl = slide * (0.10 + 0.10 * rnd);
	float float_d = power * 0.018 * (1.0 + sin(beat * 2.0 + rnd * 20.0));
	VERTEX = c + v * mix(0.5, 1.0, e) + off * (1.0 - e) + out_d * (sl + float_d) + vec3(0.0, 0.0, slide * 0.10 * rnd);
}

void fragment() {
	float on = max(smoothstep(ord - 0.02, ord + 0.10, lit * 1.12 - 0.02), power);
	float walk = smoothstep(0.80, 1.0, fract(ord - sweep)) * 0.6;
	float b = smoothstep(0.02, 0.30, mid);
	vec3 deep = COLOR.rgb * 0.62;
	vec3 c = mix(deep, COLOR.rgb * 1.15, on);
	c = mix(c, mix(COLOR.rgb, vec3(1.0), 0.50), b * (on * 0.30 + walk * 0.7 * on + power * 0.18));
	c = mix(c * 0.42, c, smoothstep(0.0, 0.07, mid));            // the dark of the lead round it
	c += COLOR.rgb * power * 0.45;
	ALBEDO = c;
	ALPHA = here * mix(0.84, 0.95, on);
}
