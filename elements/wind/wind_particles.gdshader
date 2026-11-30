shader_type particles;
// Wind made visible: thin wisps of air carried by the flow.
//  mode 0 - JET (Gust): the same round turbulent jet as Wind.jet_velocity.
//    Each wisp leaves the nozzle inside the jet (Gaussian spread around
//    emit_dir) and moves with the air around it: the centreline speed stays
//    `speed` for core_length metres, then falls as speed * core / x; wisps
//    out toward the jet's edge are slower (Gaussian profile). Eddies turn
//    them sideways: barely noticeable while the air is fast (straight
//    streaks near the palm), curling once it slows (wisps at the far end).
//  mode 1 - VORTEX (Deflect): a whirlwind spinning about the emitter's local
//    Z axis, centred vortex_depth in front of it (-Z). Use local_coords and
//    move the emitter with the palm.
// wind_render.gdshader draws each wisp as a thin streak along its motion,
// bent with its path. TRANSFORM basis: X = side * width, Y = along the
// motion * streak length, Z = curvature vector (1/m, toward the bend).
// CUSTOM = (age s, distance travelled m, random + speed factor, lifetime s):
// z packs a per-wisp random number (integer part / 1000) and the wisp's
// share of the centreline speed (fraction / 0.999).
render_mode disable_velocity, disable_force;

uniform int mode = 0;

// --- Jet ---
uniform vec3 emit_pos = vec3(0.0);
uniform vec3 emit_prev = vec3(0.0);
uniform vec3 emit_dir = vec3(0.0, 0.0, -1.0);
uniform float nozzle_radius = 0.05;     // m: spawn spread around emit_pos
uniform float speed = 40.0;             // m/s at the nozzle
uniform float core_length = 5.0;        // m
uniform float spread_deg = 9.0;         // half-angle of the jet's 1/e width
uniform float reach = 16.0;             // m: the air stops past this
uniform float eddy = 30.0;              // m/s^2 sideways eddy acceleration
uniform float eddy_rate = 9.0;          // rad/s: how fast eddies turn
// Nozzle attachment: young wisps move along with the hand.
uniform vec3 follow_delta = vec3(0.0);
uniform float follow_time = 0.0;
uniform float life_min = 0.5;
uniform float life_max = 0.8;

// --- Vortex (local space) ---
uniform float vortex_depth = 0.2;
uniform vec2 vortex_radius = vec2(0.12, 0.34);
uniform float vortex_thickness = 0.1;
uniform float vortex_spin = 14.0;       // rad/s
uniform float vortex_pull = -0.15;      // m/s radial drift (negative = inward)

// --- Streak shape ---
uniform float streak_time = 0.035;      // streak length = speed * this ...
uniform vec2 streak_len = vec2(0.08, 1.2);   // ... clamped to (min, max) m
uniform float width_start = 0.012;      // m
uniform float width_grow = 0.004;       // m per metre travelled

float rand_from_seed(inout uint seed) {
	int k;
	int s = int(seed);
	if (s == 0) {
		s = 305420679;
	}
	k = s / 127773;
	s = 16807 * (s - k * 127773) - 2836 * k;
	if (s < 0) {
		s += 2147483647;
	}
	seed = uint(s);
	return float(seed % uint(65536)) / 65535.0;
}

uint hash_u(uint x) {
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = ((x >> uint(16)) ^ x) * uint(73244475);
	x = (x >> uint(16)) ^ x;
	return x;
}

float pack_rand(float rnd, float sf) {
	return floor(rnd * 999.0) + clamp(sf, 0.0, 1.0) * 0.999;
}

vec3 perp(vec3 d) {
	return abs(d.y) < 0.99 ? normalize(cross(d, vec3(0.0, 1.0, 0.0))) : normalize(cross(d, vec3(1.0, 0.0, 0.0)));
}

vec3 rand_unit(inout uint seed) {
	float z = rand_from_seed(seed) * 2.0 - 1.0;
	float a = rand_from_seed(seed) * TAU;
	float r = sqrt(max(1.0 - z * z, 0.0));
	return vec3(r * cos(a), z, r * sin(a));
}

