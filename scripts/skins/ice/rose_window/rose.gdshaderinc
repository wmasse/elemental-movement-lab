// "Rose Window": the stained glass itself. Needs the C_ colours of the ice kit (defined by whoever
// includes this). Everything is measured in the units of `q`; `aa` is the width of a pixel in them.
// out pane: 1 on glass, 0 on lead or stone.   ord: 0..1, the turn in which a pane lights.
// out bev: 0 at the lead .. 1 in the middle of a pane.

const vec3 K_ROSE = vec3(0.905, 0.085, 0.290);
const vec3 K_GOLD = vec3(0.930, 0.530, 0.090);
const vec3 K_LEAD = vec3(0.026, 0.030, 0.085);
const vec3 K_STONE = vec3(0.640, 0.720, 0.900);

float rw_hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// A petal round angle 0 from r0 to r1, `half_a` wide, pointed outside: metres inside (negative outside).
float rw_petal(float r, float fa, float r0, float r1, float half_a) {
	float sp = mix(r0, r1, 0.52);
	float w = half_a * (1.0 - pow(clamp((r - sp) / (r1 - sp), 0.0, 1.0), 1.8));
	return min((w - abs(fa)) * r, r - r0);
}

float rw_sector(float an, float n, float shift, out float id) {
	float x = an / 6.2832 * n + shift;
	id = mod(floor(x), n);
	return (fract(x) - 0.5) * 6.2832 / n;
}

// The whole window on a disc of radius 1.
vec3 rose_window(vec2 q, float aa, out float pane, out float ord, out float bev) {
	float r = length(q);
	float an = atan(q.x, q.y);
	float id;
	float id2;
	float d = -1.0;
	vec3 col = K_STONE;
	float turn = fract(an / 6.2832 + 0.5);
	ord = 0.0;
	if (r < 0.075) {
		d = 0.075 - r;
		col = K_GOLD;
	} else if (r < 0.345) {
		float fa = rw_sector(an, 6.0, 0.5, id);
		float p = rw_petal(r, fa, 0.085, 0.322, 0.47);
		ord = 0.05 + id / 6.0 * 0.2;
		if (p > 0.0) {
			d = p;
			col = mix(K_ROSE, C_VIOLET, smoothstep(0.17, 0.30, r));
		} else {
			d = min(-p, min(r - 0.085, 0.330 - r));
			col = C_DEEP;
		}
	} else if (r < 0.845) {
		float fa = rw_sector(an, 12.0, 0.5, id);
		float fb = rw_sector(an, 12.0, 0.0, id2);
		float p = rw_petal(r, fa, 0.375, 0.715, 0.235);
		vec2 c = r * vec2(sin(fb), cos(fb)) - vec2(0.0, 0.752);
		float o = 0.072 - length(c);
		ord = 0.25 + id / 12.0 * 0.5;
		if (p > 0.0) {
			// two lights in each petal: clear cyan below, the deep colour in the point
			float cut = abs(r - 0.56 - abs(fa) * 0.35);
			d = min(p, cut);
			col = r - abs(fa) * 0.35 < 0.56 ? mix(C_CYAN, C_MINT, 0.25) : (mod(id, 2.0) < 0.5 ? C_DEEP : C_VIOLET);
		} else if (o > 0.0) {
			d = o;
			col = mod(id2, 2.0) < 0.5 ? K_ROSE : K_GOLD;
			ord = 0.30 + id2 / 12.0 * 0.5;
		} else {
			d = min(min(-p, -o), min(0.830 - r, r - 0.375));
			col = r < 0.66 ? C_VIOLET : C_CYAN;
		}
	} else if (r < 0.945) {
		float fa = rw_sector(an, 36.0, 0.0, id);
		d = min((0.0873 - abs(fa)) * r, min(r - 0.862, 0.938 - r));
		col = mod(id, 3.0) < 0.5 ? C_VIOLET : (mod(id, 3.0) < 1.5 ? C_CYAN : C_DEEP);
		ord = 0.72 + turn * 0.28;
	}
	float lw = 0.0105;
	pane = smoothstep(lw - aa * 0.5, lw + aa, d);
	bev = smoothstep(lw, lw + 0.030, d);
	// stone rings between the fields, lead between the panes
	float stone = step(0.330, r) * step(r, 0.375) + step(0.830, r) * step(r, 0.862) + step(0.938, r);
	col = mix(mix(K_LEAD, K_STONE, clamp(stone, 0.0, 1.0)), col, pane);
	return col;
}

// A pointed window: q.x from its middle, q.y from its sill, half width hw, height h.
float lancet_in(vec2 q, float hw, float h) {
	float sp = h - hw * 1.5;
	float w = hw * (1.0 - pow(clamp((q.y - sp) / (h - sp), 0.0, 1.0), 1.8));
	return min(w - abs(q.x), q.y);
}

// What is in it: a border of blocks, a field of lozenges, and medallions up the middle.
vec3 lancet_glass(vec2 q, float hw, float h, float seed, float aa, out float pane, out float ord, out float bev) {
	float e = lancet_in(q, hw, h);
	float d;
	vec3 col;
	vec3 deep = seed < 0.5 ? C_DEEP : mix(C_DEEP, C_VIOLET, 0.75);
	float bw = hw * 0.20;
	ord = clamp(q.y / h, 0.0, 1.0);
	if (e < bw) {
		float y = q.y / 0.30 + step(0.0, q.x) * 0.5;
		d = min(min(e, bw - e), (0.5 - abs(fract(y) - 0.5)) * 0.30);
		float k = mod(floor(y), 3.0);
		col = k < 0.5 ? K_ROSE : (k < 1.5 ? C_CYAN : C_VIOLET);
	} else {
		float mp = min(hw * 1.9, h * 0.62);                       // one medallion every so many metres
		float my = q.y / mp;
		vec2 m = vec2(q.x, (fract(my) - 0.5) * mp);
		float mr = hw * 0.52;
		float l = length(m);
		float in_r = mr - l;
		float has = step((floor(my) + 1.0) * mp, h - hw * 0.3);
		if (in_r > 0.0 && has > 0.5) {
			float id;
			float fa = rw_sector(atan(m.x, m.y), 8.0, 0.5, id);
			float p = rw_petal(l, fa, mr * 0.22, mr * 0.86, 0.34);
			if (l < mr * 0.2) {
				d = mr * 0.2 - l;
				col = K_GOLD;
			} else if (p > 0.0) {
				d = p;
				col = mod(id, 2.0) < 0.5 ? mix(C_MINT, C_FROST, 0.5) : C_CYAN;
			} else {
				d = min(min(-p, in_r), l - mr * 0.2);
				col = mod(floor(my), 2.0) < 0.5 ? C_VIOLET : K_ROSE;
			}
		} else {
			float s = hw * 0.62;
			vec2 g = vec2(q.x / s + q.y / (s * 1.7), q.x / s - q.y / (s * 1.7));
			vec2 f = fract(g) - 0.5;
			d = min((0.5 - max(abs(f.x), abs(f.y))) * s * 0.8, e - bw);
			d = min(d, abs(in_r) + (1.0 - has) * 9.0);
			float hsh = rw_hash(floor(g) + floor(seed * 100.0 + 0.5));
			col = hsh < 0.42 ? deep : (hsh < 0.80 ? C_CYAN : C_VIOLET);
		}
	}
	float lw = 0.016;
	pane = smoothstep(lw - aa * 0.5, lw + aa, d);
	bev = smoothstep(lw, lw + 0.05, d);
	col = mix(K_LEAD, col, pane);
	return col;
}
