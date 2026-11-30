extends Node
## ElementWorld (autoload): the physical state that elements share.
##
## HEAT. Anything hot - flames, fireballs, burning objects - registers a heat
## source every physics tick with add_heat_source(); things that react to
## heat (Flammable, the player, ...) read heat_flux_at() during the next tick,
## so the order nodes run in never matters. A source radiates its power in
## all directions: flux = P / (4 pi d^2), with d clamped to the source radius.
## Sudden releases (explosions) use deposit_heat().
## Sources carry a tag (the caster's heat_tag) so a caster's own fire never
## burns the caster: receivers return it from heat_ignore_tag().
##
## WATER. soak_sphere() pours water over the receivers near a point (they
## cool, their fires go out, they get wet). Water shields register as heat
## shields every tick - discs or rectangular panels (a curved water wall is a
## row of panels): a sheet of water absorbs infrared strongly (that is what
## firefighters' water curtains do), so heat whose straight path crosses one
## does not get through.
##
## AIR. Wind spells register air jets every tick (add_air_jet(), built by
## Wind.jet()). At the start of the next tick every body inside a jet is
## pushed by the drag of the air (Wind.force: the sum of the jets at its
## centre, on its frontal area from its collision shapes): RigidBodies get a
## force, other bodies get apply_wind(force, knocks_down) if they have it
## (Enemy, player: they stand their ground until the force beats their
## grip). A jet doesn't reach a body behind a wall or a prop (a straight line
## from the nozzle to the body's centre), nor behind a water shield if the
## jet's shield_blocks. air_velocity_at() tells anything else how the air
## moves.
##
## Heat receivers are nodes in group "heat_receiver" with
##   absorb_heat(energy_j: float, from_pos: Vector3)
##   heat_area() -> float            (m^2 that soaks up heat)
## and optionally
##   heat_ignore_tag() -> int        (heat with this tag is ignored)
##   soak(water_kg: float) -> bool   (true if it put out a fire)
##   cool(kelvin: float)

const AMBIENT_K := 293.0
const RECEIVER_GROUP := &"heat_receiver"
## Heat water takes when it warms from ambient to 100 C and boils away (J/kg).
const WATER_QUENCH_J_PER_KG := 4186.0 * 80.0 + 2.26e6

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
# Heat shields (water curtains): centre, normal, radius.
# Heat shields: centre, normal, "up" axis, half extents (x = across,
# y = up; a disc has both = radius and round = true).
var _sh_c := PackedVector3Array()
var _sh_n := PackedVector3Array()
var _sh_u := PackedVector3Array()
var _sh_e := PackedVector2Array()
var _sh_round: Array[bool] = []
var _sh_node: Array[Node] = []
var _next_sh_c := PackedVector3Array()
var _next_sh_n := PackedVector3Array()
var _next_sh_u := PackedVector3Array()
var _next_sh_e := PackedVector2Array()
var _next_sh_round: Array[bool] = []
var _next_sh_node: Array[Node] = []
# Air jets (Wind.jet dictionaries): readable this tick / being registered.
var _jets: Array[Dictionary] = []
var _next_jets: Array[Dictionary] = []
## Bodies wind can push: player, enemies, props, spells (projectiles).
const WIND_MASK := 2 | 4 | 8 | 16
## What stops wind: the level and props.
const WIND_BLOCK_MASK := 1 | 8


func _ready() -> void:
	# Swap buffers before any scene node runs its physics tick.
	process_physics_priority = -1000


func _physics_process(_delta: float) -> void:
	_swap()
	if not _jets.is_empty():
		_blow()


func _swap() -> void:
	_pos = _next_pos
	_rad = _next_rad
	_pow = _next_pow
	_tag = _next_tag
	_next_pos = PackedVector3Array()
	_next_rad = PackedFloat32Array()
	_next_pow = PackedFloat32Array()
	_next_tag = PackedInt64Array()
	_sh_c = _next_sh_c
	_sh_n = _next_sh_n
	_sh_u = _next_sh_u
	_sh_e = _next_sh_e
	_sh_round = _next_sh_round
	_sh_node = _next_sh_node
	_next_sh_c = PackedVector3Array()
	_next_sh_n = PackedVector3Array()
	_next_sh_u = PackedVector3Array()
	_next_sh_e = PackedVector2Array()
	_next_sh_round = []
	_next_sh_node = []
	_jets = _next_jets
	_next_jets = []


## Forgets every heat source and shield (the level is being reloaded).
func reset() -> void:
	for i in 2:
		_swap()


