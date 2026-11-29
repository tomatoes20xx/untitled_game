class_name FireballSpell
extends Spell
## Flick to throw a medium ball of fire that bursts on impact.

@export_group("Flight")
## Launch speed (m/s).
@export var speed := 22.0
## Fraction of gravity it feels (its hot gas gives it some lift).
@export var gravity_scale := 0.3
## Radius of the burning core (m).
@export var radius := 0.15
## Explodes in mid-air after this long (s).
@export var max_flight_time := 5.0

@export_group("Impact")
## Heat released on impact (J) - enough to ignite wood it hits directly.
@export var blast_energy_j := 900000.0
## Impulse given to props at the centre of the blast (N*s).
@export var blast_impulse := 14.0
@export var blast_radius := 3.5
## Seconds the burning patch it leaves keeps going.
@export var patch_time := 3.0


func create_cast() -> SpellCast:
	return FireballCast.new()
