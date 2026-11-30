shader_type spatial;
// Draws fire_particles.gdshader parcels as soft, wispy camera-facing puffs.
// Premultiplied alpha: hot gas ADDS black-body light (colour and T^4
// brightness from its temperature) while cool soot DARKENS what is behind it,
// in one pass. INSTANCE_CUSTOM = (age, temperature K, random, lifetime).
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://elements/fire/fire_common.gdshaderinc"

uniform float intensity = 3.0;          // brightness of an 1800 K flame
uniform float soot_opacity = 0.35;
uniform vec3 soot_color : source_color = vec3(0.05, 0.045, 0.045);
uniform float flame_occlusion = 0.15;   // how much bright flame hides what's behind
uniform float wispiness = 0.55;
// When in its life soot / vapour starts to show (fraction of life): fire
// smoke appears late; steam is visible from the start.
uniform float soot_age_start = 0.25;
uniform float soot_age_full = 0.55;
// Puffs fade out this close to the camera (m) so they never get sliced by
// the near clipping plane (that shows as straight cuts across the view).
uniform vec2 near_fade = vec2(0.12, 0.6);

varying vec4 pdata;
varying float stretched;

void vertex() {
	pdata = INSTANCE_CUSTOM;
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 ax = MODEL_MATRIX[1].xyz;                 // along the motion, |ax| = size * stretch
	float al = max(length(ax), 1e-5);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - c);
	vec3 right = cross(ax / al, to_cam);
	float rl = length(right);
	// Seen from the side: a tongue stretched along its motion. Seen end-on
	// (e.g. looking down your own flame jet): a round, spinning puff.
	float side_on = smoothstep(0.12, 0.45, rl);
	stretched = side_on * clamp(al / s - 1.0, 0.0, 1.0);
	float ang = pdata.z * 6.2831853 + pdata.x * (pdata.z - 0.5) * 2.5;
	vec3 r_round = INV_VIEW_MATRIX[0].xyz * cos(ang) + INV_VIEW_MATRIX[1].xyz * sin(ang);
	vec3 u_round = -INV_VIEW_MATRIX[0].xyz * sin(ang) + INV_VIEW_MATRIX[1].xyz * cos(ang);
	vec3 r_side = rl > 1e-4 ? right / rl : r_round;
	vec3 rvec = normalize(mix(r_round, r_side, side_on)) * s;
	vec3 uvec = mix(u_round * s, ax, side_on);
	vec3 world = c + rvec * VERTEX.x + uvec * VERTEX.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float age = pdata.x;
	float temp = pdata.y;
	float life = max(pdata.w, 0.001);
	float a = clamp(age / life, 0.0, 1.0);
	vec2 p = UV * 2.0 - 1.0;
	p.y = -p.y;                                    // +y = leading end (tip of the tongue)
	// Tongues taper toward their tip.
	float taper = 1.0 - 0.5 * stretched * clamp(p.y * 0.5 + 0.5, 0.0, 1.0);
	float r = length(vec2(p.x / taper, p.y));
	float n = fire_fbm2(p * vec2(1.7, 1.2) + vec2(pdata.z * 17.0, pdata.z * 5.0 - TIME * 1.6));
	float dens = smoothstep(1.0, 0.12, r + (n - 0.5) * wispiness * 2.0);
	// Always fade out before the card's edge (the noise must never reach it,
	// or puffs show straight, square edges).
	dens *= 1.0 - smoothstep(0.72, 0.98, length(p));
	dens *= smoothstep(0.0, 0.06, a) * (1.0 - smoothstep(0.72, 1.0, a));
	vec3 glow = fire_blackbody(temp) * fire_radiance(temp) * intensity * dens;
	// Soot only once the gas has cooled, in the later part of its life.
	float soot = dens * soot_opacity * smoothstep(1200.0, 800.0, temp) * smoothstep(soot_age_start, soot_age_full, a);
	float near = smoothstep(near_fade.x, near_fade.y, -VERTEX.z);
	ALBEDO = (glow + soot_color * soot) * near;
	// Flame gas also dims what is behind it a little (so cooling red flame
	// reads as dark red against the sky, not as a pink glow).
	ALPHA = clamp(soot + dens * flame_occlusion, 0.0, 1.0) * near;
}