## Registers heat for this physics tick (call every tick while hot).
## `tag` = the heat_tag of whoever made it (or the receiver's own id).
func add_heat_source(pos: Vector3, radius: float, power_w: float, tag := 0) -> void:
	if power_w <= 0.0:
		return
	_next_pos.append(pos)
	_next_rad.append(maxf(radius, 0.05))
	_next_pow.append(power_w)
	_next_tag.append(tag)


## Registers a water curtain disc that blocks heat this physics tick.
## `node` is told when hot gas is quenched next to it (water_shield_near).
func add_heat_shield(center: Vector3, normal: Vector3, radius: float, node: Node = null) -> void:
	if radius <= 0.01:
		return
	var n := normal.normalized()
	_add_shield(center, n, _any_perpendicular(n), Vector2(radius, radius), true, node)


## Registers a rectangular water panel (half_extents.x across, .y along `up`).
func add_heat_panel(center: Vector3, normal: Vector3, up: Vector3, half_extents: Vector2, node: Node = null) -> void:
	if half_extents.x <= 0.01 or half_extents.y <= 0.01:
		return
	var n := normal.normalized()
	var u := (up - n * up.dot(n)).normalized()
	_add_shield(center, n, u, half_extents, false, node)


func _add_shield(c: Vector3, n: Vector3, u: Vector3, e: Vector2, is_round: bool, node: Node) -> void:
	_next_sh_c.append(c)
	_next_sh_n.append(n)
	_next_sh_u.append(u)
	_next_sh_e.append(e)
	_next_sh_round.append(is_round)
	_next_sh_node.append(node)


static func _any_perpendicular(n: Vector3) -> Vector3:
	return n.cross(Vector3.RIGHT if absf(n.x) < 0.9 else Vector3.UP).normalized()


## True if `p` (a point in shield i's plane, or near it) lies inside shield i
## grown by `margin`.
func _inside_shield(i: int, p: Vector3, margin: float) -> bool:
	var d := p - _sh_c[i]
	var u := _sh_u[i]
	var across := u.cross(_sh_n[i])
	var e := _sh_e[i] + Vector2(margin, margin)
	var x := d.dot(across)
	var y := d.dot(u)
	if _sh_round[i]:
		return x * x + y * y <= e.x * e.x
	return absf(x) <= e.x and absf(y) <= e.y


## The water curtain (its node) whose sheet is within `margin` of `pos`, or
## null. Hot gas that close is cooled by the water (it boils off as steam).
func water_shield_near(pos: Vector3, margin: float) -> Node:
	for i in _sh_c.size():
		if absf((pos - _sh_c[i]).dot(_sh_n[i])) <= margin and _inside_shield(i, pos, margin):
			return _sh_node[i]
	return null


## True if the straight path a -> b crosses a water curtain.
func heat_blocked(a: Vector3, b: Vector3) -> bool:
	return not shield_crossing(a, b).is_empty()


## The first water curtain the straight path a -> b crosses:
## {node, pos} (node may be null), or {} if none.
func shield_crossing(a: Vector3, b: Vector3) -> Dictionary:
	var best := 2.0
	var out := {}
	for i in _sh_c.size():
		var n := _sh_n[i]
		var da := (a - _sh_c[i]).dot(n)
		var db := (b - _sh_c[i]).dot(n)
		if da * db >= 0.0:
			continue
		var t := da / (da - db)
		var p := a.lerp(b, t)
		if t < best and _inside_shield(i, p, 0.0):
			best = t
			out = {"node": _sh_node[i], "pos": p}
	return out


## Heat flux (W/m^2) arriving at `pos` from every registered source.
func heat_flux_at(pos: Vector3, ignore_tag := 0) -> float:
	var flux := 0.0
	for i in _pos.size():
		if ignore_tag != 0 and _tag[i] == ignore_tag:
			continue
		var d := maxf(pos.distance_to(_pos[i]), _rad[i])
		var f := _pow[i] / (4.0 * PI * d * d)
		if f > 1.0 and not _sh_c.is_empty() and heat_blocked(_pos[i], pos):
			continue
		flux += f
	return flux


## Instant heat release at `pos` (an explosion): each receiver in range gets
## the share of `energy_j` its area intercepts at its distance.
func deposit_heat(pos: Vector3, energy_j: float, max_range := 8.0, tag := 0) -> void:
	for node in get_tree().get_nodes_in_group(RECEIVER_GROUP):
		var r := node as Node3D
		if r == null or not r.has_method("absorb_heat"):
			continue
		if tag != 0 and r.has_method("heat_ignore_tag") and r.heat_ignore_tag() == tag:
			continue
		var d := r.global_position.distance_to(pos)
		if d > max_range or heat_blocked(pos, r.global_position):
			continue
		d = maxf(d, 0.35)
		var area: float = r.heat_area() if r.has_method("heat_area") else 0.5
		r.absorb_heat(energy_j * area / (4.0 * PI * d * d), pos)


