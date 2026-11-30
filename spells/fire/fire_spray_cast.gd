class_name FireSprayCast
extends SpellCast
## Fire Spray, one hand: while the button is held and the palm is raised, a
## jet of burning gas pours from the palm toward the crosshair.
##
## Visible flames: a GPU emitter on fire_particles.gdshader.
## Gameplay: CPU "heat parcels" following the same physics (drag, buoyancy,
## cooling, nozzle attachment). Each one is a heat source in ElementWorld
## (things near the flames warm up and catch fire), collides with the world
## (slides along surfaces), heats what it touches directly, nudges physics
## props with its momentum, and scorches hard surfaces. A water shield in
## its way quenches it to steam (and its heat stops there), as does passing
## close by one (the water cools the gas, like water-mist fire suppression).

const PARCEL_MASS := 0.004        # kg of hot gas per parcel
const CONTACT_HEAT := 1.6         # direct-contact heating vs. its radiated share
const RAY_MASK := 1 | 2 | 4 | 8 | 16  # world, player, enemies, props, spells (water shields)
const SHIELD_COOLING_REACH := 0.35  # m: hot gas this close to a water shield is quenched

var _gpu: GPUParticles3D
var _light: OmniLight3D
var _seed := randf() * 40.0

# Parcels (structure of arrays).
var _p := PackedVector3Array()
var _v := PackedVector3Array()
var _age := PackedFloat32Array()
var _temp := PackedFloat32Array()
var _life := PackedFloat32Array()

var _nozzle := Vector3.ZERO       # palm, updated every frame
var _aim_dir := Vector3.FORWARD
var _prev_frame := Vector3.ZERO
var _prev_tick := Vector3.ZERO
var _emitting := false
var _spawn_acc := 0.0
var _last_scorch := Vector3(1e9, 0, 0)
var _scorch_cool := 0.0
var _receivers := {}              # collider instance id -> heat receiver child (Flammable, PlayerHeat) or null


func begin() -> void:
	var s := spell as FireSpraySpell
	_gpu = FireFx.make_flames({
		"emit_shape": 0, "emit_extents": Vector3(0.025, 0, 0), "speed": s.speed, "speed_random": 0.15,
		"cone_deg": s.cone_deg, "drag_length": s.drag_length, "buoyancy": s.buoyancy,
		"turbulence": s.turbulence, "t_start": s.flame_temp_k, "cool_time": s.cool_time,
		"life_min": s.life_min, "life_max": s.life_max, "size_start": 0.07, "size_end": 1.05,
		"follow_time": s.follow_time, "burn_frac": s.burn_frac,
	}, 380, s.life_max, {"intensity": 1.35, "soot_opacity": 0.3, "flame_occlusion": 0.3})
	_gpu.emitting = false
	_gpu.layers = caster.vfx_layer()
	add_child(_gpu)
	_light = FireFx.make_light(1650.0, 0.0, 7.0)
	add_child(_light)
	_nozzle = caster.hand_point(side, &"palm").origin
	_prev_frame = _nozzle
	_prev_tick = _nozzle


func _cast_update(_delta: float) -> void:
	_nozzle = caster.hand_point(side, &"palm").origin
	_aim_dir = (caster.aim_point() - _nozzle).normalized()
	_emitting = held and caster.hand_blend(side) > 0.75
	_gpu.emitting = _emitting
	FireFx.move_emitter(_gpu, _nozzle, _prev_frame)
	FireFx.set_sim(_gpu, &"emit_dir", _aim_dir)
	FireFx.set_sim(_gpu, &"follow_delta", _nozzle - _prev_frame)
	_prev_frame = _nozzle
	_update_light()


