shader_type spatial;
// The dense burning heart of a fireball: hottest (white-yellow) where you
// look straight into it, cooler orange-red toward the rim, with boiling noise.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_back, shadows_disabled;

#include "res://elements/fire/fire_common.gdshaderinc"

uniform float core_temp = 2100.0;
uniform float rim_temp = 1350.0;
uniform float intensity = 2.4;

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float n = fire_noise3(lpos * 9.0 + vec3(0.0, -TIME * 4.0, TIME * 1.3));
	float temp = mix(rim_temp, core_temp, pow(facing, 1.2)) + (n - 0.5) * 350.0;
	float cover = smoothstep(0.0, 0.45, facing + (n - 0.5) * 0.5);
	ALBEDO = fire_blackbody(temp) * fire_radiance(temp) * intensity * cover;
	ALPHA = cover * 0.35;
}
