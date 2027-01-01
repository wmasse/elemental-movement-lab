shader_type spatial;
render_mode unshaded, cull_disabled, world_vertex_coords, shadows_disabled;
// "Stonebake": the earth kit's burst pieces (scripts/looks/earth/earth_bits.gdshader) with bread for chips and flour for dust.
// EARTH burst pieces: a whole burst (dust puffs + bread) is ONE mesh of camera-facing
// quads, animated here from a single per-instance clock. Shapes are drawn, flat and
// hard-edged: scalloped dust clouds that get eaten away, and tumbling rolls, crescents and crusts.
//   VERTEX   start point (world; the node sits unrotated at the burst origin)
//   UV       quad corner -1..1          UV2  (size in metres, shape: 0 dust, 1 chip)
//   COLOR    flat fill colour (linear)
//   CUSTOM0  xyz travel over the piece's life, w random
//   CUSTOM1  x gravity drop in metres, y spin in radians, z life in seconds, w delay in seconds

instance uniform float t = 0.0;

uniform vec3 ink : source_color = vec3(0.30, 0.14, 0.10);

varying float v_x;
varying float v_shape;
varying float v_rand;
varying float v_size;
varying vec2 v_dir;

void vertex() {
	float life = max(CUSTOM1.z, 0.01);
	float x = clamp((t - CUSTOM1.w) / life, 0.0, 1.0);
	float shape = UV2.y;
	// Fast out, then drift: the pop sits in the first quarter of the life.
	float ease = 1.0 - pow(1.0 - x, 3.0);
	vec3 pos = VERTEX + CUSTOM0.xyz * ease + vec3(0.0, -1.0, 0.0) * CUSTOM1.x * x * x;
	float s = UV2.x;
	if (shape < 0.5) {
		s *= mix(0.45, 1.0, 1.0 - pow(1.0 - min(x * 3.0, 1.0), 2.0)) * (1.0 + 0.2 * x) * (1.0 - 0.8 * smoothstep(0.5, 1.0, x));
	} else {
		s *= smoothstep(0.0, 0.08, x) * (1.0 - smoothstep(0.7, 1.0, x));
	}
	// Spin speeds up over the life (the Zelda puff trick) instead of slowing down.
	float ang = (shape < 0.5 ? 0.0 : CUSTOM0.w * 6.283) + CUSTOM1.y * (0.35 * x + 0.65 * x * x);
	vec2 c = vec2(UV.x * cos(ang) - UV.y * sin(ang), UV.x * sin(ang) + UV.y * cos(ang));
	if (x <= 0.0 || x >= 1.0) {
		s = 0.0;
	}
	VERTEX = pos + (INV_VIEW_MATRIX[0].xyz * c.x + INV_VIEW_MATRIX[1].xyz * c.y) * s;
	v_x = x;
	v_shape = shape;
	v_rand = CUSTOM0.w;
	v_size = max(UV2.x, 0.05);
	// Which way this piece travels on screen: dust is drawn as a swept puff along it.
	vec2 d2 = vec2(dot(CUSTOM0.xyz, INV_VIEW_MATRIX[0].xyz), dot(CUSTOM0.xyz, INV_VIEW_MATRIX[1].xyz));
	v_dir = length(d2) > 0.05 ? normalize(d2) : vec2(1.0, 0.0);
}

// A drawn dust puff, swept along its travel (+x): one big head, a smaller body behind it,
// a little tail and one detached fleck. Unequal sizes and a clear direction read as a brush
// mark of dust; equal round lobes read as soap bubbles. `age` 0..1 eats it from the tail.
float cloud(vec2 p, float rnd, float age) {
	float j = rnd * 6.283;
	float side = rnd > 0.5 ? 1.0 : -1.0;
	p.y *= side;
	float tail = 1.0 - smoothstep(0.25, 0.7, age);
	float body = 1.0 - smoothstep(0.5, 0.95, age);
	p.x *= 0.72;      // stretched along the travel: a smear, not a ball
	float d = length(p - vec2(0.3, 0.02)) - 0.3;
	d = min(d, length(p - vec2(0.06, 0.2 + 0.04 * sin(j))) - 0.27);
	d = min(d, length(p - vec2(0.02, -0.17)) - (0.25 + 0.03 * cos(j * 1.7)));
	d = min(d, length(p - vec2(-0.26, 0.05 + 0.06 * sin(j * 1.3))) - 0.24 * body);
	d = min(d, length(p - vec2(-0.5, -0.06 + 0.07 * cos(j))) - 0.15 * tail);
	d = min(d, length(p - vec2(-0.66, 0.16 * sin(j * 2.3))) - 0.07 * tail);
	return d;
}

void fragment() {
	vec2 p = UV;
	vec3 col = COLOR.rgb;
	float d;
	float lw;
	if (v_shape < 0.5) {
		// Dust: the cloud thins a little and shrinks away (it must not pop out).
		vec2 q = vec2(dot(p, v_dir), dot(p, vec2(-v_dir.y, v_dir.x)));
		float eat = smoothstep(0.55, 1.0, v_x) * 0.1;
		d = cloud(q, v_rand, v_x) + eat;
		lw = clamp(0.028 / v_size, 0.02, 0.07);
		// Two flat tones: the same shape slid up and back leaves a darker under side.
		vec2 up2 = vec2(v_dir.y, v_dir.x) * 0.16 + vec2(0.1, 0.0);
		float under = cloud(q - up2, v_rand, v_x) + eat;
		col = mix(col, col * vec3(0.85, 0.72, 0.74), step(0.0, under));
	} else {
		// Chip: a roll with a cut, a crescent, or a torn crust.
		float flip = cos(v_x * 9.0 + v_rand * 6.283);
		float pick = fract(v_rand * 7.31);
		lw = 0.15;
		vec3 pale = vec3(1.0, 0.78, 0.40);
		vec3 dark = col * vec3(0.55, 0.42, 0.40);
		if (pick < 0.45) {
			p.y /= 0.55 + 0.35 * abs(flip);
			d = length(p * vec2(1.0, 1.15)) - 0.86;
			col = mix(col, dark, step(p.y, -0.34));
			float cut = abs(p.y - 0.12 + 0.25 * p.x * p.x) - 0.15 * (1.0 - p.x * p.x * 2.2);
			col = mix(col, pale, step(cut, 0.0) * step(0.0, flip + 0.5));
			col = mix(col, ink, step(abs(cut), 0.05) * step(abs(p.x), 0.66) * step(0.0, flip + 0.5));
		} else if (pick < 0.75) {
			// a crescent, in segments
			vec2 q = p + vec2(0.0, 0.42);
			float r = length(q);
			float an = atan(q.x, q.y);
			d = abs(r - 0.72) - 0.36 * (1.0 - an * an * 0.34);
			d = max(d, abs(an) - 1.7);
			col = mix(col, dark, step(r, 0.62));
			col = mix(col, ink, step(abs(fract(an * 1.3 + 0.5) - 0.5), 0.06));
		} else {
			d = max(abs(p.x) * 0.8 + abs(p.y) * 0.5, abs(p.y)) - 0.62 + 0.10 * sin(p.x * 9.0 + v_rand * 20.0);
			col = mix(col, pale, step(0.0, flip) * step(d, -0.22));
		}
	}
	if (d > 0.0) {
		discard;
	}
	// Dust takes a softer, browner line than rock so a burst does not turn into a knot of ink.
	col = mix(col, v_shape < 0.5 ? mix(ink, col, 0.45) : ink, step(-lw, d));
	ALBEDO = col;
}
