shader_type spatial;
render_mode unshaded, cull_disabled, world_vertex_coords, shadows_disabled;
// EARTH burst pieces: a whole burst (dust puffs + hex chips) is ONE mesh of camera-facing
// quads, animated here from a single per-instance clock. Shapes are drawn, flat and
// hard-edged: scalloped dust clouds that get eaten away, and tumbling hexagon chips.
//   VERTEX   start point (world; the node sits unrotated at the burst origin)
//   UV       quad corner -1..1          UV2  (size in metres, shape: 0 dust, 1 chip)
//   COLOR    flat fill colour (linear)
//   CUSTOM0  xyz travel over the piece's life, w random
//   CUSTOM1  x gravity drop in metres, y spin in radians, z life in seconds, w delay in seconds

instance uniform float t = 0.0;

uniform vec3 ink : source_color = vec3(0.24, 0.11, 0.11);

varying float v_x;
varying float v_shape;
varying float v_rand;
varying float v_size;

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
}

// A chunky drawn dust cloud: a few unequal lobes sitting on a flat base.
float cloud(vec2 p, float rnd) {
	float j = rnd * 6.283;
	float mirror = rnd > 0.5 ? 1.0 : -1.0;
	p.x *= mirror;
	float d = length(p - vec2(0.02, -0.14)) - 0.44;
	d = min(d, length(p - vec2(-0.44 + 0.04 * sin(j), -0.2)) - (0.30 + 0.05 * cos(j * 1.3)));
	d = min(d, length(p - vec2(0.47, -0.24 + 0.04 * cos(j))) - (0.25 + 0.05 * sin(j * 2.1)));
	d = min(d, length(p - vec2(0.2 + 0.05 * sin(j * 1.7), 0.22)) - (0.33 + 0.04 * cos(j)));
	d = min(d, length(p - vec2(-0.27, 0.2 + 0.05 * sin(j * 0.7))) - 0.24);
	return max(d, -(p.y + 0.5));
}

float hexagon(vec2 p, float r) {
	p = abs(p);
	return max(dot(p, vec2(0.5, 0.8660254)), p.x) - r;
}

void fragment() {
	vec2 p = UV;
	vec3 col = COLOR.rgb;
	float d;
	float lw;
	if (v_shape < 0.5) {
		// Dust: the cloud thins a little and shrinks away (it must not pop out).
		float eat = smoothstep(0.4, 1.0, v_x) * 0.12;
		d = cloud(p, v_rand) + eat;
		lw = clamp(0.045 / v_size, 0.03, 0.12);
		// Two flat tones: a darker crescent on the under side.
		float under = cloud(p + vec2(0.13, 0.17), v_rand) + eat;
		col = mix(col, col * vec3(0.80, 0.66, 0.70), step(-0.05, under));
	} else {
		// Chip: a hexagon that flips as it tumbles.
		float flip = cos(v_x * 9.0 + v_rand * 6.283);
		p.x /= max(abs(flip), 0.25);
		d = hexagon(p, 0.72);
		lw = 0.16;
		col = mix(col, col * vec3(0.72, 0.6, 0.66), step(0.0, flip * p.y + 0.1));
	}
	if (d > 0.0) {
		discard;
	}
	col = mix(col, ink, step(-lw, d));
	ALBEDO = col;
}
