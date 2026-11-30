class_name WindDeflectSpell
extends Spell
## Raise the palm and hold: a whirlwind spins in front of it. A hostile
## projectile (an enemy's fireball) that comes within reach is caught: it
## swerves in and circles your hand. Let go and the whirlwind throws
## everything it holds - straight back at whoever threw it if you are
## roughly facing them, otherwise where you aim - faster than it came.
## A thrown-back fireball is yours: it burns and blasts its old team.

@export_group("Catch")
## Projectiles closer than this to your eyes (m) are caught ...
@export var catch_radius := 3.5
## ... if they are within this angle of where you look (degrees).
@export var catch_angle_deg := 70.0
## Most projectiles the whirlwind holds at once.
@export var max_held := 3

@export_group("Whirl")
## Radius of the circle caught projectiles spin on (m).
@export var orbit_radius := 0.32
## How far in front of the palm the circle's centre is (m).
@export var orbit_offset := 0.3
## Turns per second.
@export var spin_rps := 2.0
## Seconds for a caught projectile to be pulled in onto the circle.
@export var pull_time := 0.14

@export_group("Throw")
## Thrown at this many times the speed it came in at ...
@export var throw_speed_mult := 1.4
## ... but at least this fast (m/s).
@export var min_throw_speed := 24.0
## It goes back to its thrower if they are within this angle of the crosshair.
@export var return_assist_deg := 25.0
@export var return_range := 60.0
## Seconds between throws when it holds several.
@export var throw_gap := 0.1


func create_cast() -> SpellCast:
	return WindDeflectCast.new()
