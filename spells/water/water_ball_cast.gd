class_name WaterBallCast
extends SpellCast
## Water Ball, one hand: a small ball of water wobbles between the fingertips
## while the hand flicks, swelling as the fingers gather; every snap throws a
## WaterBall from the fingertips toward the aim point.

var _orb: MeshInstance3D
var _drips: GPUParticles3D
var _prev := Vector3.ZERO


func begin() -> void:
	_orb = WaterFx.make_blob(1.0)
	_orb.layers = caster.vfx_layer()
	add_child(_orb)
	_drips = WaterFx.make_drops({
		"emit_shape": 1, "emit_extents": Vector3(0.02, 0, 0), "emit_dir": Vector3.DOWN, "speed": 0.15,
		"speed_random": 0.5, "cone_deg": 30.0, "gravity_scale": 1.0, "radius_min": 0.0015,
		"radius_max": 0.0035, "life_min": 0.5, "life_max": 0.9,
	}, 24, 0.9)
	_drips.layers = caster.vfx_layer()
	add_child(_drips)
	_prev = caster.hand_point(side, &"pinch").origin


func _cast_update(_delta: float) -> void:
	var p := caster.hand_point(side, &"pinch").origin
	var wind := caster.flick_wind(side)
	var on := held and caster.hand_blend(side) > 0.4
	_orb.visible = on
	_orb.global_position = p
	_orb.scale = Vector3.ONE * (0.018 + 0.03 * wind)
	_drips.emitting = on
	var m := _drips.process_material as ShaderMaterial
	m.set_shader_parameter(&"emit_prev", _prev)
	m.set_shader_parameter(&"emit_pos", p)
	_drips.global_position = p
	_prev = p


func on_flick() -> void:
	var s := spell as WaterBallSpell
	var from := caster.hand_point(side, &"pinch").origin
	var dir := (caster.aim_point() - from).normalized()
	from += dir * 0.16
	WaterBall.launch(caster.world_root(), from, dir * s.speed, s, caster)


func is_finished() -> bool:
	return not held and released_time > 0.9
