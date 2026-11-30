class_name WaterFx
extends RefCounted
## Plumbing shared by everything that shows water: builds drop emitters on
## water_particles.gdshader + water_render.gdshader, splashes, puddles, and
## steam (hot water vapour: it uses the hot-gas simulation of
## fire_particles.gdshader, drawn as white vapour instead of glowing gas).

const PARTICLE_SHADER := preload("res://elements/water/water_particles.gdshader")
const RENDER_SHADER := preload("res://elements/water/water_render.gdshader")
const BLOB_SHADER := preload("res://elements/water/water_blob.gdshader")
const MAX_PUDDLES := 40

static var _puddle_tex: Texture2D


## A GPU drop emitter. `sim` = water_particles.gdshader uniforms,
## `look` = water_render.gdshader uniforms. Particles live in world space.
static func make_drops(sim: Dictionary, amount: int, lifetime: float, look := {}) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ShaderMaterial.new()
	pm.shader = PARTICLE_SHADER
	for k: String in sim:
		pm.set_shader_parameter(k, sim[k])
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var rm := ShaderMaterial.new()
	rm.shader = RENDER_SHADER
	for k: String in look:
		rm.set_shader_parameter(k, look[k])
	quad.material = rm
	p.draw_pass_1 = quad
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = false
	p.fixed_fps = 0
	p.interpolate = false
	p.visibility_aabb = AABB(Vector3(-12, -8, -12), Vector3(24, 18, 24))
	p.collision_base_size = 0.02
	p.layers = FireFx.LAYER_VFX
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## A wobbling, refracting water blob mesh of radius `r`.
static func make_blob(r: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 28
	mesh.rings = 14
	var mat := ShaderMaterial.new()
	mat.shader = BLOB_SHADER
	mat.set_shader_parameter(&"seed", randf() * 10.0)
	mesh.material = mat
	mi.mesh = mesh
	mi.layers = FireFx.LAYER_VFX
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Frees `node` after `seconds`.
static func free_after(node: Node, seconds: float) -> void:
	node.get_tree().create_timer(seconds).timeout.connect(node.queue_free)


## A splash of `water_kg` of water hitting a surface (normal = surface normal):
## a crown of drops thrown out of the surface plus a puff of fine mist.
static func spawn_splash(parent: Node, pos: Vector3, normal: Vector3, water_kg: float, speed := 4.0) -> Node3D:
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var amount := int(clampf(water_kg * 45.0, 30.0, 260.0))
	var drops := make_drops({
		"emit_shape": 2, "emit_extents": Vector3(0.12, 0, 0), "emit_dir": n, "speed": speed,
		"speed_random": 0.55, "cone_deg": 10.0, "gravity_scale": 1.0, "radius_min": 0.0015,
		"radius_max": 0.006, "life_min": 0.6, "life_max": 1.3,
	}, amount, 1.3)
	var mist := make_drops({
		"emit_shape": 2, "emit_extents": Vector3(0.15, 0, 0), "emit_dir": n, "speed": speed * 0.6,
		"speed_random": 0.5, "cone_deg": 20.0, "gravity_scale": 1.0, "radius_min": 0.00006,
		"radius_max": 0.00012, "visual_scale": 2500.0, "stretch_k": 0.0, "life_min": 0.5, "life_max": 1.1,
	}, int(amount * 0.25), 1.1, {"mist": 1.0, "opacity": 0.4})
	for p: GPUParticles3D in [drops, mist]:
		p.one_shot = true
		p.explosiveness = 0.9
		root.add_child(p)
		var m := p.process_material as ShaderMaterial
		m.set_shader_parameter(&"emit_pos", pos)
		m.set_shader_parameter(&"emit_prev", pos)
		p.emitting = true
	free_after(root, 2.0)
	return root


## Steam: hot water vapour from water meeting fire. It rises (it is hot gas,
## so the hot-gas simulation of fire_particles.gdshader applies), spreads,
## and fades as it cools and mixes. `strength` ~ 1 for a fireball quenched.
static func spawn_steam(parent: Node, pos: Vector3, strength := 1.0) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var s := clampf(strength, 0.2, 3.0)
	var p := FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.12 * s, 0, 0), "emit_dir": Vector3.UP, "speed": 1.2,
		"speed_random": 0.5, "cone_deg": 50.0, "outward": 1.4 * s, "drag_length": 0.9, "buoyancy": 1.5,
		"turbulence": 1.8, "t_start": 520.0, "cool_time": 1.0, "life_min": 0.7, "life_max": 1.7,
		"size_start": 0.22 * s, "size_end": 1.0 * s, "stretch_max": 0.4,
	}, int(24 * s) + 6, 1.7, {"intensity": 0.0, "soot_color": Color(0.9, 0.93, 0.96), "soot_opacity": 0.55,
		"soot_age_start": 0.0, "soot_age_full": 0.1, "flame_occlusion": 0.0, "wispiness": 0.5})
	p.one_shot = true
	p.explosiveness = 0.85
	root.add_child(p)
	FireFx.move_emitter(p, pos, pos)
	p.emitting = true
	free_after(root, 2.2)
	return root


