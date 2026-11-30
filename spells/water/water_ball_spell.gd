class_name WaterBallSpell
extends Spell
## Flick to throw a ball of water: heavy (it carries the mass of its water,
## so it shoves what it hits), falls on a true ballistic arc, and splashes -
## soaking everything nearby, putting out fires, quenching fireballs.

@export_group("Flight")
## Launch speed (m/s).
@export var speed := 17.0
## Radius of the water ball (m). Its mass is the water's: 4/3 pi r^3 * 1000 kg.
@export var radius := 0.1
## Water is heavy: full gravity (unlike a fireball, which its hot gas lifts).
@export var gravity_scale := 1.0
@export var max_flight_time := 6.0

@export_group("Splash")
## Reach of the splash's soaking (m).
@export var splash_radius := 1.8
## Speed of the splash drops thrown out of the surface (m/s).
@export var splash_speed := 4.0


func water_kg() -> float:
	return 4.0 / 3.0 * PI * radius * radius * radius * 1000.0


func create_cast() -> SpellCast:
	return WaterBallCast.new()
