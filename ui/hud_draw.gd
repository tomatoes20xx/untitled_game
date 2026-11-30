extends RefCounted
## Drawing helpers shared by the hand HUD, the spell wheel and the armed-spell
## prompt (use with preload, e.g. const HudDraw := preload("res://ui/hud_draw.gd")).


## Soft radial glow in the spell's colour with a hot centre and a highlight.
## alpha fades the whole orb (dimmed orbs = spells not in a hand).
static func draw_orb(ci: CanvasItem, c: Vector2, r: float, color: Color, alpha := 1.0) -> void:
	var steps := 14
	for i in steps:
		var k := float(i) / float(steps - 1)
		var col := color.darkened(0.55).lerp(color.lightened(0.15), k)
		col = col.lerp(Color(1, 0.97, 0.85), maxf(k - 0.7, 0.0) / 0.3 * 0.8)
		col.a = alpha
		ci.draw_circle(c, r * (1.0 - k * 0.85), col, true, -1.0, true)
	ci.draw_circle(c + Vector2(-r * 0.3, -r * 0.33), r * 0.16, Color(1, 1, 1, 0.35 * alpha), true, -1.0, true)


## Empty dark socket (backing for an orb).
static func draw_socket(ci: CanvasItem, c: Vector2, r: float, alpha := 1.0) -> void:
	ci.draw_circle(c, r + 2.0, Color(0, 0, 0, 0.45 * alpha), true, -1.0, true)
	ci.draw_circle(c, r - 1.0, Color(0.03, 0.03, 0.04, 0.95 * alpha), true, -1.0, true)


## Text with a soft drop shadow. pos = baseline; align 0 = left, 0.5 = centre,
## 1 = right of pos.x.
static func draw_text(ci: CanvasItem, pos: Vector2, text: String, size: int, color: Color, align := 0.5) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := Vector2(pos.x - w * align, pos.y)
	ci.draw_string(font, p + Vector2(0, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.55 * color.a))
	ci.draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Display name of the first key / mouse button bound to an InputMap action.
static func key_name(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	for ev in InputMap.action_get_events(action):
		var k := ev as InputEventKey
		if k:
			var code := k.keycode
			if code == KEY_NONE:
				code = k.physical_keycode
				if DisplayServer.get_name() != "headless":
					code = DisplayServer.keyboard_get_keycode_from_physical(code)
			return OS.get_keycode_string(code)
		var m := ev as InputEventMouseButton
		if m:
			match m.button_index:
				MOUSE_BUTTON_LEFT: return "LMB"
				MOUSE_BUTTON_RIGHT: return "RMB"
				MOUSE_BUTTON_MIDDLE: return "MMB"
			return "Mouse %d" % m.button_index
	return "?"


## Small filled triangle pointing along dir (for "this way" hints).
static func draw_arrow(ci: CanvasItem, tip: Vector2, dir: Vector2, size: float, color: Color) -> void:
	var d := dir.normalized()
	var n := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([tip, tip - d * size + n * size * 0.6, tip - d * size - n * size * 0.6]), color)