## Pours `water_kg` over the receivers within `radius` (more to the closest).
## Returns how many fires it put out.
func soak_sphere(pos: Vector3, radius: float, water_kg: float) -> int:
	var out := 0
	for node in get_tree().get_nodes_in_group(RECEIVER_GROUP):
		var r := node as Node3D
		if r == null or not r.has_method("soak"):
			continue
		var d := r.global_position.distance_to(pos)
		if d > radius:
			continue
		if r.soak(water_kg * 0.6 * (1.0 - d / radius)):
			out += 1
	return out


## Cools every heat receiver within `radius` (for ice spells).
func cool_sphere(pos: Vector3, radius: float, kelvin: float) -> void:
	for node in get_tree().get_nodes_in_group(RECEIVER_GROUP):
		var r := node as Node3D
		if r and r.has_method("cool") and r.global_position.distance_to(pos) <= radius:
			r.cool(kelvin)


func heat_source_count() -> int:
	return _pos.size()


# --- Air -----------------------------------------------------------------------

## Registers a jet of air (Wind.jet()) for this physics tick.
func add_air_jet(jet: Dictionary) -> void:
	if jet.speed > 0.05 and jet.front > 0.1:
		_next_jets.append(jet)


## How the air moves at `pos` (m/s): the sum of every jet, except those of
## the caster with heat tag `ignore_tag`.
func air_velocity_at(pos: Vector3, ignore_tag := 0) -> Vector3:
	var u := Vector3.ZERO
	for j in _jets:
		if ignore_tag == 0 or j.tag != ignore_tag:
			u += Wind.jet_velocity(j, pos)
	return u


## Pushes every body inside last tick's jets with the drag of the air.
func _blow() -> void:
	var world := get_tree().root.find_world_3d()
	if world == null:
		return
	var space := world.direct_space_state
	var bodies := {}      # instance id -> [body, jets that may reach it]
	var shape := CapsuleShape3D.new()
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = WIND_MASK
	q.shape = shape
	for j in _jets:
		var length := minf(j.front, j.reach)
		var r := Wind.jet_radius(j)
		shape.radius = r
		shape.height = length + 2.0 * r
		var dir: Vector3 = j.dir
		q.transform = Transform3D(Basis(Quaternion(Vector3.UP, dir)), (j.origin as Vector3) + dir * length * 0.5)
		q.exclude = j.exclude
		for hit in space.intersect_shape(q, 48):
			var body := hit.collider as CollisionObject3D
			if body == null:
				continue
			var id := body.get_instance_id()
			if not bodies.has(id):
				bodies[id] = [body, []]
			(bodies[id][1] as Array).append(j)
	for entry: Array in bodies.values():
		var body: CollisionObject3D = entry[0]
		if not is_instance_valid(body):
			continue
		var rb := body as RigidBody3D
		if rb and rb.freeze:
			continue
		var cb := body as CharacterBody3D
		if rb == null and not body.has_method(&"apply_wind"):
			continue
		var c := Wind.center_of(body)
		var u := Vector3.ZERO
		var knocks := false
		for j: Dictionary in entry[1]:
			var uj := Wind.jet_velocity(j, c)
			if uj.length_squared() < 0.01 or _wind_blocked(space, j, body, c):
				continue
			u += uj
			knocks = knocks or j.knocks_down
		if u.length_squared() < 0.25:
			continue
		var v := rb.linear_velocity if rb else (cb.velocity if cb else Vector3.ZERO)
		var f := Wind.force(u, v, Wind.cd_area_of(body, u.normalized()))
		if rb:
			if rb.sleeping and f.length() > rb.mass * 0.5:
				rb.sleeping = false
			rb.apply_central_force(f)
		else:
			body.apply_wind(f, knocks)


## True if jet `j` can't reach `body` (centre `c`): a wall or prop stands
## between its nozzle and the body, or a water shield does and the jet's
## shield_blocks.
func _wind_blocked(space: PhysicsDirectSpaceState3D, j: Dictionary, body: CollisionObject3D, c: Vector3) -> bool:
	var from: Vector3 = j.origin
	if j.shield_blocks and heat_blocked(from, c):
		return true
	var ex: Array[RID] = (j.exclude as Array[RID]).duplicate()
	ex.append(body.get_rid())
	var q := PhysicsRayQueryParameters3D.create(from, c, WIND_BLOCK_MASK, ex)
	return not space.intersect_ray(q).is_empty()
