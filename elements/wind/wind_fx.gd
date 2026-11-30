class_name WindFx
extends RefCounted
## Plumbing for showing wind: builds wisp emitters on wind_particles.gdshader
## + wind_render.gdshader. The wind's behaviour lives in its users
## (WindGustCast, WindDeflectCast) and its physics in Wind / ElementWorld.

const PARTICLE_SHADER := preload("res://elements/wind/wind_particles.gdshader")
const RENDER_SHADER := preload("res://elements/wind/wind_render.gdshader")


## A GPU wisp emitter. `sim` = wind_particles.gdshader uniforms (mode 0 jet,
## 1 vortex), `look` = wind_render.gdshader uniforms. A vortex wants
## local_coords (the emitter is moved with the hand).
static func make_wisps(sim: Dictionary, amount: int, lifetime: float, look := {}) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ShaderMaterial.new()
	pm.shader = PARTICLE_SHADER
	for k: String in sim:
		pm.set_shader_parameter(k, sim[k])
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.subdivide_depth = 8
	var rm := ShaderMaterial.new()
	rm.shader = RENDER_SHADER
	for k: String in look:
		rm.set_shader_parameter(k, look[k])
	quad.material = rm
	p.draw_pass_1 = quad
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = int(sim.get("mode", 0)) == 1
	p.fixed_fps = 0
	p.interpolate = false
	p.visibility_aabb = AABB(Vector3(-20, -12, -20), Vector3(40, 30, 40))
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	p.layers = FireFx.LAYER_VFX
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func set_sim(p: GPUParticles3D, key: StringName, value: Variant) -> void:
	(p.process_material as ShaderMaterial).set_shader_parameter(key, value)


## A one-off puff of wind along `dir` from `pos` (a throw, a burst).
static func spawn_puff(parent: Node, pos: Vector3, dir: Vector3, speed := 18.0, amount := 40, layer := FireFx.LAYER_VFX) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var p := make_wisps({
		"mode": 0, "emit_pos": pos, "emit_prev": pos, "emit_dir": dir, "nozzle_radius": 0.08,
		"speed": speed, "core_length": 1.2, "spread_deg": 14.0, "reach": 6.0, "eddy": 40.0,
		"life_min": 0.25, "life_max": 0.45, "streak_time": 0.03, "streak_len": Vector2(0.08, 0.7),
		"width_start": 0.01, "width_grow": 0.006,
	}, amount, 0.45, {"opacity": 0.45})
	p.one_shot = true
	p.explosiveness = 0.9
	p.layers = layer
	root.add_child(p)
	p.emitting = true
	root.get_tree().create_timer(0.8).timeout.connect(root.queue_free)
	return root
