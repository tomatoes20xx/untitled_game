extends CanvasLayer
## Hand HUD: one panel per hand (left hand bottom-left, right hand
## bottom-right) and a crosshair. Each panel names the hand and the spell it
## holds, with a socket on its right side showing that spell (empty socket =
## no spell). The socket ring lights up while that hand is casting.
## Q / E switch the left / right hand's spell; clicking a panel cycles it too
## (left click = next, right click = previous).

const MARGIN := 24.0
const PANEL_SIZE := Vector2(250, 76)

var _caster: SpellCaster
var _panels := {}   # side -> {name: Label, socket: Socket}


## Round socket that holds a spell orb.
class Socket extends Control:
	var color := Color.WHITE
	var filled := false
	var casting := false
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta
		if casting:
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 2.0
		draw_circle(c, r + 2.0, Color(0, 0, 0, 0.45), true, -1.0, true)
		draw_circle(c, r - 1.0, Color(0.03, 0.03, 0.04, 0.95), true, -1.0, true)
		if filled:
			# Orb: soft radial glow in the spell's colour, hot centre.
			var steps := 14
			for i in steps:
				var k := float(i) / float(steps - 1)
				var col := color.darkened(0.55).lerp(color.lightened(0.15), k)
				col = col.lerp(Color(1, 0.97, 0.85), maxf(k - 0.7, 0.0) / 0.3 * 0.8)
				draw_circle(c, (r - 6.0) * (1.0 - k * 0.85), col, true, -1.0, true)
			draw_circle(c + Vector2(-r * 0.22, -r * 0.25), r * 0.12, Color(1, 1, 1, 0.35), true, -1.0, true)
		var ring := Color(1, 1, 1, 0.22)
		var width := 2.0
		if filled and casting:
			var pulse := 0.65 + 0.35 * sin(_t * 9.0)
			ring = color.lightened(0.25) * Color(1, 1, 1, pulse)
			width = 3.0
		elif filled:
			ring = color * Color(1, 1, 1, 0.55)
		draw_arc(c, r - 1.0, 0.0, TAU, 48, ring, width, true)


func _ready() -> void:
	layer = 10
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_crosshair(root)
	_caster = get_tree().get_first_node_in_group(&"spell_caster") as SpellCaster
	if _caster == null:
		push_warning("HandHUD: no SpellCaster in the scene")
		return
	_panels[-1.0] = _build_panel(root, -1.0)
	_panels[1.0] = _build_panel(root, 1.0)
	_caster.spell_selected.connect(func(_side: float, _index: int) -> void: _refresh())
	_refresh()


func _process(_delta: float) -> void:
	if _caster == null:
		return
	for side: float in _panels:
		var sock: Socket = _panels[side]["socket"]
		var casting := _caster.is_casting(side)
		if sock.casting != casting:
			sock.casting = casting
			sock.queue_redraw()


func _build_crosshair(root: Control) -> void:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_CENTER)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(c)
	for spec in [[Vector2(6, 6), Color(0, 0, 0, 0.5)], [Vector2(3, 3), Color(1, 1, 1, 0.9)]]:
		var r := ColorRect.new()
		r.size = spec[0]
		r.position = -(spec[0] as Vector2) * 0.5
		r.color = spec[1]
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.add_child(r)


func _build_panel(root: Control, side: float) -> Dictionary:
	var right := side > 0.0
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.07, 0.6)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 16
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = PANEL_SIZE
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT if right else Control.PRESET_BOTTOM_LEFT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	if right:
		panel.offset_right = -MARGIN
	else:
		panel.offset_left = MARGIN
	panel.offset_bottom = -MARGIN
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		var mb := ev as InputEventMouseButton
		if mb and mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
			var step := 1 if mb.button_index == MOUSE_BUTTON_LEFT else -1
			_caster.select_spell(_caster.get_selected_index(side) + step, side)
			panel.accept_event())
	root.add_child(panel)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_constant_override("separation", 0)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)

	var hand := _label("RIGHT HAND  ·  SECONDARY" if right else "LEFT HAND  ·  PRIMARY", 11, Color(1, 1, 1, 0.5))
	text.add_child(hand)
	var spell_name := _label("", 20, Color(1, 1, 1, 0.95))
	text.add_child(spell_name)
	var hint := _label("E to switch" if right else "Q to switch", 11, Color(1, 1, 1, 0.38))
	text.add_child(hint)

	var sock := Socket.new()
	sock.custom_minimum_size = Vector2(60, 60)
	sock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sock)
	return {"name": spell_name, "socket": sock}


func _label(t: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _refresh() -> void:
	for side: float in _panels:
		var spell := _caster.get_spell(side)
		var sock: Socket = _panels[side]["socket"]
		var name_l: Label = _panels[side]["name"]
		sock.filled = spell != null
		sock.color = spell.icon_color if spell else Color.WHITE
		name_l.text = spell.display_name if spell else "Empty"
		name_l.add_theme_color_override("font_color", Color(1, 1, 1, 0.95) if spell else Color(1, 1, 1, 0.4))
		sock.queue_redraw()
