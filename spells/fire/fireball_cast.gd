class_name FireballCast
extends SpellCast
## Fireball, one hand: a small flame burns between the fingertips while the
## hand flicks, swelling as the fingers gather; every snap throws a Fireball
## from the fingertips toward the crosshair.

var _flame: GPUParticles3D
var _light: OmniLight3D
var _prev := Vector3.ZERO
var _seed := randf() * 40.0


func begin() -> void:
	_flame = FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.012, 0, 0), "emit_dir": Vector3.UP, "speed": 0.12,
		"speed_random": 0.5, "cone_deg": 30.0, "outward": 0.08, "drag_length": 1.0, "buoyancy": 0.5,
		"turbulence": 0.6, "t_start": 1750.0, "cool_time": 0.22, "burn_frac": 0.4, "life_min": 0.12, "life_max": 0.28,
		"size_start": 0.03, "size_end": 0.075,
	}, 60, 0.3, {"intensity": 2.6, "soot_opacity": 0.0})
	_flame.layers = caster.vfx_layer()
	add_child(_flame)
	_light = FireFx.make_light(1750.0, 0.0, 1.8)
	add_child(_light)
	_prev = caster.hand_point(side, &"pinch").origin


func _cast_update(_delta: float) -> void:
	var p := caster.hand_point(side, &"pinch").origin
	var wind := caster.flick_wind(side)
	var on := held and caster.hand_blend(side) > 0.4
	_flame.emitting = on
	FireFx.move_emitter(_flame, p, _prev)
	FireFx.set_sim(_flame, &"follow_delta", p - _prev)
	FireFx.set_sim(_flame, &"follow_time", 0.08)
	FireFx.set_sim(_flame, &"size_end", 0.06 + 0.06 * wind)
	_prev = p
	_light.global_position = p
	_light.light_energy = (0.35 + 1.1 * wind) * FireFx.flicker(time, _seed) if on else 0.0


func on_flick() -> void:
	var s := spell as FireballSpell
	var from := caster.hand_point(side, &"pinch").origin
	var dir := (caster.aim_point() - from).normalized()
	from += dir * 0.16
	Fireball.launch(caster.world_root(), from, dir * s.speed, s, caster)


func is_finished() -> bool:
	return not held and released_time > 0.4
