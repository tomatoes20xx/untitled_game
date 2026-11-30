class_name SpellCaster
extends Caster
## Lets the player cast spells with their hands. Child of the Player.
##
## Each hand (1 = right on cast_right, -1 = left on cast_left) has its own
## selected spell. Switching, per hand:
## - Hand keys switch_spell_left / switch_spell_right (Q / E):
##   tap = swap that hand back to its previous spell (next spell if it has
##   none yet); hold = that hand's spell wheel (time slows, move the mouse
##   toward a spell, release the key to take it, release in the middle to
##   keep the current one); hand key + number = that spell into that hand.
## - Number keys 1-9 (spell_N) alone ARM a spell: the next cast click puts it
##   in that hand and casts it (LMB = left, RMB = right). Same number again
##   or arm_timeout seconds cancels it.
## The HUD (ui/hand_hud.gd + ui/spell_wheel.gd) only draws this state.
## Holding a cast button: the hand animates in the spell's HandStyle and a
## SpellCast runs until the button is released and its effects have finished.
## FLICK spells get on_flick() at every snap of the hand's flick. A click
## always throws: a FLICK cast keeps going after a quick release until it
## has snapped once since the last click.
## Later: mana / overheating checks go in _can_cast().
## toggle_enemies (T) switches enemy attacks on / off.
## A dead player (Health) can't cast or switch.

signal spell_selected(side: float, index: int)
## A spell was armed (index) or the armed spell was used / cancelled (-1).
signal armed_changed(index: int)
## A hand's spell wheel opened (side) or closed (0).
signal wheel_changed(side: float)

@export var spells: Array[Spell] = []
@export var start_spell_left := 0
@export var start_spell_right := 3
@export var hands_path := NodePath("../Head/Camera3D/Hands")
@export var camera_path := NodePath("../Head/Camera3D")
@export var aim_distance := 150.0
@export_flags_3d_physics var aim_mask := 1 | 4 | 8
## Only cast while the mouse is captured (so clicking the UI doesn't cast).
@export var needs_captured_mouse := true
@export_group("Switching")
## Holding a hand key this long (real seconds) opens its wheel; shorter = tap.
@export var wheel_hold_time := 0.18
## Game speed while a wheel is open (1 = no slow motion).
@export_range(0.05, 1.0) var wheel_time_scale := 0.3
## Mouse travel (px) before the wheel picks a direction / how far it reaches.
@export var wheel_deadzone := 18.0
@export var wheel_reach := 60.0
## Real seconds an armed spell waits for a cast click.
@export var arm_timeout := 2.0

var hands: Node3D
var camera: Camera3D

## Open wheel's hand (1 / -1), 0 = closed. wheel_cursor = mouse travel since
## it opened; wheel_hover = spell index it points at, -1 = middle (no change).
var wheel_side := 0.0
var wheel_cursor := Vector2.ZERO
var wheel_hover := -1
## Armed spell index (-1 = none) and when it runs out (Time msec).
var armed := -1
var _armed_until := 0

var _selected := {1.0: 0, -1.0: 0}
var _previous := {1.0: -1, -1.0: -1}
var _key_side := 0.0      # hand key being held (1 / -1), 0 = none
var _key_ms := 0          # when it went down
var _key_used := false    # chord / wheel already used this press
var _saved_time_scale := 1.0
var _casts := {1.0: null, -1.0: null}
## A hand's FLICK cast hasn't thrown since its last click: it can't be
## released yet, so a click is never cancelled.
var _must_throw := {1.0: false, -1.0: false}
var _ending: Array[SpellCast] = []
var _player: CollisionObject3D
var _health: Health


func _ready() -> void:
	add_to_group(&"spell_caster")
	hands = get_node(hands_path) as Node3D
	camera = get_node(camera_path) as Camera3D
	_player = get_parent() as CollisionObject3D
	_player.add_to_group(&"player")
	_health = Health.of(_player)
	hands.external_input = true
	hands.flicked.connect(_on_hand_flicked)
	if not spells.is_empty():
		_selected[-1.0] = posmod(start_spell_left, spells.size())
		_selected[1.0] = posmod(start_spell_right, spells.size())
	for side in [1.0, -1.0]:
		_apply_hand_style(side)


func _exit_tree() -> void:
	if wheel_side != 0.0:
		Engine.time_scale = _saved_time_scale


# --- Selection ---------------------------------------------------------------

## Selects spells[index] for one hand (side 1 / -1) or both (0). The spell
## it replaces becomes that hand's previous spell (what a tap swaps back to).
func select_spell(index: int, side := 0.0) -> void:
	if spells.is_empty():
		return
	index = posmod(index, spells.size())
	for s: float in [1.0, -1.0]:
		if side != 0.0 and side != s:
			continue
		if _selected[s] != index:
			_end_cast(s)
			_previous[s] = _selected[s]
		_selected[s] = index
		_apply_hand_style(s)
		spell_selected.emit(s, index)


