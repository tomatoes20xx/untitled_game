shader_type spatial;
// Cel-shaded skin/cloth for the first-person hands: two flat tones (lit /
// lavender shadow) with a soft terminator, a faint rim, and the ink linework
// that is painted into the albedo texture. Pair with toon_outline.gdshader
// as next_pass for the outer ink line.
render_mode ambient_light_disabled, specular_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec3 base_color : source_color = vec3(1.0);
// Shadow side = albedo * shadow_color * shadow_level (always present, no black).
uniform vec3 shadow_color : source_color = vec3(0.70, 0.60, 0.86);
uniform float shadow_level = 0.62;
// Where the terminator sits (N.L) and how soft it is.
uniform float terminator = 0.05;
uniform float softness = 0.05;
uniform float lit_level = 0.80;
uniform vec3 rim_color : source_color = vec3(1.0, 0.97, 1.0);
uniform float rim_strength = 0.12;

void fragment() {
	ALBEDO = texture(albedo_tex, UV).rgb * base_color;
	ROUGHNESS = 1.0;
	// Base (shadow) tone everywhere; light() adds the lit tone on top.
	EMISSION = ALBEDO * shadow_color * shadow_level;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	EMISSION += rim_color * rim * rim_strength * ALBEDO;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float lit = smoothstep(terminator - softness, terminator + softness, ndl) * ATTENUATION;
	vec3 gain = max(vec3(lit_level) - shadow_color * shadow_level, vec3(0.0));
	vec3 energy = LIGHT_IS_DIRECTIONAL ? min(LIGHT_COLOR, vec3(1.0)) : LIGHT_COLOR * 0.5;
	DIFFUSE_LIGHT += gain * lit * energy;
}
