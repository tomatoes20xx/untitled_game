extends CanvasLayer
## Hand HUD: one panel per hand (left hand bottom-left, right hand
## bottom-right) and a crosshair. Each panel names the hand and the spell it
## holds, with a socket on its right side showing that spell (empty socket =
## no spell). The socket ring lights up while that hand is casting.
## Q / E switch the left / right hand's spell; clicking a panel cycles it too
## (left click = next, right click = previous).
## Also: the player's health bar (bottom centre), a burn flash at the screen
## edges when fire gets to the player (PlayerHeat), a red flash when they
## get hurt (pulsing while health is low), a status line (enemies left,
## whether they attack - T, restart - R) and the end-of-round messages.

const MARGIN := 24.0
const PANEL_SIZE := Vector2(250, 76)
const HP_WIDTH := 340.0

var _caster: SpellCaster
var _panels := {}   # side -> {name: Label, socket: Socket}
var _burn: ColorRect
var _burn_mat: ShaderMaterial
var _status: Label
var _heat: PlayerHeat
var _hurt_mat: ShaderMaterial
var _hurt := 0.0
var _hp_bar: HealthBar
var _hp_text: Label
var _player_hp: Health
var _arena: Arena
var _center: Label
var _center_sub: Label

const BURN_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p * vec2(1.0, 0.85));
	float edge = smoothstep(0.45, 1.3, r);
	float flick = 0.85 + 0.15 * sin(TIME * 23.0 + p.x * 5.0 + p.y * 3.0);
	vec3 col = mix(vec3(1.0, 0.62, 0.15), vec3(0.75, 0.1, 0.02), smoothstep(0.7, 1.3, r));
	COLOR = vec4(col, clamp(edge * amount * flick, 0.0, 0.85));
}
"""

const HURT_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform float low = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p * vec2(1.0, 0.8));
	float edge = smoothstep(0.5, 1.35, r);
	float a = clamp(amount + low * (0.3 + 0.2 * sin(TIME * 5.0)), 0.0, 1.0);
	COLOR = vec4(0.55, 0.02, 0.02, edge * a * 0.8);
}
"""


## The player's health bar: HP left in red, HP just lost as a pale strip
## that drains after it.
class HealthBar extends Control:
	var fill := 1.0
	var lag := 1.0

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(int(size.y * 0.5))
		sb.bg_color = Color(0, 0, 0, 0.55)
		draw_style_box(sb, r.grow(2.0))
		sb.bg_color = Color(0.16, 0.13, 0.13, 0.9)
		draw_style_box(sb, r)
		if lag > fill:
			sb.bg_color = Color(1.0, 0.85, 0.62, 0.9)
			draw_style_box(sb, Rect2(r.position, Vector2(maxf(size.x * lag, size.y), size.y)))
		if fill > 0.0:
			sb.bg_color = Color(0.86, 0.17, 0.12).lerp(Color(1.0, 0.3, 0.15), 0.5 - 0.5 * fill)
			draw_style_box(sb, Rect2(r.position, Vector2(maxf(size.x * fill, size.y), size.y)))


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
	_build_burn(root)
	_build_hurt(root)
	_build_crosshair(root)
	_build_status(root)
	_build_health(root)
	_build_center(root)
	_caster = get_tree().get_first_node_in_group(&"spell_caster") as SpellCaster
	if _caster == null:
		push_warning("HandHUD: no SpellCaster in the scene")
		return
	_panels[-1.0] = _build_panel(root, -1.0)
	_panels[1.0] = _build_panel(root, 1.0)
	_caster.spell_selected.connect(func(_side: float, _index: int) -> void: _refresh())
	_refresh()


func _process(delta: float) -> void:
	if _heat == null or not is_instance_valid(_heat):
		_heat = get_tree().get_first_node_in_group(&"player_heat") as PlayerHeat
	_burn_mat.set_shader_parameter(&"amount", clampf(_heat.burn, 0.0, 1.2) if _heat else 0.0)
	_update_health(delta)
	_update_round()
	if _caster == null:
		return
	for side: float in _panels:
		var sock: Socket = _panels[side]["socket"]
		var casting := _caster.is_casting(side)
		if sock.casting != casting:
			sock.casting = casting
			sock.queue_redraw()


