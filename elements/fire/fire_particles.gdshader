shader_type particles;
// Hot-gas flame parcels. Every particle is a lump of burning gas that
//  - leaves its emitter with a velocity (jet, burst, or gentle rise),
//  - slows by mixing with still air (quadratic drag: dv/dt = -|v| v / L),
//  - rises by buoyancy, a = g (T - Ta) / T, so hotter gas climbs harder,
//  - burns at full temperature for burn_frac of its life, then cools
//    toward ambient (e-folding time cool_time), turning to soot,
//  - is stirred by turbulence and slides along whatever it hits.
// CUSTOM = (age s, temperature K, random 0-1, lifetime s) -> fire_render.gdshader.
render_mode disable_velocity, disable_force;

// --- Emission ---
// 0 = jet/point (cone around emit_dir), 1 = sphere volume (outward),
// 2 = box volume (emit_basis * extents, upper part favoured), 3 = flat disc.
uniform int emit_shape = 0;
uniform vec3 emit_pos = vec3(0.0);      // world position now
uniform vec3 emit_prev = vec3(0.0);     // world position last frame: spawns fill the gap
uniform vec3 emit_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 emit_extents = vec3(0.1);  // radius in x (shapes 0, 1, 3) / box half size (2)
uniform mat3 emit_basis = mat3(1.0);
uniform float speed = 1.0;
uniform float speed_random = 0.3;
uniform float cone_deg = 10.0;
uniform float outward = 0.0;            // extra speed away from the shape centre
uniform vec3 base_velocity = vec3(0.0);
// Nozzle attachment: young particles move along with the emitter, so a jet
// always leaves the hand and only bends gently when the caster moves.
uniform vec3 follow_delta = vec3(0.0);  // emitter displacement this frame
uniform float follow_time = 0.0;        // s (0 = off)

// --- Physics ---
uniform float drag_length = 2.0;        // m; smaller = slows faster
uniform float buoyancy = 1.0;
uniform float turbulence = 1.5;         // m/s^2
uniform float t_start = 1700.0;         // K at birth
uniform float cool_time = 0.6;          // s
// Fraction of its life a puff keeps burning at full temperature before it
// starts cooling (0 = cools from the start, e.g. smoke).
uniform float burn_frac = 0.0;
uniform float life_min = 0.6;
uniform float life_max = 1.0;
uniform float size_start = 0.15;        // m
uniform float size_end = 0.8;           // m
uniform float surface_friction = 3.0;   // 1/s while touching a surface
// Flame tongues: puffs stretch along their motion by 1 + min(speed * k, max).
uniform float stretch_k = 0.35;
uniform float stretch_max = 1.6;

const float AMBIENT = 293.0;
const float G = 9.8;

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

vec3 cone_dir(vec3 d, float deg, float r1, float r2) {
	float ct = mix(1.0, cos(radians(deg)), r1);
	float st = sqrt(max(1.0 - ct * ct, 0.0));
	float ph = r2 * 6.2831853;
	vec3 t = abs(d.y) < 0.99 ? normalize(cross(d, vec3(0.0, 1.0, 0.0))) : normalize(cross(d, vec3(1.0, 0.0, 0.0)));
	vec3 b = cross(d, t);
	return normalize(d * ct + (t * cos(ph) + b * sin(ph)) * st);
}

vec3 rand_unit(inout uint seed) {
	float z = rand_from_seed(seed) * 2.0 - 1.0;
	float a = rand_from_seed(seed) * 6.2831853;
	float r = sqrt(max(1.0 - z * z, 0.0));
	return vec3(r * cos(a), z, r * sin(a));
}

