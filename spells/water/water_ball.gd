class_name WaterBall
extends Projectile
## A ball of water held together until it hits something. A real physics
## body with the mass of its water (a 10 cm-radius ball is ~4 kg), so when
## it hits a prop the physics engine hands over its momentum and shoves it.
## It falls under full gravity, wobbles, drips, and splashes on impact:
## drops + mist, a puddle, and everything within splash_radius gets soaked
## (cools down, wet surfaces resist fire, fires go out in a burst of steam).
## A fireball it meets is quenched.
## Hitting a living thing (Health) hurts it by the ball's momentum and
## knocks it back - off its feet if the spell knocks_down (an enemy's cast
## is interrupted). A water shield takes it in: the water joins the sheet.
## Wind hardly moves it, and it is too heavy for a whirlwind to hold: it
## punches straight through a Deflect (on_deflect PASS).

## HP of damage per N*s of momentum a hit carries (a full-speed ball ~14).
const IMPACT_DAMAGE_PER_NS := 0.2

var spell: WaterBallSpell
var _prev := Vector3.ZERO
var _vel := Vector3.ZERO          # velocity before this tick's contacts
var _blob: MeshInstance3D
var _trail: GPUParticles3D


static func launch(parent: Node, pos: Vector3, velocity: Vector3, s: WaterBallSpell, c: Caster) -> WaterBall:
	var b := WaterBall.new()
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
	add_to_group(&"water_ball")
	add_to_group(&"projectile")
	mass = spell.water_kg()
	gravity_scale = spell.gravity_scale
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.02
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 4
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.0
	pm.friction = 0.6
	physics_material_override = pm
	collision_layer = LAYER              # spells
	collision_mask = MASK                # world, player, enemies, props, spells (fireballs, shields)
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = spell.radius
	shape.shape = sphere
	add_child(shape)
	_blob = WaterFx.make_blob(spell.radius)
	add_child(_blob)
	_trail = WaterFx.make_drops({
		"emit_shape": 1, "emit_extents": Vector3(spell.radius * 0.8, 0, 0), "emit_dir": Vector3.UP,
		"speed": 0.25, "speed_random": 0.6, "cone_deg": 60.0, "gravity_scale": 1.0, "radius_min": 0.0015,
		"radius_max": 0.004, "life_min": 0.4, "life_max": 0.8,
	}, 50, 0.8)
	_trail.layers = caster.vfx_layer()
	add_child(_trail)
	_trail.emitting = true


func _process(_delta: float) -> void:
	if _done:
		return
	var p := global_position
	var m := _trail.process_material as ShaderMaterial
	m.set_shader_parameter(&"emit_prev", _prev)
	m.set_shader_parameter(&"emit_pos", p)
	_trail.global_position = p
	_prev = p
	_blob.global_basis = Basis()


func _physics_process(delta: float) -> void:
	if _done or caught:
		return
	_age += delta
	_vel = linear_velocity
	if _age > spell.max_flight_time:
		_splash(global_position, Vector3.UP, null)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _done or caught or state.get_contact_count() == 0:
		return
	_done = true
	_splash.call_deferred(state.get_contact_local_position(0), state.get_contact_local_normal(0),
		state.get_contact_collider_object(0))


func attack_spell() -> Spell:
	return spell


func detonate() -> void:
	if _done:
		return
	_done = true
	var v := linear_velocity
	_splash.call_deferred(global_position, -v.normalized() if v.length() > 0.1 else Vector3.UP, null)


func _on_claimed() -> void:
	if _trail:
		_trail.layers = caster.vfx_layer()


## Called by a fireball that runs into this ball.
func hit_by_fire() -> void:
	if not _done:
		_done = true
		_splash.call_deferred(global_position, -linear_velocity.normalized(), null)


func _splash(pos: Vector3, normal: Vector3, hit: Object) -> void:
	_done = true
	var parent := get_parent()
	var kg := spell.water_kg()
	if hit is Fireball:
		(hit as Fireball).quench()
	var hp := Health.of(hit)
	if hp:
		var momentum := _vel * kg
		hp.damage(momentum.length() * IMPACT_DAMAGE_PER_NS, &"impact", pos)
		if hit.has_method(&"knockback"):
			hit.knockback(momentum, heat_tag, spell.knocks_down)
	if hit is StaticBody3D and (hit as Node).is_in_group(&"water_shield"):
		var shield: WaterShield = (hit as Node).get_meta(&"shield")
		shield.impact(pos, 1.0)          # the water joins the sheet
	else:
		WaterFx.spawn_splash(parent, pos, normal, kg, spell.splash_speed)
		var put_out := ElementWorld.soak_sphere(pos, spell.splash_radius, kg)
		if put_out > 0:
			WaterFx.spawn_steam(parent, pos + Vector3.UP * 0.3, 1.0 + put_out * 0.5)
		# A wet patch where it landed (under it if it hit a wall).
		var q := PhysicsRayQueryParameters3D.create(pos + normal * 0.1, pos + normal * 0.1 + Vector3.DOWN * 3.0, 1)
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(q)
		if floor_hit:
			WaterFx.spawn_puddle(parent, floor_hit.position, floor_hit.normal, randf_range(1.2, 1.7))
	_blob.visible = false
	_trail.emitting = false
	set_deferred(&"freeze", true)
	set_deferred(&"collision_layer", 0)
	set_deferred(&"collision_mask", 0)
	get_tree().create_timer(0.9).timeout.connect(queue_free)
