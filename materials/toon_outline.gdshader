shader_type spatial;
// Inverted-hull ink outline: the mesh pushed out along its normals, drawn
// back faces only, flat ink colour. Used as next_pass of the toon materials.
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;

uniform vec3 ink_color : source_color = vec3(0.13, 0.10, 0.13);
// Thickness in metres (object space).
uniform float thickness = 0.0011;

void vertex() {
	VERTEX += normalize(NORMAL) * thickness;
}

void fragment() {
	ALBEDO = ink_color;
}
