class_name Caster
extends Node
## Anything that casts spells: the player (SpellCaster) or a hostile source
## (EnemyCaster on an Enemy). SpellCasts only talk to their caster
## through this API, so every spell works for every caster.

var _owned: Array[CollisionObject3D] = []


## The level, where spell effects live.
func world_root() -> Node:
	return get_tree().current_scene


## The world point the caster is aiming at.
func aim_point() -> Vector3:
	return Vector3.ZERO


## Where the caster "looks from" (the player's camera; an enemy's orb).
func view_transform() -> Transform3D:
	return hand_point(1.0, &"palm")


## Where the caster stands (their feet / base).
func body_position() -> Vector3:
	return view_transform().origin - Vector3(0, 1.6, 0)


## Where to aim to hit this caster (its chest).
func target_point() -> Vector3:
	return body_position() + Vector3(0, 1.25, 0)


## How fast the caster is moving (for leading a throw at it).
func body_velocity() -> Vector3:
	return Vector3.ZERO


func is_alive() -> bool:
	return true


## A point on the casting hand (side 1 right / -1 left):
## &"palm" (-Z out of the palm) or &"pinch" (fingertips).
func hand_point(_side: float, _kind: StringName) -> Transform3D:
	return Transform3D.IDENTITY


## 0..1: how far the casting hand is into its stance.
func hand_blend(_side: float) -> float:
	return 1.0


## 0..1: the flick's wind-up (peaks just before each snap).
func flick_wind(_side: float) -> float:
	return 0.0


## The casting hand shoves forward (throwing something off the palm).
func hand_throw(_side: float) -> void:
	pass


## Bodies this caster's spells must never hit (itself, its own shields).
func friendly_bodies() -> Array[CollisionObject3D]:
	return _owned.duplicate()


func friendly_rids() -> Array[RID]:
	var out: Array[RID] = []
	for b in friendly_bodies():
		if is_instance_valid(b):
			out.append(b.get_rid())
	return out


## Spells register bodies they create (shields) so the caster's own
## projectiles pass through them.
func add_friendly(body: CollisionObject3D) -> void:
	if not _owned.has(body):
		_owned.append(body)


func remove_friendly(body: CollisionObject3D) -> void:
	_owned.erase(body)


## Heat from this caster's spells carries this tag, so it never burns the
## caster itself (ElementWorld heat_ignore_tag).
func heat_tag() -> int:
	return get_instance_id()


## Render layer bits for this caster's particles. Water shields let
## particles on the friendly layer through (your own fire passes your shield).
func vfx_layer() -> int:
	return FireFx.LAYER_VFX
