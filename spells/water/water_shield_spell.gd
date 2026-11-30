class_name WaterShieldSpell
extends Spell
## Raise the palm and hold: a wall of water rises out of the ground in front
## of you, curved around you, covering you from feet to above your head.
## It quenches fireballs and fire spray that hit it (steam, no damage) and,
## like a water curtain, blocks the radiant heat of fire behind it. Your own
## spells pass through it. Let go and the water falls.

@export_group("Wall")
## Half its width / height (m): 1.15 x 1.2 = a 2.3 m wide, 2.4 m tall wall.
@export var half_width := 1.15
@export var half_height := 1.2
## Height of its centre above your feet (m).
@export var center_height := 1.15
## How far in front of you it stands (m).
@export var distance := 1.5
## Its sides curve around you: radius of that curve (m; bigger = flatter).
@export var curve_radius := 2.2
## Seconds to rise.
@export var grow_time := 0.3
## How quickly it follows your facing (1/s): lower = more lag, watery.
@export var follow_rate := 16.0


func create_cast() -> SpellCast:
	return WaterShieldCast.new()
