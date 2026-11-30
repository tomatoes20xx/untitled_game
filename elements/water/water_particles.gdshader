shader_type particles;
// Water drops. Every particle is a droplet of radius r that
//  - leaves its emitter (jet, sphere, splash hemisphere, or disc / rim),
//  - falls under gravity with quadratic air drag sized to the drop:
//      a = -(3 rho_air Cd / (8 rho_water r)) |v| v
//    so big drops fall fast (~10 m/s terminal) and fine mist hangs in the air,
//  - splashes when it hits a surface: loses most of its speed, slides a
//    little, and is gone soon after.
// CUSTOM = (age s, radius m, random 0-1, lifetime s) -> water_render.gdshader.
render_mode disable_velocity, disable_force;

// 0 = jet (cone around emit_dir), 1 = sphere, 2 = splash (hemisphere around
// emit_dir), 3 = disc in emit_basis' XY plane (rim_only = 1: just its edge,
// rim_bottom = 1: only the lower half of the edge).
uniform int emit_shape = 0;
uniform vec3 emit_pos = vec3(0.0);
uniform vec3 emit_prev = vec3(0.0);
uniform vec3 emit_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 emit_extents = vec3(0.05);   // radius in x
uniform mat3 emit_basis = mat3(1.0);
uniform float rim_only = 0.0;
uniform float rim_bottom = 0.0;
uniform float speed = 2.0;
uniform float speed_random = 0.4;
uniform float cone_deg = 15.0;
uniform float outward = 0.0;
uniform vec3 base_velocity = vec3(0.0);
uniform vec3 follow_delta = vec3(0.0);
uniform float follow_time = 0.0;

uniform float gravity_scale = 1.0;
uniform float radius_min = 0.0015;      // m
uniform float radius_max = 0.005;
uniform float life_min = 0.6;
uniform float life_max = 1.2;
uniform float restitution = 0.12;
uniform float surface_friction = 6.0;
// Drawing: drops are drawn bigger than they are so they read on screen, and
// stretched along their motion like fast droplets look.
uniform float visual_scale = 5.0;
uniform float stretch_k = 0.08;
uniform float stretch_max = 5.0;

const float G = 9.8;
const float DRAG = 3.0 * 1.2 * 0.47 / 8000.0;   // 3 rho_air Cd / (8 rho_water)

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

mat4 drop_transform(vec3 p, vec3 v, float r) {
	float s = r * visual_scale;
	float spd = length(v);
	vec3 vdir = spd > 0.05 ? v / spd : vec3(0.0, -1.0, 0.0);
	float stretch = 1.0 + min(spd * stretch_k, stretch_max);
	vec3 sx = normalize(cross(vdir, abs(vdir.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	return mat4(vec4(sx * s, 0.0), vec4(vdir * s * stretch, 0.0), vec4(cross(sx, vdir) * s, 0.0), vec4(p, 1.0));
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
		out_dir = normalize(mix(dir, radial, 0.6));
	} else if (emit_shape == 2) {
		radial = rand_unit(seed);
		if (dot(radial, dir) < 0.0) {
			radial = reflect(radial, dir);
		}
		pos += radial * emit_extents.x * rand_from_seed(seed);
		out_dir = normalize(radial + dir * 0.35);
	} else {
		float a = rand_from_seed(seed) * 6.2831853;
		if (rim_bottom > 0.5) {
			a = 3.14159265 + rand_from_seed(seed) * 3.14159265;
		}
		float rr = rim_only > 0.5 ? 1.0 : sqrt(rand_from_seed(seed));
		radial = emit_basis * vec3(cos(a), sin(a), 0.0);
		pos += radial * rr * emit_extents.x;
	}
	float spd = speed * (1.0 + (rand_from_seed(seed) * 2.0 - 1.0) * speed_random);
	vec3 v = cone_dir(out_dir, cone_deg, rand_from_seed(seed), rand_from_seed(seed)) * spd;
	v += radial * outward * rand_from_seed(seed) + base_velocity;
	VELOCITY = v;
	float rq = rand_from_seed(seed);
	float r = mix(radius_min, radius_max, rq * rq);   // many small drops, few big ones
	TRANSFORM = drop_transform(pos, v, r);
	CUSTOM = vec4(0.0, r, rand_from_seed(seed), mix(life_min, life_max, rand_from_seed(seed)));
}

void process() {
	float age = CUSTOM.x + DELTA;
	float r = max(CUSTOM.y, 0.0002);
	float life = max(CUSTOM.w, 0.01);
	if (age >= life) {
		ACTIVE = false;
	}
	vec3 p = TRANSFORM[3].xyz;
	if (follow_time > 0.0) {
		p += follow_delta * exp(-age / follow_time);
	}
	vec3 v = VELOCITY;
	v.y -= G * gravity_scale * DELTA;
	v -= v * min(DRAG / r * length(v) * DELTA, 1.0);
	if (COLLIDED) {
		p += COLLISION_NORMAL * COLLISION_DEPTH;
		float vn = dot(v, COLLISION_NORMAL);
		if (vn < 0.0) {
			v -= COLLISION_NORMAL * vn * (1.0 + restitution);
		}
		v -= v * min(surface_friction * DELTA, 1.0);
		life = min(life, age + 0.3);   // splashed: gone soon
	}
	p += v * DELTA;
	VELOCITY = v;
	TRANSFORM = drop_transform(p, v, r);
	CUSTOM = vec4(age, r, CUSTOM.z, life);
}
