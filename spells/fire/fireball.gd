class_name Fireball
extends RigidBody3D
## A ball of burning fuel thrown by the Fireball spell. A real physics body:
## flies on a shallow arc (its hot gas gives it lift, so it feels only part
## of gravity), lights up what it passes, heats it, and bursts (FireBurst) on
## the first thing it touches or when its flight time runs out.

var spell: FireballSpell
var _age := 0.0
var _done := false
var _prev := Vector3.ZERO
var _seed := randf() * 40.0
var _core: MeshInstance3D
var _flames: GPUParticles3D
var _light: OmniLight3D

const CORE_SHADER := preload("res://elements/fire/fireball_core.gdshader")


static func launch(parent: Node, pos: Vector3, velocity: Vector3, s: FireballSpell,
		ignore: CollisionObject3D = null) -> Fireball:
	var b := Fireball.new()
	b.spell = s
	parent.add_child(b)
	b.global_position = pos
	b.linear_velocity = velocity
	b._prev = pos
	if ignore:
		b.add_collision_exception_with(ignore)
	return b


func _ready() -> void:
	mass = 0.4
	gravity_scale = spell.gravity_scale
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.05
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	collision_layer = 16           # spells
	collision_mask = 1 | 8         # world, props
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
	_core.layers = FireFx.LAYER_VFX
	_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_core)

	var r := spell.radius
	_flames = FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(r * 0.8, 0, 0), "emit_dir": Vector3.UP, "speed": 0.4,
		"speed_random": 0.5, "cone_deg": 60.0, "outward": 0.7, "drag_length": 1.2, "buoyancy": 0.9,
		"turbulence": 2.0, "t_start": 1800.0, "cool_time": 0.22, "burn_frac": 0.25, "life_min": 0.2, "life_max": 0.45,
		"size_start": r * 1.4, "size_end": r * 2.6, "stretch_max": 0.6,
	}, 160, 0.45, {"intensity": 3.0, "soot_opacity": 0.3})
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
	_light.light_energy = 3.2 * FireFx.flicker(_age * 1.3, _seed)
	_core.global_basis = Basis()   # don't tumble with the physics body


func _physics_process(delta: float) -> void:
	if _done:
		return
	_age += delta
	ElementWorld.add_heat_source(global_position, spell.radius * 2.0, 120000.0)
	if _age > spell.max_flight_time:
		_explode(global_position, Vector3.UP)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _done or state.get_contact_count() == 0:
		return
	var pos := state.get_contact_local_position(0)
	var n := state.get_contact_local_normal(0)
	_explode.call_deferred(pos, n)
	_done = true


func _explode(pos: Vector3, normal: Vector3) -> void:
	_done = true
	FireBurst.spawn(get_parent(), pos + normal * 0.05, normal, spell.blast_energy_j, spell.blast_impulse,
		spell.blast_radius, spell.patch_time)
	# Let the trail finish, then go.
	_core.visible = false
	_light.visible = false
	_flames.emitting = false
	set_deferred(&"freeze", true)
	set_deferred(&"collision_layer", 0)
	set_deferred(&"collision_mask", 0)
	get_tree().create_timer(0.6).timeout.connect(queue_free)
