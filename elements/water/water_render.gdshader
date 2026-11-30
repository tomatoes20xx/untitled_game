shader_type spatial;
// Draws water_particles.gdshader drops: small clear streaks with a bright
// rim and a glint (drops act as tiny lenses), or, with mist = 1, soft white
// spray mist. INSTANCE_CUSTOM = (age, radius, random, lifetime).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://elements/fire/fire_common.gdshaderinc"

uniform vec3 water_color : source_color = vec3(0.62, 0.78, 0.9);
uniform vec3 highlight_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float opacity = 0.75;
uniform float mist = 0.0;
// Fade out this close to the camera (m): never sliced by the near plane.
uniform vec2 near_fade = vec2(0.08, 0.35);

varying vec4 pdata;

void vertex() {
	pdata = INSTANCE_CUSTOM;
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 ax = MODEL_MATRIX[1].xyz;
	float al = max(length(ax), 1e-5);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - c);
	vec3 right = cross(ax / al, to_cam);
	float rl = length(right);
	float side_on = smoothstep(0.12, 0.45, rl);
	vec3 r_side = rl > 1e-4 ? right / rl : INV_VIEW_MATRIX[0].xyz;
	vec3 rvec = normalize(mix(INV_VIEW_MATRIX[0].xyz, r_side, side_on)) * s;
	vec3 uvec = mix(INV_VIEW_MATRIX[1].xyz * s, ax, side_on);
	vec3 world = c + rvec * VERTEX.x + uvec * VERTEX.y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float a = clamp(pdata.x / max(pdata.w, 0.001), 0.0, 1.0);
	vec2 p = UV * 2.0 - 1.0;
	float fade = smoothstep(0.0, 0.05, a) * (1.0 - smoothstep(0.7, 1.0, a))
		* smoothstep(near_fade.x, near_fade.y, -VERTEX.z);
	if (mist > 0.5) {
		float n = fire_fbm2(p * 1.6 + vec2(pdata.z * 13.0, TIME * 0.4));
		float dens = smoothstep(1.0, 0.1, length(p) + (n - 0.5) * 0.6);
		dens *= 1.0 - smoothstep(0.72, 0.98, length(p));   // never reach the card's edge
		ALBEDO = vec3(0.9, 0.94, 0.98);
		ALPHA = dens * opacity * fade;
	} else {
		float r = length(p);
		float drop = smoothstep(1.0, 0.75, r);
		float rim = smoothstep(0.45, 0.9, r) * drop;
		float glint = smoothstep(0.32, 0.0, length(p - vec2(-0.25, 0.35)));
		ALBEDO = mix(water_color, highlight_color, clamp(rim * 0.7 + glint, 0.0, 1.0));
		ALPHA = drop * opacity * fade * (0.55 + 0.45 * max(rim, glint));
	}
}
