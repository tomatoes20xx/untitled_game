class_name WindDeflectCast
extends SpellCast
## Deflect, one hand: while held with the palm raised, a small whirlwind
## spins in front of the palm (wisps on wind_particles.gdshader, vortex
## mode, moving with the hand).
##
## Reach (physics tick): a live hostile Projectile within catch_radius of
## the caster's eyes and in front of them meets the whirlwind, and what
## happens is its spell's on_deflect:
##   CATCH    - Projectile.catch() takes it out of the physics world and
##              makes it the caster's. The whirlwind then moves it every
##              frame in the palm's frame: the distance along the palm's
##              normal and the radius in the palm's plane both decay onto
##              the circle (pull_time) while it spins up to spin_rps, so it
##              swerves in and circles the hand, its own flames trailing.
##   PASS     - nothing: it flies on through the whirlwind.
##   BACKFIRE - it detonates there (its blast is still its thrower's).
## Release: everything held is thrown, one after another (throw_gap), from
## where it is: at its old thrower's chest (leading their movement and
## allowing for the projectile's drop) if the caster faces them, else at the
## crosshair. The hand shoves forward and a puff of wind follows the throw.
##
## Fire whirl: a hostile fire stream (fire spray) that reaches the whirlwind
## is pulled into it - feed_fire() - and spins round the hand as a ring of
## flame (spinning air feeds a fire: it burns hotter, a real fire whirl),
## radiating its heat at the caster. The stream decides when it bursts
## (flare()): a blast at the hand that counts as the attacker's fire, and the
## whirlwind is blown apart for broken_time.
## Active whirlwinds are in group "whirlwind" (fire streams look them up).

var _vortex: GPUParticles3D
## Caught projectiles: {p: Projectile, thrower: Caster, ang, r, z, w, speed_in}.
var _held: Array[Dictionary] = []
var _spin := 0.0                  # whirlwind strength 0..1
var _throw_wait := 0.0
var _boost := 0.0                 # extra spin right after a catch
var _broken := 0.0                # s left blown apart after a flare

# Fire spinning in the whirl.
var _fire_j := 0.0                # heat of the burning gas in it (J)
var _fire_tag := 0                # whose fire it is (heat tag)
var _fire_fx: GPUParticles3D      # flames: an emitter running round the circle
var _fire_light: OmniLight3D
var _fire_ang := 0.0
var _fire_prev := Vector3.ZERO
var _center := Vector3.ZERO       # circle centre (world), this frame
var _seed := randf() * 30.0

## Fire (J) at which the ring of flame looks full.
const FIRE_FULL_J := 60000.0
## Heat the burning gas in the whirl radiates (W per J it holds).
const FIRE_POWER_PER_J := 1.5


func begin() -> void:
	add_to_group(&"whirlwind")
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
	_fire_fx = FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.04, 0, 0), "emit_dir": Vector3.UP, "speed": 0.5,
		"speed_random": 0.6, "cone_deg": 60.0, "outward": 0.6, "drag_length": 0.8, "buoyancy": 0.8,
		"turbulence": 2.5, "t_start": 1850.0, "cool_time": 0.2, "burn_frac": 0.4, "life_min": 0.18,
		"life_max": 0.36, "size_start": 0.07, "size_end": 0.2, "stretch_k": 0.5, "stretch_max": 2.5,
	}, 150, 0.36, {"intensity": 2.4, "soot_opacity": 0.15, "near_fade": Vector2(0.05, 0.25)})
	_fire_fx.emitting = false
	_fire_fx.layers = caster.vfx_layer()
	add_child(_fire_fx)
	_fire_light = FireFx.make_light(1850.0, 0.0, 4.0)
	add_child(_fire_light)
	_center = caster.hand_point(side, &"palm").origin
	_fire_prev = _center