## Tap of a hand key: back to that hand's previous spell, or the next one in
## the list if it hasn't had another yet.
func swap_previous(side: float) -> void:
	var prev: int = _previous[side]
	select_spell(prev if prev >= 0 else _selected[side] + 1, side)


## The spell a tap of that hand's key would switch to (-1 = none).
func get_previous_index(side: float) -> int:
	if spells.size() < 2:
		return -1
	var prev: int = _previous[side]
	return prev if prev >= 0 else posmod(_selected[side] + 1, spells.size())


## Arms spells[index] for the next cast click; arming it again cancels it.
func arm_spell(index: int) -> void:
	if index < 0 or index >= spells.size() or index == armed:
		_set_armed(-1)
	else:
		_set_armed(index)


## Seconds the armed spell has left (0 when none).
func armed_time_left() -> float:
	return maxf(_armed_until - Time.get_ticks_msec(), 0.0) / 1000.0 if armed >= 0 else 0.0


func _set_armed(index: int) -> void:
	if index >= 0:
		_armed_until = Time.get_ticks_msec() + int(arm_timeout * 1000.0)
	if armed == index:
		return
	armed = index
	armed_changed.emit(index)


## Angle (radians, screen space: 0 = right, -PI/2 = up) of spells[index] on the
## wheel. Spells sit in list order, so an element's spells are neighbours,
## and the first two straddle the top.
func wheel_angle(index: int) -> float:
	var step := TAU / maxf(spells.size(), 1.0)
	return -PI * 0.5 + step * (index - 0.5)


func get_spell(side: float) -> Spell:
	if spells.is_empty():
		return null
	return spells[_selected[side]]


func get_selected_index(side: float) -> int:
	return _selected[side]


## True while that hand's cast button is held and its spell is running.
func is_casting(side: float) -> bool:
	return _casts[side] != null


func _apply_hand_style(side: float) -> void:
	var s := get_spell(side)
	if s:
		hands.set_cast_style(int(s.hand_style), side)


