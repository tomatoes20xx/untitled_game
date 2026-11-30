class_name Projectile
extends RigidBody3D
## Base of the spell bodies that fly through the air (Fireball, WaterBall):
## who threw it, and the hooks wind uses on it.
##  - Wind pushes it like any other body (ElementWorld air jets: drag on its
##    cross-section; a light fireball is blown about, a heavy water ball
##    hardly notices).
##  - A whirlwind (the Deflect spell) can catch it: catch() takes it out of
##    the physics world and hands it to the catcher (claim) - from then on its
##    heat, blast and knockback count as theirs, it passes through them and
##    hits its old team - and the whirlwind moves it around the hand until it
##    throws it (throw()).

const LAYER := 16                     # spells
const MASK := 1 | 2 | 4 | 8 | 16      # world, player, enemies, props, spells

## Who threw it (may be freed: an enemy that died after throwing).
var caster: Caster
## Heat tag of whoever threw it (kept: the caster may die). Its heat and
## blast never burn them.
var heat_tag := 0
## True while a whirlwind holds it (frozen, out of the physics world).
var caught := false
var _done := false
var _age := 0.0


## Still flying (has not burst / splashed yet).
func is_live() -> bool:
	return not _done and is_inside_tree()


## True if `c` threw it (its own spells never catch or block it).
func thrown_by(c: Caster) -> bool:
	return c != null and heat_tag == c.heat_tag()


## Makes `c` its thrower: passes through c's own bodies and shields, no
## longer through the old thrower's.
func claim(c: Caster) -> void:
	for b in get_collision_exceptions():
		if is_instance_valid(b):
			remove_collision_exception_with(b)
	caster = c
	heat_tag = c.heat_tag()
	for f in c.friendly_bodies():
		if is_instance_valid(f):
			add_collision_exception_with(f)
	_on_claimed()


## A whirlwind of `c` takes it: it stops being a physics body (the whirlwind
## moves it) and is c's from now on.
func catch(c: Caster) -> void:
	caught = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze = true
	collision_layer = 0
	collision_mask = 0
	claim(c)


## Lets it fly again from where it is, at `velocity`, with a fresh flight time.
func throw(velocity: Vector3) -> void:
	caught = false
	_age = 0.0
	freeze = false
	collision_layer = LAYER
	collision_mask = MASK
	linear_velocity = velocity


## The spell that made it (its on_deflect etc.). Subclasses return theirs.
func attack_spell() -> Spell:
	return null


## Bursts where it is, right now (a whirlwind it backfires in). Its blast
## still counts as its thrower's, so it hurts whoever is next to it.
## Subclasses: burst / splash.
func detonate() -> void:
	_done = true
	queue_free()


## Subclasses: put their visuals on the new thrower's vfx layer etc.
func _on_claimed() -> void:
	pass
