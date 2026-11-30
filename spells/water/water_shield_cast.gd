class_name WaterShieldCast
extends SpellCast
## Water Shield, one hand: while held with the palm raised, a WaterShield
## wall stands on the ground in front of the caster, turned to where they
## face (left / right only - it is a wall, it does not tilt), fed by a stream
## of water from the palm. Released: the water falls.
## The sheet is registered as friendly, so the caster's own spells pass it.

var _shield: WaterShield
var _feed: GPUParticles3D
var _prev := Vector3.ZERO
var _placed := false
var _collapsed := false


func begin() -> void:
	var s := spell as WaterShieldSpell
	_shield = WaterShield.new()
	_shield.half_width = s.half_width
	_shield.half_height = s.half_height
	_shield.curve_radius = s.curve_radius
	_shield.grow_time = s.grow_time
	caster.world_root().add_child(_shield)
	caster.add_friendly(_shield.body)
	_feed = WaterFx.make_drops({
		"emit_shape": 0, "emit_extents": Vector3(0.03, 0, 0), "speed": 3.5, "speed_random": 0.2,
		"cone_deg": 6.0, "gravity_scale": 0.0, "radius_min": 0.002, "radius_max": 0.005,
		"life_min": 0.16, "life_max": 0.24, "follow_time": 0.1,
	}, 110, 0.25, {"opacity": 0.6})
	_feed.layers = caster.vfx_layer()
	add_child(_feed)
	_prev = caster.hand_point(side, &"palm").origin


func _cast_update(delta: float) -> void:
	var s := spell as WaterShieldSpell
	var up := held and caster.hand_blend(side) > 0.6
	if not held and not _collapsed:
		_collapsed = true
		_shield.collapse()
	elif held:
		_shield.target_open = 1.0 if up else 0.0
	# Stand on the ground in front of the caster, facing where they face
	# (yaw only); follow with a little watery lag.
	var view := caster.view_transform()
	var fwd := -view.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var pos := caster.body_position() + Vector3.UP * s.center_height + fwd * s.distance
	var target := Transform3D(Basis.looking_at(fwd, Vector3.UP), pos)
	if not _placed:
		_shield.global_transform = target
		_placed = true
	elif not _collapsed:
		_shield.global_transform = _shield.global_transform.interpolate_with(target, 1.0 - exp(-s.follow_rate * delta))
	# The stream from the palm into the bottom of the sheet.
	var palm := caster.hand_point(side, &"palm").origin
	var dest := _shield.global_position + _shield.global_basis.y * (0.35 - s.half_height * 0.2) * _shield.open
	var m := _feed.process_material as ShaderMaterial
	_feed.emitting = up and _shield.open > 0.2
	m.set_shader_parameter(&"emit_pos", palm)
	m.set_shader_parameter(&"emit_prev", _prev)
	m.set_shader_parameter(&"follow_delta", palm - _prev)
	m.set_shader_parameter(&"emit_dir", (dest - palm).normalized())
	m.set_shader_parameter(&"speed", palm.distance_to(dest) / 0.2)
	_feed.global_position = palm
	_prev = palm


func is_finished() -> bool:
	return _collapsed and released_time > 1.8


func _exit_tree() -> void:
	if is_instance_valid(_shield):
		caster.remove_friendly(_shield.body)
		_shield.queue_free()
