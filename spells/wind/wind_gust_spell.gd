class_name WindGustSpell
extends Spell
## Raise the palm and hold: a jet of wind blows from it toward the crosshair.
## It pushes whatever is in it by the drag of the air (Wind / ElementWorld):
## small enemies are bowled over from far away, person-sized ones shoved
## when close, big ones barely budge; crates fly, light fireballs are
## blown off course. Enemies slammed into walls or the ground get hurt.

@export_group("Jet")
## Air speed at the palm (m/s). Force goes with its square.
@export var speed := 36.0
## The jet keeps its full speed this far (m), then slows as core / distance.
@export var core_length := 7.0
## Half-angle of the jet's width (degrees).
@export var spread_deg := 8.0
## The air stops pushing past this (m).
@export var reach := 18.0
## Width of the jet where it leaves the palm (m).
@export var nozzle_radius := 0.3
## Seconds to reach full strength / to die down.
@export var spin_up := 0.12
@export var spin_down := 0.18


func create_cast() -> SpellCast:
	return WindGustCast.new()
