class_name Flammable
extends Node3D
## Lets its parent body catch fire and burn. Put it at the centre of a prop.
##
## Heat model (per physics tick): the surface layer's temperature rises with
## the heat flux it receives (ElementWorld) and falls with convective loss:
##   C dT/dt = flux * area - h * area * (T - T_ambient)
## Past ignite_temp_k it ignites: flames + smoke + light, it becomes a heat
## source itself (so fire spreads to neighbours), burns its fuel, chars,
## loses mass, then burns out.
## Water (soak): water on the surface takes heat first - warming to 100 C and
## boiling off (latent heat) - before the surface can heat up, so wet things
## resist catching fire until they dry. Enough water on a burning object
## takes away more heat than the fire makes and puts it out (with steam).

signal ignited
signal extinguished
signal burnt_out

@export_group("Material")
## Temperature where it catches fire (wood ~570 K, dry straw ~520 K).
@export var ignite_temp_k := 573.0
## J/K of the surface that has to heat up before it ignites (smaller = catches faster).
@export var heat_capacity := 160.0
## m^2 that soaks up heat.
@export var absorb_area := 0.5
## W/(m^2 K) lost to the air.
@export var cooling := 25.0
## Seconds of burning at full fire.
@export var burn_time := 16.0
## Heat it gives off while fully ablaze (W).
@export var burn_power_w := 250000.0
## Fraction of its mass gone when burnt out.
@export var mass_loss := 0.5
## Most water its surface holds (kg).
@export var max_water_kg := 1.5
## Water lost to drying per second at room temperature (kg/s).
@export var dry_rate := 0.004

@export_group("Look")
## Half size of the burning volume, in the parent's space.
@export var flame_extents := Vector3(0.33, 0.33, 0.33)
@export var flame_size := 1.0
@export var char_color := Color(0.09, 0.07, 0.06)
@export var ember_color := Color(1.0, 0.32, 0.06)

var temperature_k := 293.0
var burning := false
var fuel := 1.0          # 1 = untouched, 0 = burnt out
var fire := 0.0          # 0..1 how strongly it is burning right now
var water_kg := 0.0      # water soaked into its surface

var _body: Node3D
var _base_mass := 0.0
var _mats: Array[StandardMaterial3D] = []
var _base_colors: Array[Color] = []
var _flames: GPUParticles3D
var _smoke: GPUParticles3D
var _light: OmniLight3D
var _prev_center := Vector3.ZERO
var _t := 0.0
var _seed := randf() * 100.0


func _ready() -> void:
	add_to_group(ElementWorld.RECEIVER_GROUP)
	_body = get_parent() as Node3D
	if _body is RigidBody3D:
		_base_mass = (_body as RigidBody3D).mass
	# Own copies of the materials so this object can char on its own.
	for mi: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as StandardMaterial3D
			if m == null:
				continue
			m = m.duplicate()
			mi.set_surface_override_material(s, m)
			_mats.append(m)
			_base_colors.append(m.albedo_color)
	var e := flame_extents
	_flames = FireFx.make_flames({
		"emit_shape": 2, "emit_extents": e, "emit_dir": Vector3.UP, "speed": 0.6, "speed_random": 0.5,
		"cone_deg": 25.0, "drag_length": 2.5, "buoyancy": 1.1, "turbulence": 2.5, "t_start": 1550.0,
		"cool_time": 0.42, "burn_frac": 0.35, "life_min": 0.5, "life_max": 0.95, "stretch_k": 0.6, "stretch_max": 1.8,
		"size_start": 0.2 * flame_size, "size_end": 0.55 * flame_size,
	}, 120, 1.0, {"intensity": 3.0, "soot_opacity": 0.3})
	_flames.emitting = false
	add_child(_flames)
	_smoke = FireFx.make_flames({
		"emit_shape": 2, "emit_extents": e * Vector3(0.8, 0.3, 0.8), "emit_dir": Vector3.UP, "speed": 1.2,
		"speed_random": 0.4, "cone_deg": 15.0, "drag_length": 4.0, "buoyancy": 1.6, "turbulence": 1.5,
		"t_start": 640.0, "cool_time": 3.0, "life_min": 2.2, "life_max": 3.6,
		"size_start": 0.4 * flame_size, "size_end": 1.9 * flame_size,
	}, 50, 3.6, {"soot_opacity": 0.3, "wispiness": 0.45})
	_smoke.emitting = false
	add_child(_smoke)
	_light = FireFx.make_light(1800.0, 0.0, 5.0 * flame_size)
	_light.visible = false
	add_child(_light)
	_light.position = Vector3(0, e.y + 0.25, 0)


func heat_area() -> float:
	return absorb_area


## Instant heat (explosions, direct flame contact).
func absorb_heat(energy_j: float, _from_pos := Vector3.ZERO) -> void:
	if burning:
		return
	temperature_k += _evaporate(energy_j) / heat_capacity
	if temperature_k >= ignite_temp_k:
		ignite()