func _build_burn(root: Control) -> void:
	_burn = ColorRect.new()
	_burn.set_anchors_preset(Control.PRESET_FULL_RECT)
	_burn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = BURN_SHADER
	_burn_mat = ShaderMaterial.new()
	_burn_mat.shader = sh
	_burn.material = _burn_mat
	root.add_child(_burn)


func _build_hurt(root: Control) -> void:
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = HURT_SHADER
	_hurt_mat = ShaderMaterial.new()
	_hurt_mat.shader = sh
	rect.material = _hurt_mat
	root.add_child(rect)


func _build_health(root: Control) -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	box.offset_left = -HP_WIDTH * 0.5
	box.offset_right = HP_WIDTH * 0.5
	box.offset_bottom = -MARGIN - 10.0
	box.offset_top = box.offset_bottom - 34.0
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var cap := _label("HEALTH", 11, Color(1, 1, 1, 0.5))
	cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(cap)
	_hp_text = _label("100", 14, Color(1, 1, 1, 0.92))
	row.add_child(_hp_text)
	_hp_bar = HealthBar.new()
	_hp_bar.custom_minimum_size = Vector2(HP_WIDTH, 12)
	_hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_hp_bar)


func _build_center(root: Control) -> void:
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.offset_top = -120.0
	box.offset_bottom = -40.0
	box.offset_left = -300.0
	box.offset_right = 300.0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	_center = _label("", 40, Color(1, 1, 1))
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_center)
	_center_sub = _label("", 15, Color(1, 1, 1, 0.75))
	_center_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_center_sub)


func _update_health(delta: float) -> void:
	if _player_hp == null or not is_instance_valid(_player_hp):
		_player_hp = Health.of(get_tree().get_first_node_in_group(&"player"))
		if _player_hp:
			_player_hp.damaged.connect(func(amount: float, _k: StringName, _f: Vector3) -> void:
				_hurt = minf(_hurt + amount / 20.0, 1.0))
	_hurt = move_toward(_hurt, 0.0, delta * 1.6)
	var f := _player_hp.fraction() if _player_hp else 1.0
	var low := clampf((0.3 - f) / 0.3, 0.0, 1.0) if _player_hp and not _player_hp.dead else 0.0
	_hurt_mat.set_shader_parameter(&"amount", _hurt)
	_hurt_mat.set_shader_parameter(&"low", low)
	_hp_bar.lag = move_toward(_hp_bar.lag, f, delta * 0.5) if _hp_bar.lag > f else f
	_hp_bar.fill = f
	_hp_bar.queue_redraw()
	_hp_text.text = "%d" % ceili(_player_hp.hp) if _player_hp else ""


func _update_round() -> void:
	if _arena == null or not is_instance_valid(_arena):
		_arena = get_tree().get_first_node_in_group(&"arena") as Arena
	var attacks := "Enemy attacks: %s  [T]" % ("ON" if Enemy.active else "OFF")
	if _arena == null:
		_status.text = attacks
		return
	_status.text = "Enemies: %d / %d     %s     Restart  [R]" % [_arena.alive(), _arena.total, attacks]
	if _arena.player_dead():
		_center.text = "YOU DIED"
		_center.add_theme_color_override("font_color", Color(0.95, 0.22, 0.15))
		_center_sub.text = "Restarting in %d..." % ceili(_arena.restart_in())
	elif _arena.won():
		_center.text = "ALL ENEMIES DOWN"
		_center.add_theme_color_override("font_color", Color(1.0, 0.85, 0.55))
		_center_sub.text = "Press R to restart"
	else:
		_center.text = ""
		_center_sub.text = ""


func _build_status(root: Control) -> void:
	_status = _label("", 12, Color(1, 1, 1, 0.5))
	_status.position = Vector2(MARGIN, MARGIN * 0.6)
	root.add_child(_status)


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
