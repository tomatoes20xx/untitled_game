class_name Fireball
extends Projectile
## A ball of burning fuel thrown by the Fireball spell. A real physics body:
## flies on a shallow arc (its hot gas gives it lift, so it feels only part
## of gravity), lights up what it passes, heats it, and bursts (FireBurst) on
## the first thing it touches or when its flight time runs out.
## Water stops it: hitting a water shield or meeting a water ball quenches it
## into a puff of steam - no blast, no heat.
## Wind: it is light, so a gust blows it about; a whirlwind can catch it and
## throw it back (Projectile). While a whirlwind holds it, it is squeezed
## small (it spins right in front of the caster's eyes) and swells back
## once thrown.

var spell: FireballSpell
var _prev := Vector3.ZERO
var _seed := randf() * 40.0
var _core: MeshInstance3D
var _flames: GPUParticles3D
var _light: OmniLight3D
var _squeeze := 1.0              # visual size: SQUEEZED while a whirlwind holds it
var _shown_squeeze := 1.0

const SQUEEZED := 0.35

const CORE_SHADER := preload("res://elements/fire/fireball_core.gdshader")


static func launch(parent: Node, pos: Vector3, velocity: Vector3, s: FireballSpell, c: Caster) -> Fireball:
	var b := Fireball.new()
	b.spell = s
	b.caster = c
	b.heat_tag = c.heat_tag()
	parent.add_child(b)
	b.global_position = pos
	b.linear_velocity = velocity
	b._prev = pos
	for f in c.friendly_bodies():
		if is_instance_valid(f):
			b.add_collision_exception_with(f)
	return b


func _ready() -> void:
	add_to_group(&"fireball")
	add_to_group(&"projectile")
	mass = 0.4
	gravity_scale = spell.gravity_scale
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.05
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	collision_layer = LAYER              # spells
	collision_mask = MASK                # world, player, enemies, props, spells (water)
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = spell.radius * 0.8
	shape.shape = sphere
	add_child(shape)

	_core = MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = spell.radius * 0.6
	mesh.height = spell.radius * 1.2
	mesh.radial_segments = 24
	mesh.rings = 12
	var mat := ShaderMaterial.new()
	mat.shader = CORE_SHADER
	mesh.material = mat
	_core.mesh = mesh
	_core.layers = caster.vfx_layer()
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_core)

	var r := spell.radius
	_flames = FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(r * 0.8, 0, 0), "emit_dir": Vector3.UP, "speed": 0.4,
		"speed_random": 0.5, "cone_deg": 60.0, "outward": 0.7, "drag_length": 1.2, "buoyancy": 0.9,
		"turbulence": 2.0, "t_start": 1800.0, "cool_time": 0.22, "burn_frac": 0.25, "life_min": 0.2, "life_max": 0.45,
		"size_start": r * 1.4, "size_end": r * 2.6, "stretch_max": 0.6,
	}, 160, 0.45, {"intensity": 3.0, "soot_opacity": 0.3})
	_flames.layers = caster.vfx_layer()
	add_child(_flames)
	_flames.emitting = true
	_light = FireFx.make_light(1800.0, 3.2, 8.0)
	add_child(_light)


func _process(delta: float) -> void:
	if _done:
		return
	var p := global_position
	FireFx.move_emitter(_flames, p, _prev)
	_prev = p
	_light.global_position = p
	_squeeze = move_toward(_squeeze, SQUEEZED if caught else 1.0, delta * (10.0 if caught else 2.2))
	if _squeeze != _shown_squeeze:
		_shown_squeeze = _squeeze
		var r := spell.radius * _squeeze
		FireFx.set_sim(_flames, &"size_start", r * 1.4)
		FireFx.set_sim(_flames, &"size_end", r * 2.6)
		FireFx.set_sim(_flames, &"emit_extents", Vector3(r * 0.8, 0, 0))
		# Squeezed: a shorter, thinner trail of flame (it whirls close to the eyes).
		var k := inverse_lerp(SQUEEZED, 1.0, _squeeze)
		FireFx.set_sim(_flames, &"life_min", lerpf(0.1, 0.2, k))
		FireFx.set_sim(_flames, &"life_max", lerpf(0.2, 0.45, k))
		_flames.amount_ratio = lerpf(0.4, 1.0, k)
	_light.light_energy = 3.2 * FireFx.flicker(_age * 1.3, _seed) * (0.4 + 0.6 * _squeeze)
	_core.global_basis = Basis().scaled(Vector3.ONE * _squeeze)   # don't tumble with the physics body


func _physics_process(delta: float) -> void:
	if _done:
		return
	ElementWorld.add_heat_source(global_position, spell.radius * 2.0, 120000.0, heat_tag)
	if caught:
		return
	_age += delta
	if _age > spell.max_flight_time:
		_explode(global_position, Vector3.UP)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _done or caught or state.get_contact_count() == 0:
		return
	_done = true
	var pos := state.get_contact_local_position(0)
	var n := state.get_contact_local_normal(0)
	var hit := state.get_contact_collider_object(0)
	if hit is Node and (hit as Node).is_in_group(&"water_shield"):
		_hit_shield.call_deferred(pos, (hit as Node).get_meta(&"shield"))
	elif hit is WaterBall:
		(hit as WaterBall).hit_by_fire()
		quench.call_deferred()
	else:
		_explode.call_deferred(pos, n)


## Put out by water: a puff of steam, no blast.
func quench() -> void:
	_done = true
	WaterFx.spawn_steam(get_parent(), global_position, 1.0)
	_finish()


func _hit_shield(pos: Vector3, shield: WaterShield) -> void:
	shield.quench_burst(pos, 1.0)
	_done = true
	_finish()


func _explode(pos: Vector3, normal: Vector3) -> void:
	_done = true
	FireBurst.spawn(get_parent(), pos + normal * 0.05, normal, spell.blast_energy_j, spell.blast_impulse,
		spell.blast_radius, spell.patch_time, heat_tag)
	_finish()


func attack_spell() -> Spell:
	return spell


func detonate() -> void:
	if _done:
		return
	_done = true
	var v := linear_velocity
	_explode.call_deferred(global_position, -v.normalized() if v.length() > 0.1 else Vector3.UP)


func _on_claimed() -> void:
	if _core:
		_core.layers = caster.vfx_layer()
		_flames.layers = caster.vfx_layer()


## Let the trail finish, then go.
func _finish() -> void:
	_core.visible = false
	_light.visible = false
	_flames.emitting = false
	set_deferred(&"freeze", true)
	set_deferred(&"collision_layer", 0)
	set_deferred(&"collision_mask", 0)
	get_tree().create_timer(0.6).timeout.connect(queue_free)
