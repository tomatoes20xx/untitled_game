shader_type spatial;
// A free-flying blob of water (water ball, the orb in the hand): its surface
// rings in a few low modes (surface tension), it bends the light behind it
// (screen refraction), mirrors the sky at grazing angles (Fresnel) and
// catches the sun as a sharp highlight. Not fully opaque: the screen copy
// it refracts has no transparent things (fire) in it, so it lets a little of
// the real view through to keep fire behind it visible.
render_mode blend_mix, depth_draw_always, cull_back, specular_schlick_ggx;

#include "res://elements/fire/fire_common.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(0.62, 0.84, 0.96);
uniform float wobble = 0.09;
uniform float refraction = 0.06;
uniform float seed = 0.0;

void vertex() {
	vec3 n = normalize(VERTEX);
	float t = TIME * 9.0 + seed * 17.0;
	float w = sin(t + n.y * 3.0) * 0.5 + sin(t * 1.31 + n.x * 4.0 + 1.0) * 0.35
		+ (fire_noise3(n * 2.5 + vec3(TIME * 1.5 + seed)) - 0.5) * 0.8;
	VERTEX += NORMAL * w * wobble * length(VERTEX);
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - facing, 3.0);
	vec2 off = NORMAL.xy * refraction * (0.4 + facing);
	vec3 refr = textureLod(screen_tex, SCREEN_UV - off, 1.0).rgb;
	ALBEDO = vec3(0.02, 0.03, 0.04);
	EMISSION = refr * tint * (1.0 - fres * 0.7) + vec3(0.85, 0.92, 1.0) * fres * 0.45;
	ROUGHNESS = 0.04;
	METALLIC = 0.0;
	SPECULAR = 0.7;
	ALPHA = mix(0.62, 0.95, fres);
}
