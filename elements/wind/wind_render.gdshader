shader_type spatial;
// Draws wind_particles.gdshader wisps: pale streaks along the motion of the
// air, bent along their path, trailing off behind the head and broken up
// into wisps by noise. Inked like the hands: a white core with a slate rim,
// so they read against the bright sky and the grey floor alike (the rim
// only shows once a streak is a few pixels wide).
// Basis from the particle: X length = width, Y = along * length,
// Z = curvature vector. INSTANCE_CUSTOM = (age, distance, speed factor, life).
// Use a QuadMesh subdivided along its height so the streak can bend.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform vec4 color : source_color = vec4(0.95, 0.98, 1.0, 1.0);
uniform float opacity = 0.6;
uniform vec4 edge_color : source_color = vec4(0.36, 0.45, 0.58, 1.0);
// Rim: share of the half-width that is ink (0 = none).
uniform float rim = 0.38;
uniform float wispiness = 0.6;
// Streaks fade out this close to the camera (m) so the near plane never
// slices them.
uniform vec2 near_fade = vec2(0.12, 0.6);
// Thinner than this on screen (pixels) they get wider and fainter instead
// (no flickering sub-pixel lines).
uniform float min_pixels = 1.6;

varying vec4 pdata;
varying float thin;
varying float wpx;
varying float pid;

uint hash_u(uint x) {
	x ^= x >> 16u;
	x *= 0x7feb352du;
	x ^= x >> 15u;
	x *= 0x846ca68bu;
	x ^= x >> 16u;
	return x;
}

float hash1(float p, uint salt) {
	return float(hash_u(uint(int(floor(p + 0.5))) * 1597334677u ^ salt) >> 8u) / 16777215.0;
}

float noise1(float p, uint salt) {
	float i = floor(p);
	float f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(hash1(i, salt), hash1(i + 1.0, salt), f);
}

void vertex() {
	pdata = INSTANCE_CUSTOM;
	pid = float(INSTANCE_ID);
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 ax = MODEL_MATRIX[1].xyz;
	float len = max(length(ax), 1e-5);
	vec3 a = ax / len;
	float w = length(MODEL_MATRIX[0].xyz);
	vec3 k = MODEL_MATRIX[2].xyz;
	// Keep the bend gentle enough for the parabola to look like an arc.
	float kl = length(k) * len;
	if (kl > 1.6) {
		k *= 1.6 / kl;
	}
	float s = VERTEX.y * len;
	vec3 tang = normalize(a + k * s);
	vec3 pos = c + a * s + k * (0.5 * s * s);
	vec3 to_cam = CAMERA_POSITION_WORLD - pos;
	float dist = length(to_cam);
	vec3 side = cross(tang, to_cam / max(dist, 1e-4));
	float sl = length(side);
	side = sl > 1e-4 ? side / sl : INV_VIEW_MATRIX[0].xyz;
	float px = dist * 2.0 / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float wmin = px * min_pixels;
	thin = clamp(w / max(wmin, 1e-6), 0.0, 1.0);
	w = max(w, wmin);
	wpx = w / max(px, 1e-6);
	pos += side * VERTEX.x * w;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(pos, 1.0);
}

void fragment() {
	float age = pdata.x;
	float life = max(pdata.w, 0.001);
	float t = clamp(age / life, 0.0, 1.0);
	float along = 1.0 - UV.y;                  // 0 = tail, 1 = head
	float across = UV.x * 2.0 - 1.0;
	float ac = abs(across);
	float body = 1.0 - smoothstep(0.62, 1.0, ac);
	float ink = rim * smoothstep(3.0, 7.0, wpx);
	float core = 1.0 - smoothstep(1.0 - ink - 0.12, 1.0 - ink + 0.05, ac);
	float shape = smoothstep(0.0, 0.75, along) * (1.0 - smoothstep(0.82, 1.0, along));
	uint salt = hash_u(uint(pid) + 7u);
	float n = noise1(along * 3.5 - age * 2.0 + pdata.y * 0.7, salt);
	float wisp = mix(1.0, smoothstep(0.2, 0.7, n), wispiness);
	float fade = smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.55, 1.0, t));
	float near = smoothstep(near_fade.x, near_fade.y, -VERTEX.z);
	ALBEDO = mix(edge_color.rgb, color.rgb, ink > 0.0 ? core : 1.0);
	ALPHA = clamp(opacity * body * shape * wisp * fade * near * thin, 0.0, 1.0);
}