## Fire put out against water (the water shield): a quick puff of black soot
## from the quenched flame, thrown out along `dir` (away from the defender)
## and gone in about half a second, so it never blocks the view for long.
static func spawn_fizzle(parent: Node, pos: Vector3, dir: Vector3, strength := 1.0) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = pos
	var s := clampf(strength, 0.3, 2.0)
	var p := FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.08 * s, 0, 0), "emit_dir": dir, "speed": 1.6,
		"speed_random": 0.5, "cone_deg": 55.0, "outward": 1.0 * s, "drag_length": 0.8, "buoyancy": 0.8,
		"turbulence": 2.0, "t_start": 600.0, "cool_time": 0.6, "life_min": 0.25, "life_max": 0.55,
		"size_start": 0.12 * s, "size_end": 0.5 * s, "stretch_max": 0.3,
	}, int(14 * s) + 4, 0.6, {"intensity": 0.0, "soot_color": Color(0.015, 0.013, 0.012), "soot_opacity": 0.7,
		"soot_age_start": 0.0, "soot_age_full": 0.15, "flame_occlusion": 0.0, "wispiness": 0.5})
	p.one_shot = true
	p.explosiveness = 0.9
	root.add_child(p)
	FireFx.move_emitter(p, pos, pos)
	p.emitting = true
	free_after(root, 0.9)
	return root


## A wet patch on a surface that dries (fades) over `dry_time` seconds.
static func spawn_puddle(parent: Node, pos: Vector3, normal: Vector3, size: float, dry_time := 14.0) -> Decal:
	if _puddle_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.55, 0.85, 1.0])
		g.colors = PackedColorArray([Color(0.12, 0.14, 0.17, 0.55), Color(0.13, 0.15, 0.18, 0.45),
			Color(0.15, 0.17, 0.2, 0.18), Color(0.2, 0.2, 0.22, 0.0)])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 128
		gt.height = 128
		_puddle_tex = gt
	var all := parent.get_tree().get_nodes_in_group(&"puddle")
	if all.size() >= MAX_PUDDLES:
		all[0].queue_free()
	var d := Decal.new()
	d.add_to_group(&"puddle")
	d.texture_albedo = _puddle_tex
	d.size = Vector3(size, 0.4, size * randf_range(0.75, 1.0))
	d.normal_fade = 0.3
	d.cull_mask = FireFx.LAYER_WORLD | FireFx.LAYER_PROPS
	parent.add_child(d)
	var n := normal.normalized()
	var side := n.cross(Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP).normalized()
	d.global_transform = Transform3D(Basis(side, n, side.cross(n)).rotated(n, randf() * TAU), pos)
	var tw := d.create_tween()
	tw.tween_interval(dry_time * 0.4)
	tw.tween_property(d, "albedo_mix", 0.0, dry_time * 0.6)
	tw.tween_callback(d.queue_free)
	return d
