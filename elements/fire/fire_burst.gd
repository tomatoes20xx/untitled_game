class_name FireBurst
extends Node3D
## A fire explosion (a fireball hitting something): a ball of burning gas
## thrown outward that rises and turns to smoke, a light flash, a blast that
## shoves nearby physics props, an instant heat release that can ignite
## flammables, a short-lived burning patch where it hit, and a scorch mark.

var energy_j := 900000.0
var impulse := 12.0
var blast_radius := 3.5
var patch_time := 3.0
var patch_power_w := 90000.0
var normal := Vector3.UP
## Heat tag of whoever threw it (its heat never burns them).
var tag := 0

var _t := 0.0
var _flash: OmniLight3D
var _patch: GPUParticles3D
var _patch_light: OmniLight3D
var _has_patch := false
var _seed := randf() * 50.0


static func spawn(parent: Node, pos: Vector3, hit_normal: Vector3, energy: float, push: float,
		radius: float, patch_seconds: float, heat_tag := 0) -> FireBurst:
	var b := FireBurst.new()
	b.tag = heat_tag
	b.energy_j = energy
	b.impulse = push
	b.blast_radius = radius
	b.patch_time = patch_seconds
	b.normal = hit_normal.normalized() if hit_normal.length() > 0.01 else Vector3.UP
	parent.add_child(b)
	b.global_position = pos
	b._go()
	return b


func _go() -> void:
	var pos := global_position
	var flames := FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.22, 0, 0), "emit_dir": normal, "speed": 4.5,
		"speed_random": 0.5, "cone_deg": 75.0, "outward": 2.5, "drag_length": 0.7, "buoyancy": 1.3,
		"turbulence": 4.0, "t_start": 1950.0, "cool_time": 0.32, "burn_frac": 0.3, "life_min": 0.45, "life_max": 1.05,
		"size_start": 0.3, "size_end": 1.25,
	}, 130, 1.1, {"intensity": 2.0, "soot_opacity": 0.4, "flame_occlusion": 0.25})
	var smoke := FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.3, 0, 0), "emit_dir": normal, "speed": 1.6,
		"speed_random": 0.5, "cone_deg": 70.0, "outward": 1.2, "drag_length": 1.2, "buoyancy": 1.4,
		"turbulence": 1.5, "t_start": 680.0, "cool_time": 2.5, "life_min": 1.8, "life_max": 3.2,
		"size_start": 0.6, "size_end": 2.2,
	}, 36, 3.2, {"soot_opacity": 0.4, "wispiness": 0.45})
	for p: GPUParticles3D in [flames, smoke]:
		p.one_shot = true
		p.explosiveness = 0.92
		add_child(p)
		FireFx.move_emitter(p, pos, pos)
		p.emitting = true
	_flash = FireFx.make_light(1900.0, 6.0, 7.0)
	add_child(_flash)
	_flash.global_position = pos + normal * 0.4

	# Heat: everything around gets its share of the released energy.
	ElementWorld.deposit_heat(pos, energy_j, 8.0, tag)
	# Blast: shove physics props and enemies away from the impact.
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = blast_radius
	q.shape = s
	q.transform = Transform3D(Basis(), pos)
	q.collision_mask = 8 | 4   # props, enemies
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 32):
		var node := hit.collider as Node3D
		if node == null:
			continue
		var to := node.global_position - pos
		var d := maxf(to.length(), 0.05)
		var k := pow(clampf(1.0 - d / blast_radius, 0.0, 1.0), 1.5)
		var dir := (to / d + normal * 0.35).normalized()
		if node is RigidBody3D:
			var off := Vector3(randf_range(-0.1, 0.1), randf_range(-0.1, 0.1), randf_range(-0.1, 0.1))
			(node as RigidBody3D).apply_impulse(dir * impulse * k, off)
		elif node.has_method(&"knockback"):
			node.knockback(dir * impulse * k, tag)
	FireFx.spawn_scorch(get_parent(), pos, normal, 1.5)
	# Smoke rises from the fire after the flash, not inside it.
	smoke.emitting = false
	get_tree().create_timer(0.3).timeout.connect(func() -> void: smoke.emitting = true)
	# Burning patch where it landed (only on floors and gentle slopes).
	_has_patch = normal.y > 0.5 and patch_time > 0.0
	if _has_patch:
		_patch = FireFx.make_flames({
			"emit_shape": 3, "emit_extents": Vector3(0.32, 0, 0), "emit_dir": Vector3.UP, "speed": 0.45,
			"speed_random": 0.5, "cone_deg": 20.0, "drag_length": 2.5, "buoyancy": 1.0, "turbulence": 2.5,
			"t_start": 1450.0, "cool_time": 0.4, "burn_frac": 0.35, "life_min": 0.4, "life_max": 0.8,
			"size_start": 0.18, "size_end": 0.5,
		}, 60, 0.8, {"intensity": 2.6, "soot_opacity": 0.25})
		add_child(_patch)
		FireFx.move_emitter(_patch, pos + normal * 0.03, pos + normal * 0.03)
		_patch.emitting = true
		_patch_light = FireFx.make_light(1750.0, 1.2, 3.5)
		add_child(_patch_light)
		_patch_light.global_position = pos + normal * 0.4


func _process(delta: float) -> void:
	_t += delta
	_flash.light_energy = 6.0 * exp(-_t / 0.16)
	if _has_patch:
		var left := clampf((patch_time - _t) / 1.0, 0.0, 1.0)
		_patch.amount_ratio = maxf(left, 0.01)
		_patch.emitting = left > 0.0
		_patch_light.light_energy = 1.2 * left * FireFx.flicker(_t, _seed)
	if _t > maxf(patch_time, 0.0) + 3.5:
		queue_free()


func _physics_process(_delta: float) -> void:
	if _has_patch and _t < patch_time:
		ElementWorld.add_heat_source(global_position + normal * 0.2, 0.4, patch_power_w, tag)