## Water on the surface boils off before the surface heats: returns the heat
## left over once the water present has taken its share.
func _evaporate(energy_j: float) -> float:
	if water_kg <= 0.0 or energy_j <= 0.0:
		return energy_j
	var boil := minf(water_kg, energy_j / ElementWorld.WATER_QUENCH_J_PER_KG)
	water_kg -= boil
	return energy_j - boil * ElementWorld.WATER_QUENCH_J_PER_KG


## Water poured on it (ElementWorld.soak_sphere). Returns true if that put
## its fire out.
func soak(kg: float) -> bool:
	if kg <= 0.0:
		return false
	var can_take := kg * ElementWorld.WATER_QUENCH_J_PER_KG
	if burning:
		# To go out, the water must take the heat above ignition plus about
		# a second of the fire's own output.
		var need := heat_capacity * (temperature_k - ignite_temp_k + 60.0) + burn_power_w * fire * 1.0
		if can_take >= need:
			burning = false
			fire *= 0.3
			temperature_k = ignite_temp_k - 80.0
			water_kg = minf(water_kg + kg * (1.0 - need / can_take), max_water_kg)
			extinguished.emit()
			return true
		fire *= 1.0 - can_take / need
		return false
	var hot := heat_capacity * maxf(temperature_k - ElementWorld.AMBIENT_K, 0.0)
	var used := minf(hot, can_take)
	temperature_k -= used / heat_capacity
	water_kg = minf(water_kg + kg * (1.0 - used / can_take), max_water_kg)
	return false


## Cooling from outside (water, ice). Drops below ignition put the fire out.
func cool(kelvin: float) -> void:
	temperature_k = maxf(ElementWorld.AMBIENT_K, temperature_k - kelvin)
	if burning and temperature_k < ignite_temp_k:
		burning = false
		extinguished.emit()


func ignite() -> void:
	if burning or fuel <= 0.0:
		return
	burning = true
	temperature_k = maxf(temperature_k, ignite_temp_k + 150.0)
	ignited.emit()


func _physics_process(delta: float) -> void:
	var tag := get_instance_id()
	if burning:
		# Grows to full fire in ~2 s, dies down as the fuel runs out.
		fire = move_toward(fire, clampf(fuel / 0.2, 0.0, 1.0), delta * 0.5)
		fuel = maxf(fuel - delta / burn_time * maxf(fire, 0.2), 0.0)
		temperature_k = maxf(temperature_k, ignite_temp_k + 100.0)
		ElementWorld.add_heat_source(global_position + Vector3(0, flame_extents.y, 0),
			flame_extents.length() * 0.8, burn_power_w * fire, tag)
		if fuel <= 0.0:
			burning = false
			burnt_out.emit()
	else:
		fire = move_toward(fire, 0.0, delta * 0.8)
		var flux := ElementWorld.heat_flux_at(global_position, tag)
		var gain := _evaporate(flux * absorb_area * delta) / delta
		var loss := cooling * absorb_area * (temperature_k - ElementWorld.AMBIENT_K)
		temperature_k += (gain - loss) / heat_capacity * delta
		water_kg = maxf(water_kg - dry_rate * delta, 0.0)
		if temperature_k >= ignite_temp_k and fuel > 0.0:
			ignite()
	if _base_mass > 0.0:
		(_body as RigidBody3D).mass = _base_mass * (1.0 - mass_loss * (1.0 - fuel))


func _process(delta: float) -> void:
	_t += delta
	var center := global_position
	var on := fire > 0.02
	for p: GPUParticles3D in [_flames, _smoke]:
		p.emitting = on
		if on:
			p.amount_ratio = clampf(fire, 0.15, 1.0)
			FireFx.move_emitter(p, center, _prev_center if _prev_center != Vector3.ZERO else center)
			FireFx.set_sim(p, &"emit_basis", global_basis.orthonormalized())
	_prev_center = center
	_light.visible = on
	if on:
		_light.light_energy = 1.8 * fire * FireFx.flicker(_t, _seed)
		_light.global_position = center + Vector3(0, flame_extents.y + 0.25, 0)
	# Char toward black as the fuel burns; embers glow while it is burning.
	var charred := 1.0 - fuel
	var glow := fire * (0.55 + 0.45 * FireFx.flicker(_t * 0.7, _seed + 3.0))
	for i in _mats.size():
		var m := _mats[i]
		var wet := 1.0 - 0.4 * clampf(water_kg / (max_water_kg * 0.4), 0.0, 1.0)
		m.albedo_color = _base_colors[i].lerp(char_color, clampf(charred * 1.6, 0.0, 0.92)) * Color(wet, wet, wet)
		m.roughness = lerpf(0.85, 0.35, 1.0 - wet)
		m.emission_enabled = glow > 0.01
		m.emission = ember_color
		m.emission_energy_multiplier = glow * charred * 1.8