void start() {
	uint seed = hash_u(NUMBER + uint(1) + RANDOM_SEED);
	float life = mix(life_min, life_max, rand_from_seed(seed));
	if (mode == 0) {
		vec3 dir = length(emit_dir) > 1e-4 ? normalize(emit_dir) : vec3(0.0, 0.0, -1.0);
		vec3 pos = mix(emit_prev, emit_pos, rand_from_seed(seed));
		pos += rand_unit(seed) * nozzle_radius * rand_from_seed(seed);
		// Angle off the axis: 2D Gaussian (Rayleigh radius) with 1/e width
		// spread_deg, cut at 1.6x.
		float w = radians(spread_deg);
		float ang = w * sqrt(-log(max(1.0 - rand_from_seed(seed) * 0.92, 1e-3)));
		float ph = rand_from_seed(seed) * TAU;
		vec3 t1 = perp(dir);
		vec3 t2 = cross(dir, t1);
		vec3 d = normalize(dir * cos(ang) + (t1 * cos(ph) + t2 * sin(ph)) * sin(ang));
		float sf = exp(-(ang / w) * (ang / w));
		VELOCITY = d * speed * sf;
		TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(pos, 1.0));
		CUSTOM = vec4(0.0, 0.0, pack_rand(rand_from_seed(seed), sf), life);
	} else {
		float r = mix(vortex_radius.x, vortex_radius.y, rand_from_seed(seed));
		float a = rand_from_seed(seed) * TAU;
		float z = -vortex_depth + (rand_from_seed(seed) - 0.5) * vortex_thickness;
		VELOCITY = vec3(-sin(a), cos(a), 0.0) * vortex_spin * r;
		TRANSFORM = mat4(vec4(0.0), vec4(0.0), vec4(0.0), vec4(cos(a) * r, sin(a) * r, z, 1.0));
		CUSTOM = vec4(0.0, 0.0, pack_rand(rand_from_seed(seed), 1.0), life);
	}
}

void process() {
	float age = CUSTOM.x + DELTA;
	float life = max(CUSTOM.w, 0.01);
	if (age >= life) {
		ACTIVE = false;
	}
	vec3 p = TRANSFORM[3].xyz;
	vec3 v = VELOCITY;
	float x = CUSTOM.y;
	float rnd = floor(CUSTOM.z) / 999.0;
	float sf = fract(CUSTOM.z) / 0.999;
	float rnd2 = fract(rnd * 7.31 + 0.37);
	float width = width_start;
	vec3 curv;
	if (mode == 0) {
		if (follow_time > 0.0) {
			p += follow_delta * exp(-age / follow_time);
		}
		float sp = speed * sf * min(1.0, core_length / max(x, 0.01));
		sp *= 1.0 - 0.85 * smoothstep(reach * 0.7, reach * 1.1, x);
		vec3 d = length(v) > 1e-4 ? normalize(v) : normalize(emit_dir);
		// Eddies: a sideways push that turns around the motion.
		vec3 t1 = perp(d);
		vec3 t2 = cross(d, t1);
		float ph = rnd * TAU + age * eddy_rate * (0.6 + 0.8 * rnd2) * (rnd2 < 0.5 ? -1.0 : 1.0);
		vec3 lat = (t1 * cos(ph) + t2 * sin(ph)) * eddy;
		float vs = max(sp, 0.5);
		vec3 nd = normalize(d * vs + lat * DELTA);
		curv = lat / (vs * vs);
		v = nd * sp;
		p += v * DELTA;
		x += sp * DELTA;
		width = width_start + width_grow * x;
	} else {
		// Whirlwind: circles about local Z, drifting in or out, bobbing.
		float r = length(p.xy);
		float a = atan(p.y, p.x);
		float w = vortex_spin * (0.75 + 0.5 * rnd);
		a += w * DELTA;
		r = clamp(r + vortex_pull * DELTA, 0.04, vortex_radius.y * 1.4);
		p.xy = vec2(cos(a), sin(a)) * r;
		p.z += cos(age * 7.0 + rnd * TAU) * 0.12 * DELTA;
		v = vec3(-sin(a), cos(a), 0.0) * w * r;
		curv = vec3(-p.xy / (r * r), 0.0);
		x += w * r * DELTA;
	}
	float spd = length(v);
	vec3 dirv = spd > 1e-4 ? v / spd : vec3(0.0, 0.0, -1.0);
	float len = clamp(spd * streak_time, streak_len.x, streak_len.y);
	TRANSFORM = mat4(vec4(perp(dirv) * width, 0.0), vec4(dirv * len, 0.0), vec4(curv, 0.0), vec4(p, 1.0));
	VELOCITY = v;
	CUSTOM = vec4(age, x, CUSTOM.z, life);
}
