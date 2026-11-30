class_name SpellCaster
extends Caster
## Lets the player cast spells with their hands. Child of the Player.
##
## Each hand (1 = right on cast_right, -1 = left on cast_left) has its own
## selected spell: switch_spell_left / switch_spell_right (Q / E) cycle one
## hand, keys 1-5 / mouse wheel set both, the spell bar does either.
## Holding a cast button: the hand animates in the spell's HandStyle and a
## SpellCast runs until the button is released and its effects have finished.
## FLICK spells get on_flick() at every snap of the hand's flick.
## Later: mana / overheating checks go in _can_cast().
## toggle_enemies (T) switches enemy attacks on / off.
## A dead player (Health) can't cast.

signal spell_selected(side: float, index: int)

@export var spells: Array[Spell] = []
@export var hands_path := NodePath("../Head/Camera3D/Hands")
@export var camera_path := NodePath("../Head/Camera3D")
@export var aim_distance := 150.0
@export_flags_3d_physics var aim_mask := 1 | 4 | 8
## Only cast while the mouse is captured (so clicking the UI doesn't cast).
@export var needs_captured_mouse := true

var hands: Node3D
var camera: Camera3D

var _selected := {1.0: 0, -1.0: 0}
var _casts := {1.0: null, -1.0: null}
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
	for side in [1.0, -1.0]:
		_apply_hand_style(side)


# --- Selection ---------------------------------------------------------------

## Selects spells[index] for one hand (side 1 / -1) or both (0).
func select_spell(index: int, side := 0.0) -> void:
	if spells.is_empty():
		return
	index = posmod(index, spells.size())
	for s: float in [1.0, -1.0]:
		if side != 0.0 and side != s:
			continue
		if _selected[s] != index:
			_end_cast(s)
		_selected[s] = index
		_apply_hand_style(s)
		spell_selected.emit(s, index)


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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_enemies"):
		Enemy.active = not Enemy.active
		return
	for i in 5:
		if event.is_action_pressed("spell_%d" % (i + 1)) and i < spells.size():
			select_spell(i)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("switch_spell_right"):
		select_spell(_selected[1.0] + 1, 1.0)
	elif event.is_action_pressed("switch_spell_left"):
		select_spell(_selected[-1.0] + 1, -1.0)
	elif event.is_action_pressed("spell_next"):
		select_spell(_selected[1.0] + 1)
	elif event.is_action_pressed("spell_prev"):
		select_spell(_selected[1.0] - 1)


# --- Casting -------------------------------------------------------------------

func _process(delta: float) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or not needs_captured_mouse
	captured = captured and not (_health and _health.dead)
	for side: float in [1.0, -1.0]:
		var action := "cast_right" if side > 0.0 else "cast_left"
		var cast: SpellCast = _casts[side]
		if cast == null:
			if captured and Input.is_action_just_pressed(action) and _can_cast(side):
				_start_cast(side)
		elif not captured or not Input.is_action_pressed(action):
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


func _end_cast(side: float) -> void:
	var c: SpellCast = _casts[side]
	if c == null:
		return
	c.release()
	_ending.append(c)
	_casts[side] = null


func _on_hand_flicked(side: float) -> void:
	var c: SpellCast = _casts[side]
	if c:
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
