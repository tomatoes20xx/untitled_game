class_name FireFx
extends RefCounted
## Plumbing shared by everything that shows fire: builds flame emitters on
## fire_particles.gdshader + fire_render.gdshader, fire-lit lights, the CPU
## black-body colour, and scorch decals. The fire behaviour itself lives in
## the users (Fireball, FireBurst, FireSprayCast, Flammable).

const PARTICLE_SHADER := preload("res://elements/fire/fire_particles.gdshader")
const RENDER_SHADER := preload("res://elements/fire/fire_render.gdshader")
## Render layers (bit values): 1 world, 2 vfx, 3 first-person hands, 4 props,
## 5 the player's own spell particles (pass through the player's own shield).
const LAYER_WORLD := 1
const LAYER_VFX := 2
const LAYER_PROPS := 8
const LAYER_FRIENDLY_VFX := 16
const MAX_SCORCH := 64

static var _scorch_tex: Texture2D


## A GPU flame emitter. `sim` = fire_particles.gdshader uniforms,
## `look` = fire_render.gdshader uniforms. Particles live in world space.
static func make_flames(sim: Dictionary, amount: int, lifetime: float, look := {}) -> GPUParticles3D:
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
	p.visibility_aabb = AABB(Vector3(-15, -8, -15), Vector3(30, 24, 30))
	p.collision_base_size = 0.06
	p.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	p.layers = LAYER_VFX
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func set_sim(p: GPUParticles3D, key: StringName, value: Variant) -> void:
	(p.process_material as ShaderMaterial).set_shader_parameter(key, value)


## Moves an emitter's spawn point: new particles appear along prev -> pos.
static func move_emitter(p: GPUParticles3D, pos: Vector3, prev: Vector3) -> void:
	var m := p.process_material as ShaderMaterial
	m.set_shader_parameter(&"emit_prev", prev)
	m.set_shader_parameter(&"emit_pos", pos)
	p.global_position = pos   # keeps the visibility box around the fire


static func make_light(temp_k: float, energy: float, light_range: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = blackbody(temp_k)
	l.light_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.light_specular = 0.3
	return l


## Fire flicker: a value around 1 that wanders like real flames.
static func flicker(t: float, seed: float) -> float:
	return 0.82 + 0.1 * sin(t * 13.0 + seed) + 0.06 * sin(t * 23.7 + seed * 2.3) + 0.04 * sin(t * 41.3 + seed * 5.1)


## Colour of a black body at temp_k (same fit as fire_common.gdshaderinc).
static func blackbody(temp_k: float) -> Color:
	var t := clampf(temp_k, 1000.0, 12000.0)
	var t2 := t * t
	var u := (0.860117757 + 1.54118254e-4 * t + 1.28641212e-7 * t2) / (1.0 + 8.42420235e-4 * t + 7.08145163e-7 * t2)
	var v := (0.317398726 + 4.22806245e-5 * t + 4.20481691e-8 * t2) / (1.0 - 2.89741816e-5 * t + 1.61456053e-7 * t2)
	var d := 2.0 * u - 8.0 * v + 4.0
	var x := 3.0 * u / d
	var y := 2.0 * v / d
	var X := x / y
	var Z := (1.0 - x - y) / y
	var r := maxf(3.2404542 * X - 1.5371385 - 0.4985314 * Z, 0.0)
	var g := maxf(-0.9692660 * X + 1.8760108 + 0.0415560 * Z, 0.0)
	var b := maxf(0.0556434 * X - 0.2040259 + 1.0572252 * Z, 0.0)
	var m := maxf(maxf(r, g), maxf(b, 0.0001))
	return Color(r / m, g / m, b / m)


## A burn mark on a surface. Old marks are recycled past MAX_SCORCH.
static func spawn_scorch(parent: Node, pos: Vector3, normal: Vector3, size: float, strength := 1.0) -> Decal:
	if _scorch_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 0.8, 1.0])
		g.colors = PackedColorArray([Color(0.02, 0.015, 0.012, 0.92), Color(0.04, 0.03, 0.025, 0.75),
			Color(0.08, 0.06, 0.05, 0.3), Color(0.1, 0.08, 0.06, 0.0)])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 128
		gt.height = 128
		_scorch_tex = gt
	var marks := parent.get_tree().get_nodes_in_group(&"scorch_mark")
	if marks.size() >= MAX_SCORCH:
		marks[0].queue_free()
	var d := Decal.new()
	d.add_to_group(&"scorch_mark")
	d.texture_albedo = _scorch_tex
	d.size = Vector3(size, 0.4, size)
	d.albedo_mix = clampf(strength, 0.0, 1.0)
	d.normal_fade = 0.3
	d.cull_mask = LAYER_WORLD | LAYER_PROPS
	parent.add_child(d)
	var n := normal.normalized()
	var side := n.cross(Vector3.FORWARD if absf(n.y) > 0.9 else Vector3.UP).normalized()
	var basis := Basis(side, n, side.cross(n)).rotated(n, randf() * TAU)
	d.global_transform = Transform3D(basis, pos)
	return d
