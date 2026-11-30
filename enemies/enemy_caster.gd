class_name EnemyCaster
extends Caster
## The Caster an Enemy casts through: its "hand" is the fire orb floating in
## front of it, it aims at the player, and it is hostile (its particles are
## on the normal vfx layer, so the player's water shield stops them).
## Enemies are one team: their spells pass through each other and their
## fire never hurts each other (they share one heat tag).

const TEAM_TAG := 0x0E7E3170

var enemy: Enemy


func aim_point() -> Vector3:
	return enemy.aim_target()


func view_transform() -> Transform3D:
	return enemy.muzzle_transform()


func body_position() -> Vector3:
	return enemy.global_position


func target_point() -> Vector3:
	return enemy.chest()


func body_velocity() -> Vector3:
	return enemy.velocity


func is_alive() -> bool:
	return is_instance_valid(enemy) and not enemy.dead


func hand_point(_side: float, _kind: StringName) -> Transform3D:
	return enemy.muzzle_transform()


func hand_blend(_side: float) -> float:
	return enemy.cast_blend


func flick_wind(_side: float) -> float:
	return enemy.charge


func friendly_bodies() -> Array[CollisionObject3D]:
	var out := super()
	for e in get_tree().get_nodes_in_group(&"enemy"):
		if e is CollisionObject3D:
			out.append(e)
	return out


func heat_tag() -> int:
	return TEAM_TAG