func _physics_process(delta: float) -> void:
	var s := spell as FireSpraySpell
	var follow := _nozzle - _prev_tick
	_prev_tick = _nozzle
	if _emitting:
		_spawn_acc += s.parcel_rate * delta
		while _spawn_acc >= 1.0:
			_spawn_acc -= 1.0
			_spawn(s)
	_scorch_cool = maxf(_scorch_cool - delta, 0.0)
	if _p.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var friends := caster.friendly_rids()
	var tag := caster.heat_tag()
	var per_parcel_w := s.power_w / maxf(s.parcel_rate * (s.life_min + s.life_max) * 0.5, 1.0)
	var i := 0
	while i < _p.size():
		var age := _age[i] + delta
		if age >= _life[i]:
			_remove(i)
			continue
		var tau := s.cool_time * (6.0 if age < _life[i] * s.burn_frac else 1.0)
		var t := ElementWorld.AMBIENT_K + (_temp[i] - ElementWorld.AMBIENT_K) * exp(-delta / tau)
		var v := _v[i]
		v.y += s.buoyancy * 9.8 * (t - ElementWorld.AMBIENT_K) / t * delta
		v -= v * minf(v.length() * delta / s.drag_length, 1.0)
		var from := _p[i] + follow * exp(-age / s.follow_time)
		var to := from + v * delta
		var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK)
		q.exclude = friends
		var hit := space.intersect_ray(q)
		var heat_frac := (t - ElementWorld.AMBIENT_K) / (s.flame_temp_k - ElementWorld.AMBIENT_K)
		if hit and (hit.collider as Node).is_in_group(&"water_shield"):
			# Quenched by the water: its heat goes into the sheet as steam.
			var shield: WaterShield = (hit.collider as Node).get_meta(&"shield")
			shield.absorb_fire(hit.position, per_parcel_w * heat_frac * 0.5, 0.6)
			_remove(i)
			continue
		var near := ElementWorld.water_shield_near(to, SHIELD_COOLING_REACH) as WaterShield
		if near and not near.is_friendly_to(caster):
			near.absorb_fire(to, per_parcel_w * heat_frac * 0.5, 0.6)
			_remove(i)
			continue
		if hit:
			var n: Vector3 = hit.normal
			var vn := v.dot(n)
			var col: Object = hit.collider
			var body := col as RigidBody3D
			if body and vn < 0.0:
				body.apply_impulse(n * vn * PARCEL_MASS, (hit.position as Vector3) - body.global_position)
			if vn < 0.0:
				v -= n * vn
			v *= 0.8
			to = (hit.position as Vector3) + n * 0.03
			var rec := _receiver_of(col)
			if rec:
				rec.absorb_heat(per_parcel_w * heat_frac * CONTACT_HEAT * delta, to)
			elif not (col is CharacterBody3D) and heat_frac > 0.55 and _scorch_cool <= 0.0 and to.distance_to(_last_scorch) > 0.3:
				FireFx.spawn_scorch(caster.world_root(), hit.position, n, randf_range(0.45, 0.75), 0.55)
				_last_scorch = to
				_scorch_cool = 0.12
		ElementWorld.add_heat_source(to, 0.2 + age * 0.6, per_parcel_w * heat_frac, tag)
		_p[i] = to
		_v[i] = v
		_age[i] = age
		_temp[i] = t
		i += 1


func _spawn(s: FireSpraySpell) -> void:
	var d := _aim_dir
	var side_v := d.cross(Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT).normalized()
	var up_v := side_v.cross(d)
	var ang := deg_to_rad(s.cone_deg) * sqrt(randf())
	var ph := randf() * TAU
	var dir := (d * cos(ang) + (side_v * cos(ph) + up_v * sin(ph)) * sin(ang)).normalized()
	_p.append(_nozzle + dir * 0.03)
	_v.append(dir * s.speed * randf_range(0.85, 1.15))
	_age.append(0.0)
	_temp.append(s.flame_temp_k * randf_range(0.93, 1.07))
	_life.append(randf_range(s.life_min, s.life_max))


func _remove(i: int) -> void:
	_p.remove_at(i)
	_v.remove_at(i)
	_age.remove_at(i)
	_temp.remove_at(i)
	_life.remove_at(i)


## The heat receiver (Flammable, PlayerHeat, ...) belonging to a collider.
func _receiver_of(col: Object) -> Node:
	if col == null:
		return null
	var id := col.get_instance_id()
	if not _receivers.has(id):
		var found: Node = null
		if col is Node:
			for c in (col as Node).get_children():
				if c.is_in_group(ElementWorld.RECEIVER_GROUP):
					found = c
					break
		_receivers[id] = found
	return _receivers[id]


## One light that sits in the hottest part of the flames and flickers.
func _update_light() -> void:
	var sum := Vector3.ZERO
	var w := 0.0
	for i in _p.size():
		var f := clampf((_temp[i] - 600.0) / 1100.0, 0.0, 1.0)
		sum += _p[i] * f
		w += f
	_light.visible = w > 0.05
	if _light.visible:
		_light.global_position = sum / w
		_light.light_energy = clampf(w * 0.12, 0.0, 4.0) * FireFx.flicker(time, _seed)


func is_finished() -> bool:
	return not held and _p.is_empty() and released_time > (spell as FireSpraySpell).life_max + 0.3