## While a wheel is open the mouse steers it instead of the view.
func _input(event: InputEvent) -> void:
	if wheel_side == 0.0:
		return
	var motion := event as InputEventMouseMotion
	if motion:
		# Unscaled mouse travel, so the wheel feels the same in any window size.
		wheel_cursor += motion.screen_relative
		if wheel_cursor.length() > wheel_reach:
			wheel_cursor = wheel_cursor.normalized() * wheel_reach
		wheel_hover = _wheel_pick(wheel_cursor)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("release_mouse"):
		_close_wheel(false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_enemies"):
		Enemy.active = not Enemy.active
		return
	if not is_alive():
		return
	for i in mini(spells.size(), 9):
		var key := "spell_%d" % (i + 1)
		if InputMap.has_action(key) and event.is_action_pressed(key):
			_on_number(i)
			get_viewport().set_input_as_handled()
			return
	for side: float in [1.0, -1.0]:
		var action := _hand_key(side)
		if event.is_action_pressed(action):
			if _key_side == 0.0:
				_key_side = side
				_key_ms = Time.get_ticks_msec()
				_key_used = false
			get_viewport().set_input_as_handled()
		elif event.is_action_released(action):
			_hand_key_up(side)
			get_viewport().set_input_as_handled()


func _hand_key(side: float) -> String:
	return "switch_spell_right" if side > 0.0 else "switch_spell_left"


## Number key: with a hand key held it goes straight into that hand (closing
## its wheel), otherwise it arms the spell for the next cast click.
func _on_number(index: int) -> void:
	if _key_side != 0.0:
		_key_used = true
		_close_wheel(false)
		select_spell(index, _key_side)
		_set_armed(-1)
	else:
		arm_spell(index)


func _hand_key_up(side: float) -> void:
	if _key_side != side:
		return
	_key_side = 0.0
	if wheel_side == side:
		_close_wheel(true)
	elif not _key_used and Time.get_ticks_msec() - _key_ms < int(wheel_hold_time * 1000.0):
		swap_previous(side)


## Called every frame: a hand key held long enough opens its wheel; a key
## released while the window had no focus counts as released.
func _update_hand_key(can_act: bool) -> void:
	if _key_side == 0.0:
		return
	if not Input.is_action_pressed(_hand_key(_key_side)):
		_hand_key_up(_key_side)
	elif not can_act:
		_close_wheel(false)   # (opening it already used up this press)
	elif wheel_side == 0.0 and not _key_used \
			and Time.get_ticks_msec() - _key_ms >= int(wheel_hold_time * 1000.0):
		_open_wheel(_key_side)


func _open_wheel(side: float) -> void:
	wheel_side = side
	wheel_cursor = Vector2.ZERO
	wheel_hover = -1
	_key_used = true
	_saved_time_scale = Engine.time_scale
	Engine.time_scale = wheel_time_scale
	wheel_changed.emit(side)


## commit: put the spell the wheel points at into its hand.
func _close_wheel(commit: bool) -> void:
	if wheel_side == 0.0:
		return
	var side := wheel_side
	wheel_side = 0.0
	Engine.time_scale = _saved_time_scale
	if commit and wheel_hover >= 0:
		select_spell(wheel_hover, side)
	wheel_hover = -1
	wheel_changed.emit(0.0)


## The spell index the wheel cursor points at (-1 inside the dead zone).
func _wheel_pick(cursor: Vector2) -> int:
	if spells.is_empty() or cursor.length() < wheel_deadzone:
		return -1
	var step := TAU / spells.size()
	return posmod(roundi((cursor.angle() - wheel_angle(0)) / step), spells.size())


# --- Casting -------------------------------------------------------------------

func _process(delta: float) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or not needs_captured_mouse
	captured = captured and not (_health and _health.dead)
	_update_hand_key(captured)
	if armed >= 0 and (not is_alive() or Time.get_ticks_msec() >= _armed_until):
		_set_armed(-1)
	# Hands holding a ledge can't cast (switching spells still works).
	var free_hands: bool = captured and not (_player.has_method(&"hands_busy") and _player.call(&"hands_busy"))
	for side: float in [1.0, -1.0]:
		var action := "cast_right" if side > 0.0 else "cast_left"
		var cast: SpellCast = _casts[side]
		if cast == null:
			if free_hands and Input.is_action_just_pressed(action):
				# An armed spell goes into the hand that clicks.
				if armed >= 0:
					select_spell(armed, side)
					_set_armed(-1)
				if _can_cast(side):
					_start_cast(side)
		elif not free_hands:
			_end_cast(side)
		elif not Input.is_action_pressed(action) and not _must_throw[side]:
			_end_cast(side)
		hands.set_casting(side, _casts[side] != null)
		if _casts[side] != null:
			(_casts[side] as SpellCast).cast_process(delta)
	for c in _ending.duplicate():
		c.cast_process(delta)
		if c.is_finished():
			_ending.erase(c)
			c.queue_free()


## Hook for mana / overheating later.
func _can_cast(side: float) -> bool:
	return get_spell(side) != null


func _start_cast(side: float) -> void:
	var s := get_spell(side)
	var c := s.create_cast()
	c.spell = s
	c.caster = self
	c.side = side
	c.name = "%s_%s" % [s.id, "R" if side > 0.0 else "L"]
	world_root().add_child(c)
	c.begin()
	_casts[side] = c
	_must_throw[side] = s.hand_style == Spell.HandStyle.FLICK


func _end_cast(side: float) -> void:
	var c: SpellCast = _casts[side]
	_must_throw[side] = false
	if c == null:
		return
	c.release()
	_ending.append(c)
	_casts[side] = null


func _on_hand_flicked(side: float) -> void:
	var c: SpellCast = _casts[side]
	if c:
		_must_throw[side] = false
		c.on_flick()


# --- Caster API (see caster.gd) ----------------------------------------------------

## The world point under the crosshair (or far along the view if nothing is hit).
func aim_point() -> Vector3:
	var from := camera.global_position
	var dir := -camera.global_basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * aim_distance, aim_mask)
	q.exclude = friendly_rids()
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position if hit else from + dir * aim_distance


func view_transform() -> Transform3D:
	return camera.global_transform


func body_position() -> Vector3:
	return _player.global_position if _player else super()


func target_point() -> Vector3:
	return camera.global_position - Vector3(0, 0.35, 0)


func body_velocity() -> Vector3:
	return (_player as CharacterBody3D).velocity if _player is CharacterBody3D else Vector3.ZERO


func is_alive() -> bool:
	return not (_health and _health.dead)


func hand_throw(side: float) -> void:
	hands.push_kick(side)


## A point on a hand: &"palm" (-Z = out of the palm) or &"pinch" (fingertips).
func hand_point(side: float, kind: StringName) -> Transform3D:
	return hands.get_hand_point(side, kind)


## How far the hand has moved into its casting stance (0..1).
func hand_blend(side: float) -> float:
	return hands.get_cast_blend(side)


## The flicking hand's wind-up (0..1, peaks just before each snap).
func flick_wind(side: float) -> float:
	return hands.get_flick_wind(side)


func friendly_bodies() -> Array[CollisionObject3D]:
	var out := super()
	if _player:
		out.append(_player)
	return out


## The player's own spell particles go on the friendly layer, so the
## player's own water shield lets their own fire through.
func vfx_layer() -> int:
	return FireFx.LAYER_FRIENDLY_VFX
