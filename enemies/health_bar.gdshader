// A health bar that always faces the camera: dark frame, the HP left in
// `fill_color`, and the HP just lost (`lag` > fill) as a pale strip that
// drains after it.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform float lag : hint_range(0.0, 1.0) = 1.0;
uniform vec4 fill_color : source_color = vec4(0.86, 0.16, 0.1, 1.0);
uniform float opacity = 1.0;
// Frame thickness in UV (x, y).
uniform vec2 frame = vec2(0.014, 0.16);

void vertex() {
	// Billboard: keep the position, take the camera's orientation.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec3 col = vec3(0.04, 0.035, 0.035);
	vec2 lo = frame;
	vec2 hi = vec2(1.0) - frame;
	if (UV.x > lo.x && UV.x < hi.x && UV.y > lo.y && UV.y < hi.y) {
		float x = (UV.x - lo.x) / (hi.x - lo.x);
		float y = (UV.y - lo.y) / (hi.y - lo.y);
		col = vec3(0.16, 0.14, 0.14);
		if (x < lag) {
			col = vec3(1.0, 0.86, 0.62);
		}
		if (x < fill) {
			col = fill_color.rgb * (1.15 - 0.35 * y);
		}
	}
	ALBEDO = col;
	ALPHA = 0.9 * opacity;
}
