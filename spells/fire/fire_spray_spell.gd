class_name FireSpraySpell
extends Spell
## Raise the palm and hold to pour out a jet of fire (a flamethrower).
## The same numbers drive the visible flames (GPU) and the gameplay heat
## parcels (CPU), so what you see is what burns.

@export_group("Jet")
## Speed the burning gas leaves the palm (m/s).
@export var speed := 13.0
## Spread of the jet (half-angle, degrees).
@export var cone_deg := 5.0
## Mixing with air slows the gas: dv/dt = -|v| v / drag_length (m).
@export var drag_length := 2.2
## Multiplier on hot-gas buoyancy (g (T - Ta) / T).
@export var buoyancy := 1.0
@export var turbulence := 3.0
## How long the newest flames stay attached to the moving hand (s).
@export var follow_time := 0.2

@export_group("Flame")
@export var flame_temp_k := 1750.0
## E-folding time of cooling by mixing with cold air (s).
@export var cool_time := 0.55
## Fraction of its life each puff keeps burning at full heat before cooling.
@export var burn_frac := 0.45
@export var life_min := 0.7
@export var life_max := 1.1

@export_group("Heat")
## Heat output of the whole jet (W).
@export var power_w := 320000.0
## Gameplay parcels emitted per second.
@export var parcel_rate := 45.0

@export_group("Backfire")
## (on_deflect BACKFIRE) A whirlwind that pulls in this much of the jet's
## heat (J) bursts into a fire whirl in its caster's hand: the full jet
## (320 kW) gets there in about a third of a second.
@export var backfire_after_j := 100000.0
## Heat of that burst (J) and its shove (N*s).
@export var backfire_blast_j := 700000.0
@export var backfire_push := 10.0


func create_cast() -> SpellCast:
	return FireSprayCast.new()
