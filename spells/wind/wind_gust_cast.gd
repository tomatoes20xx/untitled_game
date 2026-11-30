class_name WindGustCast
extends SpellCast
## Gust, one hand: while held with the palm raised, a jet of air blows from
## the palm toward the crosshair.
##
## Gameplay: every physics tick the jet is registered with ElementWorld
## (Wind.jet), which pushes the bodies in it - so the push is the same
## physics for crates, enemies, the player and projectiles. A new jet blows
## outward with the speed of its air (its `front`), so the push arrives
## together with the wisps, not instantly across the room. Walls and props
## shelter what is behind them; a water shield doesn't (shield_blocks
## false): the air blows through the sheet, which ripples and sprays.
## Visible: wisps on wind_particles.gdshader following the same jet law.

var _wisps: GPUParticles3D
var _nozzle := Vector3.ZERO
var _prev_frame := Vector3.ZERO
var _aim_dir := Vector3.FORWARD
var _power := 0.0                 # 0..1 strength (spins up / dies down)
var _front := 0.0                 # m: how far the air has got


func begin() -> void:
	var s := spell as WindGustSpell
	_wisps = WindFx.make_wisps({
		"mode": 0, "nozzle_radius": 0.05, "speed": s.speed, "core_length": s.core_length,
		"spread_deg": s.spread_deg, "reach": s.reach, "eddy": 30.0, "eddy_rate": 9.0,
		"follow_time": 0.08, "life_min": 0.45, "life_max": 0.75,
		"streak_time": 0.045, "streak_len": Vector2(0.15, 1.7), "width_start": 0.012, "width_grow": 0.011,
	}, 320, 0.75, {"opacity": 0.62, "near_fade": Vector2(0.5, 1.8)})
	_wisps.emitting = false
	_wisps.layers = caster.vfx_layer()
	add_child(_wisps)
	_nozzle = caster.hand_point(side, &"palm").origin
	_prev_frame = _nozzle


func _cast_update(delta: float) -> void:
	var s := spell as WindGustSpell
	var palm := caster.hand_point(side, &"palm")
	_nozzle = palm.origin
	_aim_dir = (caster.aim_point() - _nozzle).normalized()
	var on := held and caster.hand_blend(side) > 0.7
	_power = move_toward(_power, 1.0 if on else 0.0, delta / (s.spin_up if on else s.spin_down))
	# New wisps only while it blows (dying-down air would hang around the eyes).
	_wisps.emitting = on and _power > 0.05
	_wisps.amount_ratio = clampf(_power, 0.05, 1.0)
	WindFx.set_sim(_wisps, &"emit_prev", _prev_frame)
	WindFx.set_sim(_wisps, &"emit_pos", _nozzle)
	WindFx.set_sim(_wisps, &"emit_dir", _aim_dir)
	WindFx.set_sim(_wisps, &"speed", s.speed * maxf(_power, 0.6))
	WindFx.set_sim(_wisps, &"follow_delta", _nozzle - _prev_frame)
	_wisps.global_position = _nozzle
	_prev_frame = _nozzle


func _physics_process(delta: float) -> void:
	var s := spell as WindGustSpell
	if _power <= 0.01:
		_front = 0.0
		return
	# The front of a new jet travels with the air (and the wisps) it carries.
	var u := s.speed * minf(1.0, s.core_length / maxf(_front, 0.1))
	_front = minf(_front + u * delta, s.reach)
	var j := Wind.jet(_nozzle, _aim_dir, s.speed * _power, s.core_length, s.spread_deg, s.reach, _front,
		s.nozzle_radius, caster.friendly_rids(), caster.heat_tag(), s.knocks_down, s.shield_blocks)
	ElementWorld.add_air_jet(j)
	# Blowing through a water shield: the sheet ripples and sprays downwind.
	if not s.shield_blocks:
		var cross := ElementWorld.shield_crossing(_nozzle, _nozzle + _aim_dir * minf(_front, s.reach))
		var shield := cross.get("node") as WaterShield
		if shield:
			shield.wind_through(cross.pos, _aim_dir, Wind.jet_velocity(j, cross.pos).length())


func is_finished() -> bool:
	return not held and _power <= 0.0 and released_time > 0.8
