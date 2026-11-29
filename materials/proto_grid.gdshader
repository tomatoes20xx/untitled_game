shader_type spatial;
// World-space prototype grid (1 m minor lines, 5 m major lines), triplanar so
// it works on floors, walls and ramps without UVs.

uniform vec3 base_color : source_color = vec3(0.45, 0.47, 0.5);
uniform vec3 line_color : source_color = vec3(0.3, 0.32, 0.35);
uniform float roughness = 0.85;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float grid(vec2 p, float px_width) {
	vec2 a = abs(fract(p - 0.5) - 0.5) / fwidth(p);
	return 1.0 - clamp(min(a.x, a.y) / px_width, 0.0, 1.0);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 p = world_pos.xz;
	if (n.x > n.y && n.x > n.z) {
		p = world_pos.zy;
	} else if (n.z > n.y) {
		p = world_pos.xy;
	}
	float minor = grid(p, 1.0) * 0.45;
	float major = grid(p / 5.0, 1.5);
	ALBEDO = mix(base_color, line_color, max(minor, major));
	ROUGHNESS = roughness;
}
