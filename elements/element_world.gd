extends Node
## ElementWorld (autoload): the physical state that elements share.
##
## HEAT. Anything hot - flames, fireballs, burning objects - registers a heat
## source every physics tick with add_heat_source(); things that react to
## heat (Flammable now; ice, water, ... later) read heat_flux_at() during the
## next tick, so the order nodes run in never matters. A source radiates its
## power in all directions: flux = P / (4 pi d^2), with d clamped to the
## source radius (inside a flame the flux stops growing).
## Sudden releases (explosions) use deposit_heat(), which hands energy
## straight to every heat receiver in range.
##
## Heat receivers are nodes in group "heat_receiver" with
##   absorb_heat(energy_j: float, from_pos: Vector3)
##   heat_area() -> float            (m^2 that soaks up heat)
##   cool(kelvin: float)             (water / ice will call this via cool_sphere)

const AMBIENT_K := 293.0
const RECEIVER_GROUP := &"heat_receiver"

# Sources readable this tick (registered last tick) ...
var _pos := PackedVector3Array()
var _rad := PackedFloat32Array()
var _pow := PackedFloat32Array()
var _tag := PackedInt64Array()
# ... and the ones being registered this tick.
var _next_pos := PackedVector3Array()
var _next_rad := PackedFloat32Array()
var _next_pow := PackedFloat32Array()
var _next_tag := PackedInt64Array()


func _ready() -> void:
	# Swap buffers before any scene node runs its physics tick.
	process_physics_priority = -1000


func _physics_process(_delta: float) -> void:
	_pos = _next_pos
	_rad = _next_rad
	_pow = _next_pow
	_tag = _next_tag
	_next_pos = PackedVector3Array()
	_next_rad = PackedFloat32Array()
	_next_pow = PackedFloat32Array()
	_next_tag = PackedInt64Array()


## Registers heat for this physics tick (call every tick while hot).
## `tag` lets a receiver ignore its own heat (pass its instance id).
func add_heat_source(pos: Vector3, radius: float, power_w: float, tag := 0) -> void:
	if power_w <= 0.0:
		return
	_next_pos.append(pos)
	_next_rad.append(maxf(radius, 0.05))
	_next_pow.append(power_w)
	_next_tag.append(tag)


## Heat flux (W/m^2) arriving at `pos` from every registered source.
func heat_flux_at(pos: Vector3, ignore_tag := 0) -> float:
	var flux := 0.0
	for i in _pos.size():
		if ignore_tag != 0 and _tag[i] == ignore_tag:
			continue
		var d := maxf(pos.distance_to(_pos[i]), _rad[i])
		flux += _pow[i] / (4.0 * PI * d * d)
	return flux


## Instant heat release at `pos` (an explosion): each receiver in range gets
## the share of `energy_j` its area intercepts at its distance.
func deposit_heat(pos: Vector3, energy_j: float, max_range := 8.0) -> void:
	for node in get_tree().get_nodes_in_group(RECEIVER_GROUP):
		var r := node as Node3D
		if r == null or not r.has_method("absorb_heat"):
			continue
		var d := r.global_position.distance_to(pos)
		if d > max_range:
			continue
		d = maxf(d, 0.35)
		var area: float = r.heat_area() if r.has_method("heat_area") else 0.5
		r.absorb_heat(energy_j * area / (4.0 * PI * d * d), pos)


## Cools every heat receiver within `radius` (for water / ice spells).
func cool_sphere(pos: Vector3, radius: float, kelvin: float) -> void:
	for node in get_tree().get_nodes_in_group(RECEIVER_GROUP):
		var r := node as Node3D
		if r and r.has_method("cool") and r.global_position.distance_to(pos) <= radius:
			r.cool(kelvin)


func heat_source_count() -> int:
	return _pos.size()