func _cast_update(delta: float) -> void:
	var s := spell as WindDeflectSpell
	var palm := caster.hand_point(side, &"palm")
	palm.basis = palm.basis.orthonormalized()
	_broken = maxf(_broken - delta, 0.0)
	var up := held and caster.hand_blend(side) > 0.55 and _broken <= 0.0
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
	_center = center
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

	# Fire in the whirl: a ring of flame running round the circle, burning
	# out unless something keeps feeding it.
	_fire_j *= exp(-delta / s.fire_burnout)
	if _spin < 0.3:
		_fire_j *= exp(-delta / 0.08)
	var f := clampf(_fire_j / FIRE_FULL_J, 0.0, 1.0)
	_fire_ang += omega * 1.3 * delta
	var ring := center + (ax * cos(_fire_ang) + ay * sin(_fire_ang)) * s.orbit_radius * 1.1
	_fire_fx.emitting = f > 0.03
	_fire_fx.amount_ratio = maxf(f, 0.05)
	FireFx.set_sim(_fire_fx, &"size_end", lerpf(0.12, 0.3, f))
	FireFx.move_emitter(_fire_fx, ring, _fire_prev)
	_fire_prev = ring
	_fire_light.global_position = center
	_fire_light.light_energy = 2.5 * f * FireFx.flicker(time * 1.5, _seed)

	# Let go: throw them, one after another.
	if not held and not _held.is_empty():
		_throw_wait -= delta
		if _throw_wait <= 0.0:
			_throw(_held.pop_front())
			_throw_wait = s.throw_gap


func _physics_process(_delta: float) -> void:
	var s := spell as WindDeflectSpell
	if _fire_j > 1000.0:
		ElementWorld.add_heat_source(_center, 0.25, _fire_j * FIRE_POWER_PER_J, _fire_tag)
	if not _active():
		return
	for node in get_tree().get_nodes_in_group(&"projectile"):
		if _held.size() >= s.max_held:
			break
		var p := node as Projectile
		if p == null or p.caught or not p.is_live() or p.thrown_by(caster):
			continue
		if not reaches(p.global_position):
			continue
		var sp := p.attack_spell()
		var how := sp.on_deflect if sp else Spell.Deflect.CATCH
		match how:
			Spell.Deflect.CATCH:
				_catch(p)
			Spell.Deflect.BACKFIRE:
				p.detonate()


## Spinning hard enough to take hold of things.
func _active() -> bool:
	return held and _spin >= 0.6 and _broken <= 0.0


## True if the whirlwind takes hold of something at `pos` now: it is spinning
## and `pos` is within catch_radius of the caster's eyes, in front of them.
func reaches(pos: Vector3) -> bool:
	if not _active():
		return false
	var s := spell as WindDeflectSpell
	var view := caster.view_transform()
	var to := pos - view.origin
	var d := to.length()
	return d <= s.catch_radius and to.dot(-view.basis.z.normalized()) >= d * cos(deg_to_rad(s.catch_angle_deg))


## Burning gas (`energy_j` of heat, fire of heat tag `tag`) pulled into the
## whirl: it spins round the hand with the rest.
func feed_fire(energy_j: float, tag: int) -> void:
	_fire_j += energy_j
	_fire_tag = tag


## Heat (J) of the fire spinning in the whirl now.
func fire_energy() -> float:
	return _fire_j


## The fire whirl bursts at the hand: a blast of `blast_j` that is `tag`'s
## fire (it burns the caster), shoving with `push`; the whirlwind is blown
## apart and drops what it held.
func flare(blast_j: float, push: float, tag: int) -> void:
	var s := spell as WindDeflectSpell
	var palm := caster.hand_point(side, &"palm")
	var out := (-palm.basis.z.normalized() + Vector3.UP * 0.6).normalized()
	FireBurst.spawn(caster.world_root(), _center, out, blast_j, push, 2.5, 0.0, tag)
	_fire_j = 0.0
	_broken = s.broken_time
	_spin = 0.0
	_boost = 0.0
	for h in _held:
		var p: Projectile = h.p
		if is_instance_valid(p) and p.is_live():
			p.throw(Vector3.ZERO)
	_held.clear()
	caster.hand_throw(side)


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
