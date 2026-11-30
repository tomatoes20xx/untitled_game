class_name WindDeflectCast
extends SpellCast
## Deflect, one hand: while held with the palm raised, a small whirlwind
## spins in front of the palm (wisps on wind_particles.gdshader, vortex
## mode, moving with the hand).
##
## Catch (physics tick): a live hostile Projectile within catch_radius of
## the caster's eyes and in front of them is caught - Projectile.catch()
## takes it out of the physics world and makes it the caster's. The
## whirlwind then moves it every frame in the palm's frame: the distance
## along the palm's normal and the radius in the palm's plane both decay
## onto the circle (pull_time) while it spins up to spin_rps, so it swerves
## in and circles the hand, its own flames trailing behind.
## Release: everything held is thrown, one after another (throw_gap), from
## where it is: at its old thrower's chest (leading their movement and
## allowing for the projectile's drop) if the caster faces them, else at the
## crosshair. The hand shoves forward and a puff of wind follows the throw.

var _vortex: GPUParticles3D
## Caught projectiles: {p: Projectile, thrower: Caster, ang, r, z, w, speed_in}.
var _held: Array[Dictionary] = []
var _spin := 0.0                  # whirlwind strength 0..1
var _throw_wait := 0.0
var _boost := 0.0                 # extra spin right after a catch


func begin() -> void:
	var s := spell as WindDeflectSpell
	_vortex = WindFx.make_wisps({
		"mode": 1, "vortex_depth": s.orbit_offset, "vortex_radius": Vector2(s.orbit_radius * 0.45, s.orbit_radius * 1.15),
		"vortex_thickness": 0.12, "vortex_spin": s.spin_rps * TAU * side, "vortex_pull": -0.12,
		"life_min": 0.3, "life_max": 0.55, "streak_time": 0.075, "streak_len": Vector2(0.06, 0.4),
		"width_start": 0.006, "width_grow": 0.0,
	}, 70, 0.55, {"opacity": 0.5, "near_fade": Vector2(0.05, 0.25)})
	_vortex.emitting = false
	_vortex.layers = caster.vfx_layer()
	add_child(_vortex)


func _cast_update(delta: float) -> void:
	var s := spell as WindDeflectSpell
	var palm := caster.hand_point(side, &"palm")
	palm.basis = palm.basis.orthonormalized()
	var up := held and caster.hand_blend(side) > 0.55
	_spin = move_toward(_spin, 1.0 if up else 0.0, delta * (6.0 if up else 3.0))
	_boost = move_toward(_boost, 0.0, delta * 2.5)
	_vortex.global_transform = palm
	_vortex.emitting = _spin > 0.1 and held
	_vortex.amount_ratio = clampf(_spin * (0.6 + 0.4 * minf(_held.size() + _boost, 1.0)), 0.05, 1.0)
	_vortex.speed_scale = 1.0 + 0.6 * _boost

	# Spin what it holds around the hand.
	var n := -palm.basis.z                         # out of the palm
	var ax := palm.basis.x
	var ay := palm.basis.y
	var center := palm.origin + n * s.orbit_offset
	var omega := s.spin_rps * TAU * side
	var k := 1.0 - exp(-delta / s.pull_time)
	var i := 0
	while i < _held.size():
		var h := _held[i]
		var p: Projectile = h.p
		if not is_instance_valid(p) or not p.is_live():
			_held.remove_at(i)
			continue
		h.w = move_toward(h.w, omega, absf(omega) * 6.0 * delta)
		h.ang += h.w * delta
		h.r = lerpf(h.r, s.orbit_radius * (1.0 + 0.18 * i), k)
		h.z = lerpf(h.z, 0.0, k)
		p.global_position = center + (ax * cos(h.ang) + ay * sin(h.ang)) * h.r + n * h.z
		i += 1

	# Let go: throw them, one after another.
	if not held and not _held.is_empty():
		_throw_wait -= delta
		if _throw_wait <= 0.0:
			_throw(_held.pop_front())
			_throw_wait = s.throw_gap


func _physics_process(_delta: float) -> void:
	var s := spell as WindDeflectSpell
	if not held or _spin < 0.6 or _held.size() >= s.max_held:
		return
	var view := caster.view_transform()
	var eye := view.origin
	var fwd := -view.basis.z.normalized()
	var cos_max := cos(deg_to_rad(s.catch_angle_deg))
	for node in get_tree().get_nodes_in_group(&"projectile"):
		var p := node as Projectile
		if p == null or p.caught or not p.is_live() or p.thrown_by(caster):
			continue
		var to := p.global_position - eye
		var d := to.length()
		if d > s.catch_radius or to.dot(fwd) < d * cos_max:
			continue
		_catch(p)
		if _held.size() >= s.max_held:
			break


func _catch(p: Projectile) -> void:
	var s := spell as WindDeflectSpell
	var thrower: Caster = p.caster if is_instance_valid(p.caster) else null
	var speed_in := p.linear_velocity.length()
	p.catch(caster)
	# Where it is now, in the whirlwind's frame (circle centre, palm axes).
	var palm := caster.hand_point(side, &"palm")
	palm.basis = palm.basis.orthonormalized()
	var n := -palm.basis.z
	var rel := p.global_position - (palm.origin + n * s.orbit_offset)
	var z := rel.dot(n)
	var planar := rel - n * z
	_held.append({
		"p": p, "thrower": thrower, "speed_in": speed_in, "z": z, "r": planar.length(),
		"ang": atan2(planar.dot(palm.basis.y), planar.dot(palm.basis.x)), "w": 0.0,
	})
	_boost = 1.0


func _throw(h: Dictionary) -> void:
	var s := spell as WindDeflectSpell
	var p: Projectile = h.p
	if not is_instance_valid(p) or not p.is_live():
		return
	var from := p.global_position
	var spd := maxf(s.min_throw_speed, float(h.speed_in) * s.throw_speed_mult)
	var target := _throw_target(h.thrower, from, spd, p.gravity_scale)
	var dir := (target - from).normalized()
	p.throw(dir * spd)
	caster.hand_throw(side)
	WindFx.spawn_puff(caster.world_root(), from, dir, 16.0, 36, caster.vfx_layer())


## Back at its thrower if the caster faces them (leading them and allowing
## for the drop), otherwise where the caster aims.
func _throw_target(thrower: Caster, from: Vector3, spd: float, gravity_scale: float) -> Vector3:
	var s := spell as WindDeflectSpell
	if thrower != null and is_instance_valid(thrower) and thrower.is_alive():
		var view := caster.view_transform()
		var tp := thrower.target_point()
		var to := tp - view.origin
		if to.length() < s.return_range and (-view.basis.z).angle_to(to) < deg_to_rad(s.return_assist_deg):
			var t := from.distance_to(tp) / spd
			var tv := thrower.body_velocity()
			tp += Vector3(tv.x, 0.0, tv.z) * t
			tp.y += 0.5 * 9.8 * gravity_scale * t * t
			return tp
	return caster.aim_point()


func is_finished() -> bool:
	return not held and _held.is_empty() and released_time > 0.6


func _exit_tree() -> void:
	# Freed while still holding something (level reload): let it fall.
	for h in _held:
		var p: Projectile = h.p
		if is_instance_valid(p) and p.is_live():
			p.throw(Vector3.ZERO)
	_held.clear()
