shader_type spatial;
// The water shield's wall: a curved film of water flowing over itself.
// Rings run out from the centre, slow noise makes it flow, and every hit
// (hits[]) sends out a ripple. Like a real thin sheet of water it is mostly
// see-through: a light cool tint, sky reflection that grows toward grazing
// angles (Fresnel), sun glints on the moving ripples, white foam at its torn
// rim. The mesh lies in local XY (disc of `radius`), bulging toward -Z.
//
// It deliberately does NOT use the screen texture (refraction): Godot takes
// that copy before transparent things are drawn, so flames and fireballs
// behind the shield would vanish from it, and its offset sampling leaves
// seams at the rim. Everything behind the film stays visible through it.
// Unshaded: scene lights (a fireball's orange light right next to it) would
// tint the thin film oddly; it carries its own sky reflection and glints.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

#include "res://elements/fire/fire_common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.62, 0.8, 0.92);
uniform vec3 sky_color : source_color = vec3(0.82, 0.9, 1.0);
uniform float radius = 0.85;
// How much of the film covers the view head-on / at grazing angles.
uniform float film_opacity = 0.16;
uniform float edge_opacity = 0.55;
// xy = local hit point, z = TIME of the hit, w = strength (0 = unused)
uniform vec4 hits[6];
// Clock the hit times use (set from GDScript every frame).
uniform float now = 0.0;

varying vec3 lp;

// Height of the water surface at xy (x) and how much of it is a breaking
// ripple crest from a hit (y).
vec2 wave(vec2 xy) {
	float r = length(xy) / radius;
	float h = sin(r * 14.0 - TIME * 7.0) * 0.004 * r;
	h += (fire_noise2(xy * 4.0 + vec2(0.0, TIME * 1.6)) - 0.5) * 0.014;
	float crest = 0.0;
	for (int i = 0; i < 6; i++) {
		float age = now - hits[i].z;
		if (hits[i].w > 0.0 && age >= 0.0 && age < 2.4) {
			// A ring that runs out from the hit at 1.6 m/s, fading as it spreads.
			float d = distance(xy, hits[i].xy);
			float front = smoothstep(age * 1.6 + 0.05, age * 1.6 - 0.12, d);
			float env = exp(-age * 1.6) * exp(-d * 0.9) * front * hits[i].w;
			float ph = d * 22.0 - age * 26.0;
			h += sin(ph) * env * 0.06;
			crest += smoothstep(0.75, 1.0, sin(ph)) * env;
		}
	}
	return vec2(h, crest);
}

void vertex() {
	// The shape stays smooth (displacing it folds the rim over itself, seen
	// edge-on); the ripples live in the shading below.
	lp = VERTEX;
}

void fragment() {
	// Light the side we are looking at: the caster sees the wall from behind.
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	// Ripples are evaluated per pixel (smooth, no triangle facets): they tilt
	// the surface normal and catch the light.
	float e = 0.01;
	vec2 w = wave(lp.xy);
	float h = w.x;
	vec2 slope = vec2(wave(lp.xy + vec2(e, 0.0)).x - h, wave(lp.xy + vec2(0.0, e)).x - h) / e;
	vec3 tilt = mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * vec3(-slope, 0.0));
	NORMAL = normalize(NORMAL + tilt * 0.6);
	// Rim: the outline is a rounded rectangle (UV holds its coordinates).
	vec2 q = UV * 2.0 - 1.0;
	float r = pow(pow(abs(q.x), 4.0) + pow(abs(q.y), 4.0), 0.25);
	float n = fire_noise2(lp.xy * 9.0 + vec2(TIME * 0.7, -TIME * 2.2));
	float foam = smoothstep(0.86, 1.0, r + (n - 0.5) * 0.14);
	float crest = clamp(w.y, 0.0, 1.0) * (1.0 - foam);
	float facing = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - facing, 3.0);
	float glint = smoothstep(0.004, 0.02, abs(h)) * (1.0 - foam);
	// A faint cool tint, the sky mirrored more toward grazing angles, bright
	// glints where ripples tilt the surface, white foam at the rim and on the
	// crests of impact ripples.
	vec3 film = tint * 0.5 + sky_color * (fres * 0.6 + glint * 0.5);
	ALBEDO = mix(film, vec3(0.94, 0.97, 1.0), max(foam, crest * 0.85));
	float cover = max(max(mix(film_opacity, edge_opacity, fres), glint * 0.35), max(foam, crest * 0.7));
	ALPHA = cover * (1.0 - smoothstep(0.985, 1.0, r + (n - 0.5) * 0.04));
}
