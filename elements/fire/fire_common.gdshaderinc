// Shared fire maths for the fire shaders.

// Colour of a black body at temperature t (K), brightest channel = 1.
// Planckian locus (Krystek's u,v fit) -> XYZ -> linear sRGB.
vec3 fire_blackbody(float t) {
	t = clamp(t, 1000.0, 12000.0);
	float t2 = t * t;
	float u = (0.860117757 + 1.54118254e-4 * t + 1.28641212e-7 * t2) / (1.0 + 8.42420235e-4 * t + 7.08145163e-7 * t2);
	float v = (0.317398726 + 4.22806245e-5 * t + 4.20481691e-8 * t2) / (1.0 - 2.89741816e-5 * t + 1.61456053e-7 * t2);
	float d = 2.0 * u - 8.0 * v + 4.0;
	float x = 3.0 * u / d;
	float y = 2.0 * v / d;
	vec3 xyz = vec3(x / y, 1.0, (1.0 - x - y) / y);
	vec3 rgb = mat3(vec3(3.2404542, -0.9692660, 0.0556434),
			vec3(-1.5371385, 1.8760108, -0.2040259),
			vec3(-0.4985314, 0.0415560, 1.0572252)) * xyz;
	rgb = max(rgb, vec3(0.0));
	return rgb / max(max(rgb.r, max(rgb.g, rgb.b)), 1e-4);
}

// Glowing soot radiance relative to an 1800 K flame (Stefan-Boltzmann T^4),
// with anything below ~700 K treated as not visibly glowing.
float fire_radiance(float t) {
	float r = max(t, 0.0) / 1800.0;
	return max(r * r * r * r - 0.0227, 0.0) / 0.9773;
}

float fire_hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float fire_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = fire_hash21(i);
	float b = fire_hash21(i + vec2(1.0, 0.0));
	float c = fire_hash21(i + vec2(0.0, 1.0));
	float d = fire_hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fire_fbm2(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * fire_noise2(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return s / 0.875;
}

float fire_hash31(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float fire_noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(fire_hash31(i), fire_hash31(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(fire_hash31(i + vec3(0.0, 1.0, 0.0)), fire_hash31(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
			mix(mix(fire_hash31(i + vec3(0.0, 0.0, 1.0)), fire_hash31(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(fire_hash31(i + vec3(0.0, 1.0, 1.0)), fire_hash31(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}
