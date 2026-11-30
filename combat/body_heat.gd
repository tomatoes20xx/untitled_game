class_name BodyHeat
extends Node3D
## Fire on a living body (the player, an enemy): a heat receiver at chest
## height that turns the heat reaching it into a burn feeling (`burn`, for
## screen / body effects) and damage to the body's Health.
##
## Heat arrives three ways (see ElementWorld): radiant flux from everything
## hot around it (only what is above `comfort_flux` hurts - a burning crate
## nearby is warm, standing in flames is not), instant blasts (a fireball
## bursting: deposit_heat) and direct flame contact (fire spray parcels).
## The body's own spells never count (their heat carries its caster's heat
## tag), and heat whose path crosses a water shield never arrives.
##
## Damage from one heat event: max_hit * (1 - exp(-E / hit_energy)), so a
## blast right on the body does about max_hit and one a few metres away a
## few HP; small, continuous heat (flames, radiant flux) does
## max_hit / hit_energy HP per joule.

## m^2 of the body that soaks up heat.
@export var area := 0.7
## Heat absorbed (J) that makes a full-strength burn feeling.
@export var pain_energy := 30000.0
## How fast the burn feeling fades (fraction per second).
@export var recover := 1.4
## Radiant flux (W/m^2) the body shrugs off.
@export var comfort_flux := 6000.0
## Most damage one heat event (a blast) can do.
@export var max_hit := 40.0
## Heat (J) of an event that does ~63 % of max_hit.
@export var hit_energy := 60000.0

## 0.. how burnt the body is right now (1 = strong).
var burn := 0.0
var health: Health
var _tag := 0
var _pending := 0.0     # damage too small to hand over yet (flame ticks)


func _ready() -> void:
	add_to_group(ElementWorld.RECEIVER_GROUP)
	health = Health.of(get_parent())
	for c in get_parent().get_children():
		if c is Caster:
			_tag = (c as Caster).heat_tag()
			break


func heat_ignore_tag() -> int:
	return _tag


func heat_area() -> float:
	return area


func absorb_heat(energy_j: float, from := Vector3.ZERO) -> void:
	if energy_j <= 0.0:
		return
	burn = minf(burn + energy_j / pain_energy, 1.6)
	_hurt(max_hit * (1.0 - exp(-energy_j / hit_energy)), from)


func soak(kg: float) -> bool:
	burn = maxf(burn - kg * 2.0, 0.0)
	return false


func cool(kelvin: float) -> void:
	burn = maxf(burn - kelvin / 300.0, 0.0)


func _physics_process(delta: float) -> void:
	var flux := ElementWorld.heat_flux_at(global_position, _tag)
	var felt := maxf(flux - comfort_flux, 0.0) * area * delta
	if felt > 0.0:
		burn = minf(burn + felt / pain_energy, 1.6)
		_hurt(felt * max_hit / hit_energy, global_position)
	burn = maxf(burn - burn * recover * delta - 0.02 * delta, 0.0)


## Small amounts (one tick of flames) add up and go to Health once they
## make a whole HP, so a body in flames isn't flooded with tiny hits.
func _hurt(amount: float, from: Vector3) -> void:
	if health == null or amount <= 0.0:
		return
	_pending += amount
	if _pending >= 1.0:
		health.damage(_pending, &"fire", from)
		_pending = 0.0