void start() {
	uint seed = hash_u(NUMBER + uint(1) + RANDOM_SEED);
	vec3 dir = length(emit_dir) > 0.0001 ? normalize(emit_dir) : vec3(0.0, 1.0, 0.0);
	vec3 pos = mix(emit_prev, emit_pos, rand_from_seed(seed));
	vec3 out_dir = dir;
	vec3 radial = vec3(0.0);
	if (emit_shape == 0) {
		pos += rand_unit(seed) * emit_extents.x * rand_from_seed(seed);
	} else if (emit_shape == 1) {
		radial = rand_unit(seed);
		pos += radial * emit_extents.x * pow(rand_from_seed(seed), 0.333);
		out_dir = normalize(mix(dir, radial, 0.5));
	} else if (emit_shape == 2) {
		vec3 b = vec3(rand_from_seed(seed), sqrt(rand_from_seed(seed)), rand_from_seed(seed)) * 2.0 - 1.0;
		pos += emit_basis * (b * emit_extents);
	} else {
		float a = rand_from_seed(seed) * 6.2831853;
		float rr = sqrt(rand_from_seed(seed)) * emit_extents.x;
		pos += vec3(cos(a) * rr, 0.0, sin(a) * rr);
	}
	float spd = speed * (1.0 + (rand_from_seed(seed) * 2.0 - 1.0) * speed_random);
	vec3 v = cone_dir(out_dir, cone_deg, rand_from_seed(seed), rand_from_seed(seed)) * spd;
	v += radial * outward * rand_from_seed(seed) + base_velocity;
	VELOCITY = v;
	TRANSFORM = mat4(vec4(size_start, 0.0, 0.0, 0.0), vec4(0.0, size_start, 0.0, 0.0),
			vec4(0.0, 0.0, size_start, 0.0), vec4(pos, 1.0));
	float rnd = rand_from_seed(seed);
	CUSTOM = vec4(0.0, t_start * (0.93 + 0.14 * rand_from_seed(seed)), rnd, mix(life_min, life_max, rand_from_seed(seed)));
}

void process() {
	float age = CUSTOM.x + DELTA;
	float temp = CUSTOM.y;
	float life = max(CUSTOM.w, 0.01);
	if (age >= life) {
		ACTIVE = false;
	}
	vec3 p = TRANSFORM[3].xyz;
	if (follow_time > 0.0) {
		p += follow_delta * exp(-age / follow_time);
	}
	// Burning keeps it hot; once its fuel is spent, mixing with cold air cools it.
	float tau = age < life * burn_frac ? cool_time * 6.0 : cool_time;
	temp = AMBIENT + (temp - AMBIENT) * exp(-DELTA / max(tau, 0.01));
	vec3 v = VELOCITY;
	// Buoyancy of hot gas.
	v.y += buoyancy * G * (temp - AMBIENT) / temp * DELTA;
	// Entrainment drag (quadratic in speed).
	float sp = length(v);
	v -= v * min(sp * DELTA / max(drag_length, 0.01), 1.0);
	// Turbulence: a smooth per-particle swirl plus a little jitter.
	float sd = CUSTOM.z * 31.0;
	vec3 swirl = vec3(sin(age * 7.1 + sd), cos(age * 5.3 + sd * 1.7) * 0.6, cos(age * 6.2 + sd * 0.7));
	uint seed = hash_u(NUMBER * uint(7919) + uint(age * 240.0));
	vec3 jitter = vec3(rand_from_seed(seed), rand_from_seed(seed), rand_from_seed(seed)) - 0.5;
	v += (swirl + jitter * 2.0) * turbulence * DELTA;
	// Surfaces: push out, kill the inward motion, slide along with friction.
	if (COLLIDED) {
		p += COLLISION_NORMAL * COLLISION_DEPTH;
		float vn = dot(v, COLLISION_NORMAL);
		if (vn < 0.0) {
			v -= COLLISION_NORMAL * vn;
		}
		v -= v * min(surface_friction * DELTA, 1.0);
	}
	p += v * DELTA;
	VELOCITY = v;
	float a = clamp(age / life, 0.0, 1.0);
	float s = mix(size_start, size_end, sqrt(a));
	// Basis: Y along the motion (length = size * stretch), X / Z = size.
	float spd = length(v);
	vec3 vdir = spd > 0.05 ? v / spd : vec3(0.0, 1.0, 0.0);
	float stretch = 1.0 + min(spd * stretch_k, stretch_max);
	vec3 sx = normalize(cross(vdir, abs(vdir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	TRANSFORM = mat4(vec4(sx * s, 0.0), vec4(vdir * s * stretch, 0.0), vec4(cross(sx, vdir) * s, 0.0), vec4(p, 1.0));
	CUSTOM = vec4(age, temp, CUSTOM.z, life);
}
