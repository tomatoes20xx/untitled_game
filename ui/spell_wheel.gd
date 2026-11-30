extends Control
## One hand's spell wheel (drawn by the HandHUD). SpellCaster owns the state:
## it opens while a hand key (Q / E) is held, the mouse moves wheel_cursor,
## wheel_hover is the spell it points at. This only draws it:
## every spell as an orb around the crosshair (list order, so an element's
## spells are neighbours; the coloured arc outside them groups the elements),
## the pointed-at spell enlarged and named in the middle, L / R pips on the
## spells each hand holds, and the number key that arms each spell.

const HudDraw := preload("res://ui/hud_draw.gd")

const R_BACK := 182.0    # dark disc behind the wheel
const R_SLOT := 112.0    # orb centres
const R_ARC := 146.0     # element arc
const R_LABEL := 166.0   # spell names
const ORB := 21.0
const ORB_HOVER := 28.0
const FADE_IN := 0.07    # real seconds
const FADE_OUT := 0.1

var caster: SpellCaster

var _fade := 0.0
var _side := -1.0        # hand of the wheel being drawn (kept while it fades out)
var _hover := -1
var _keys := {}          # side -> name of its hand key


func _ready() -> void:
	# (Already in the tree: plain set_anchors_preset would keep the zero size.)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keys[1.0] = HudDraw.key_name(&"switch_spell_right")
	_keys[-1.0] = HudDraw.key_name(&"switch_spell_left")


func _process(delta: float) -> void:
	if caster == null:
		return
	var real_dt := delta / maxf(Engine.time_scale, 0.001)
	var open := caster.wheel_side != 0.0
	if open:
		_side = caster.wheel_side
		_hover = caster.wheel_hover
		_fade = minf(_fade + real_dt / FADE_IN, 1.0)
	else:
		_fade = maxf(_fade - real_dt / FADE_OUT, 0.0)
	visible = _fade > 0.0
	if visible:
		queue_redraw()


func _draw() -> void:
	var spells := caster.spells
	var n := spells.size()
	if n == 0:
		return
	var a := _fade
	var c := size * 0.5
	var grow := lerpf(0.92, 1.0, a)
	var step := TAU / n
	var this_hand := caster.get_selected_index(_side)

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.02, 0.25 * a))
	draw_circle(c, R_BACK * grow, Color(0.02, 0.02, 0.03, 0.6 * a), true, -1.0, true)
	draw_arc(c, R_BACK * grow, 0.0, TAU, 96, Color(1, 1, 1, 0.1 * a), 1.5, true)

	# Element arcs: a wider gap where the element changes.
	for i in n:
		var ang := caster.wheel_angle(i)
		var sp: Spell = spells[i]
		var gap_a := 0.025 if spells[posmod(i - 1, n)].element == sp.element else 0.09
		var gap_b := 0.025 if spells[(i + 1) % n].element == sp.element else 0.09
		var col := sp.icon_color
		col.a = (0.95 if i == _hover else 0.4) * a
		draw_arc(c, R_ARC * grow, ang - step * 0.5 + gap_a, ang + step * 0.5 - gap_b, 24, col, 5.0 if i == _hover else 3.0, true)

	# Pointer from the middle toward the mouse travel.
	var cur := caster.wheel_cursor if caster.wheel_side != 0.0 else Vector2.ZERO
	if cur.length() >= caster.wheel_deadzone:
		var d := cur.normalized()
		var reach := clampf(cur.length() / caster.wheel_reach, 0.0, 1.0)
		var tip := c + d * lerpf(40.0, R_SLOT - ORB_HOVER - 10.0, reach) * grow
		draw_line(c + d * 30.0, tip, Color(1, 1, 1, 0.45 * a), 2.0, true)
		HudDraw.draw_arrow(self, tip + d * 6.0, d, 9.0, Color(1, 1, 1, 0.75 * a))

	for i in n:
		var sp: Spell = spells[i]
		var d := Vector2.from_angle(caster.wheel_angle(i))
		var p := c + d * R_SLOT * grow
		var hov := i == _hover
		var r := ORB_HOVER if hov else ORB
		HudDraw.draw_socket(self, p, r + 5.0, a)
		HudDraw.draw_orb(self, p, r, sp.icon_color, a * (1.0 if hov or i == this_hand else 0.7))
		if hov:
			draw_arc(p, r + 4.0, 0.0, TAU, 48, Color(sp.icon_color.lightened(0.35), a), 3.0, true)
		elif i == this_hand:
			draw_arc(p, r + 4.0, 0.0, TAU, 48, Color(1, 1, 1, 0.7 * a), 2.0, true)
		# Which hand holds it: bright pip = this wheel's hand.
		var pip := 0
		for h: float in [_side, -_side]:
			if caster.get_selected_index(h) != i:
				continue
			var pc := p + Vector2(r * 0.78 + pip * 17.0, -r * 0.78)
			var mine := h == _side
			draw_circle(pc, 8.0, Color(0.95, 0.95, 0.92, a) if mine else Color(0.1, 0.1, 0.12, 0.9 * a), true, -1.0, true)
			draw_arc(pc, 8.0, 0.0, TAU, 24, Color(1, 1, 1, 0.4 * a), 1.0, true)
			HudDraw.draw_text(self, pc + Vector2(0, 4), "L" if h < 0.0 else "R", 11,
					Color(0.05, 0.05, 0.06, a) if mine else Color(1, 1, 1, 0.8 * a))
			pip += 1
		# Name outside the orb, number key (arms it) in front.
		var lp := c + d * (R_SLOT + r + 26.0) * grow + Vector2(0, 5)
		var align := 0.5 - 0.5 * clampf(d.x * 1.8, -1.0, 1.0)
		var key := "%d  " % (i + 1) if i < 9 else ""
		var fs := 16 if hov else 14
		var font := ThemeDB.fallback_font
		var kw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var nw := font.get_string_size(sp.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x0 := lp.x - (kw + nw) * align
		HudDraw.draw_text(self, Vector2(x0, lp.y), key, 12, Color(1, 1, 1, 0.6 * a), 0.0)
		HudDraw.draw_text(self, Vector2(x0 + kw, lp.y), sp.display_name, fs,
				Color(1, 1, 1, (1.0 if hov else 0.72) * a), 0.0)

	# Middle: which hand, what you'd get, how to take it.
	var hand_key: String = _keys[_side]
	HudDraw.draw_text(self, c + Vector2(0, -26), "RIGHT HAND" if _side > 0.0 else "LEFT HAND", 12, Color(1, 1, 1, 0.5 * a))
	if _hover >= 0:
		var sp: Spell = spells[_hover]
		HudDraw.draw_text(self, c + Vector2(0, 2), sp.display_name, 20, Color(1, 1, 1, a))
		var verb := "keep" if _hover == this_hand else "take"
		HudDraw.draw_text(self, c + Vector2(0, 24), "release %s to %s" % [hand_key, verb], 11, Color(1, 1, 1, 0.45 * a))
	else:
		var cur_name := (spells[this_hand] as Spell).display_name if this_hand >= 0 else "Empty"
		HudDraw.draw_text(self, c + Vector2(0, 2), cur_name, 17, Color(1, 1, 1, 0.55 * a))
		HudDraw.draw_text(self, c + Vector2(0, 24), "move the mouse to pick", 11, Color(1, 1, 1, 0.45 * a))
