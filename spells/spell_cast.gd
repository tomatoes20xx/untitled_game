class_name SpellCast
extends Node3D
## One cast of a spell by one hand: created when the cast button goes down,
## told when it is released, and freed by its caster once
## is_finished() (so its effects can fade out on their own). Lives in the
## level (world space), not on the player.
##
## Override: begin(), _cast_update(delta), on_flick(), is_finished().
## Talk to the caster only through the Caster API (caster.gd), so the spell
## works for the player and for hostile casters (enemies) alike.

var spell: Spell
var caster: Caster
## 1 = right hand, -1 = left hand.
var side := 1.0
## True while the cast button is held.
var held := true
## Seconds since the cast began / since it was released.
var time := 0.0
var released_time := 0.0


## Called once, right after the cast is added to the level.
func begin() -> void:
	pass


## Called by the caster every frame until the cast is freed.
func cast_process(delta: float) -> void:
	time += delta
	if not held:
		released_time += delta
	_cast_update(delta)


func _cast_update(_delta: float) -> void:
	pass


## FLICK spells: called at the snap of every flick of the casting hand.
func on_flick() -> void:
	pass


func release() -> void:
	held = false


## True once everything this cast made has finished (it is then freed).
func is_finished() -> bool:
	return not held
