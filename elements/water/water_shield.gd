class_name WaterShield
extends Node3D
## A wall of water standing in front of its caster (Water Shield spell).
##
## Shape: a sheet with a rounded-rectangle outline (half_width x half_height),
## curved around the caster (horizontal curvature radius curve_radius, sides
## bending toward them), standing upright on the ground. It rises out of the
## ground when cast and falls as water when let go.
##
## Physics: it is a body on the "spells" layer (a row of panels following the
## curve) that fireballs, fire spray parcels and water balls hit. Fire that
## touches it is quenched - the water takes its heat (warming, then boiling
## off as steam) - so nothing gets through: no blast, no flames, no heat. As a
## water curtain it also blocks radiant heat (ElementWorld heat panels).
## Wind blows straight through it (wind_through: ripples and spray).
## Enemy flames (GPU particles) collide with it and spread over it; the
## owner's own particles pass. Hits send big ripples across it.
## Local frame: origin at the wall's centre, the sheet spans X (across) and Y
## (up), its front (-Z) faces away from the caster, its sides curve toward +Z.

const SHEET_SHADER := preload("res://elements/water/water_sheet.gdshader")
const MAX_HITS := 6
const PANELS := 7

var half_width := 1.15
var half_height := 1.2
var curve_radius := 2.2
## 0..1 how far the wall has risen; target_open is where it is heading.
var open := 0.0
var target_open := 0.0
var grow_time := 0.3
var body: StaticBody3D

var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _colliders: Array[GPUParticlesCollisionBox3D] = []
var _panels: Array[Transform3D] = []      # local transform of each panel (centre, -Z out)
var _panel_size: Array[Vector2] = []      # full width / height of each panel
var _drips: GPUParticles3D
var _base_mist: GPUParticles3D
var _hits := PackedVector4Array()
var _hit_i := 0
var _t := 0.0
var _steam_cool := 0.0
var _wind_cool := 0.0


func _ready() -> void:
	_build_panels()
	body = StaticBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 0
	body.add_to_group(&"water_shield")
	body.set_meta(&"shield", self)
	add_child(body)
	for i in PANELS:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(_panel_size[i].x * 1.04, _panel_size[i].y, 0.22)
		cs.shape = box
		cs.transform = _panels[i]
		body.add_child(cs)
		# Particle collision: enemy flames splash on the wall; the owner's own
		# particles (friendly layer) pass through.
		var gc := GPUParticlesCollisionBox3D.new()
		gc.size = Vector3(_panel_size[i].x * 1.04, _panel_size[i].y, 0.3)
		gc.cull_mask = 0xFFFFF & ~FireFx.LAYER_FRIENDLY_VFX
		gc.transform = _panels[i]
		add_child(gc)
		_colliders.append(gc)

	_mat = ShaderMaterial.new()
	_mat.shader = SHEET_SHADER
	_mat.set_shader_parameter(&"radius", maxf(half_width, half_height))
	_hits.resize(MAX_HITS)
	_mat.set_shader_parameter(&"hits", _hits)
	_mesh = MeshInstance3D.new()
	_mesh.mesh = _wall_mesh(half_width, half_height, curve_radius)
	_mesh.material_override = _mat
	_mesh.layers = FireFx.LAYER_VFX
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)

	# Water running off its rim, and spray where it meets the ground.
	_drips = WaterFx.make_drops({
		"emit_shape": 3, "rim_only": 1.0, "emit_extents": Vector3(1, 0, 0),
		"emit_dir": Vector3.DOWN, "speed": 0.3, "speed_random": 0.6, "cone_deg": 25.0,
		"gravity_scale": 1.0, "radius_min": 0.0015, "radius_max": 0.005, "life_min": 0.5, "life_max": 1.0,
	}, 110, 1.0)
	add_child(_drips)
	_base_mist = WaterFx.make_drops({
		"emit_shape": 3, "rim_only": 1.0, "rim_bottom": 1.0, "emit_extents": Vector3(1, 0, 0),
		"emit_dir": Vector3.UP, "speed": 0.6, "speed_random": 0.6, "cone_deg": 40.0, "gravity_scale": 1.0,
		"radius_min": 0.00006, "radius_max": 0.00012, "visual_scale": 2200.0, "stretch_k": 0.0,
		"life_min": 0.5, "life_max": 1.0,
	}, 40, 1.0, {"mist": 1.0, "opacity": 0.25})
	add_child(_base_mist)
	_apply_open()


func _process(delta: float) -> void:
	_t += delta
	_steam_cool = maxf(_steam_cool - delta, 0.0)
	_wind_cool = maxf(_wind_cool - delta, 0.0)
	open = move_toward(open, target_open, delta / grow_time)
	_apply_open()
	_mat.set_shader_parameter(&"now", _t)
	# Rim emitters trace the outline (an ellipse in the wall's plane).
	var b := global_basis.orthonormalized()
	var rim := Basis(b.x * half_width, b.y * half_height * open, b.z)
	var base := global_position - b.y * half_height * (1.0 - open)
	for p: GPUParticles3D in [_drips, _base_mist]:
		var m := p.process_material as ShaderMaterial
		m.set_shader_parameter(&"emit_basis", rim)
		m.set_shader_parameter(&"emit_pos", base)
		m.set_shader_parameter(&"emit_prev", base)
		p.global_position = global_position


func _physics_process(_delta: float) -> void:
	if open < 0.5:
		return
	var gt := global_transform
	for i in PANELS:
		var pt := gt * _panels[i]
		ElementWorld.add_heat_panel(pt.origin, pt.basis.z, pt.basis.y, _panel_size[i] * 0.5, self)


func _apply_open() -> void:
	# Rise out of the ground: grow upward from the base.
	var s := maxf(open, 0.001)
	_mesh.scale = Vector3(0.7 + 0.3 * s, s, 1.0)
	_mesh.position.y = -half_height * (1.0 - s)
	_mesh.visible = open > 0.01
	body.collision_layer = 16 if open > 0.5 else 0
	for gc in _colliders:
		gc.visible = open > 0.5
	_drips.emitting = open > 0.6
	_base_mist.emitting = open > 0.3


## Fire spray hit the wall at `pos`: the water takes its heat and the flame
## fizzles out in a quick black puff (rate-limited) blown away from the caster.
func absorb_fire(pos: Vector3, _energy_j: float, strength := 0.5) -> void:
	_ripple(pos, clampf(strength * 1.2, 0.3, 1.2))
	if _steam_cool <= 0.0:
		WaterFx.spawn_fizzle(get_parent(), pos - global_basis.z * 0.12, -global_basis.z, clampf(strength, 0.4, 0.8))
		_steam_cool = 0.1


## A fireball (or any big fire) slammed into the wall at `pos`: a big ripple,
## the fire fizzling out in a quick black puff, water thrown back toward the
## attacker, and the fire's last embers dying in the spray.
func quench_burst(pos: Vector3, strength := 1.0) -> void:
	var out := -global_basis.z
	var parent := get_parent()
	_ripple(pos, 2.6 * strength)
	WaterFx.spawn_fizzle(parent, pos + out * 0.15, out, 1.4 * strength)
	WaterFx.spawn_splash(parent, pos + out * 0.05, out, 1.4 * strength, 4.5)
	var embers := FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.1, 0, 0), "emit_dir": out, "speed": 3.5,
		"speed_random": 0.6, "cone_deg": 75.0, "outward": 2.0, "drag_length": 0.6, "buoyancy": 0.3,
		"turbulence": 3.0, "t_start": 1650.0, "cool_time": 0.12, "life_min": 0.25, "life_max": 0.55,
		"size_start": 0.035, "size_end": 0.05, "stretch_k": 0.6, "stretch_max": 4.0,
	}, int(50 * strength), 0.6, {"intensity": 3.0, "soot_opacity": 0.0})
	embers.one_shot = true
	embers.explosiveness = 0.95
	parent.add_child(embers)
	FireFx.move_emitter(embers, pos + out * 0.08, pos + out * 0.08)
	embers.emitting = true
	WaterFx.free_after(embers, 1.0)


## True if this wall belongs to `c` (its own fire passes it).
func is_friendly_to(c: Caster) -> bool:
	return c != null and c.friendly_bodies().has(body)


## Wind blowing through the wall at `pos` along `dir` at `speed` m/s (air
## goes through a sheet of falling water): ripples spread from where it
## crosses and water is torn off downwind (rate-limited).
func wind_through(pos: Vector3, dir: Vector3, speed: float) -> void:
	if _wind_cool > 0.0 or speed < 3.0:
		return
	_wind_cool = 0.11
	var k := clampf(speed / 30.0, 0.15, 1.0)
	var jitter := (global_basis.x * randf_range(-1.0, 1.0) + global_basis.y * randf_range(-1.0, 1.0)) * 0.25
	_ripple(pos + jitter, 1.4 * k)
	WaterFx.spawn_splash(get_parent(), pos + jitter + dir * 0.12, dir, 0.35 * k, minf(speed * 0.3, 9.0))


## Something watery or solid struck the wall.
func impact(pos: Vector3, strength := 1.0) -> void:
	_ripple(pos, 1.8 * strength)
	WaterFx.spawn_splash(get_parent(), pos, -global_basis.z, 0.8 * strength, 2.5)


## Let go: the water falls out of the air and lands as a puddle.
func collapse() -> void:
	target_open = 0.0
	if open < 0.2:
		return
	var parent := get_parent()
	var b := global_basis.orthonormalized()
	var rain := WaterFx.make_drops({
		"emit_shape": 3, "emit_extents": Vector3(1, 0, 0),
		"emit_basis": Basis(b.x * half_width, b.y * half_height * open, b.z),
		"emit_dir": Vector3.DOWN, "speed": 0.5, "speed_random": 0.6, "cone_deg": 40.0, "gravity_scale": 1.0,
		"radius_min": 0.002, "radius_max": 0.007, "life_min": 0.9, "life_max": 1.5,
	}, 320, 1.5)
	rain.one_shot = true
	rain.explosiveness = 0.85
	parent.add_child(rain)
	var m := rain.process_material as ShaderMaterial
	m.set_shader_parameter(&"emit_pos", global_position)
	m.set_shader_parameter(&"emit_prev", global_position)
	rain.global_position = global_position
	rain.emitting = true
	WaterFx.free_after(rain, 1.8)
	var q := PhysicsRayQueryParameters3D.create(global_position, global_position + Vector3.DOWN * 4.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		WaterFx.spawn_puddle(parent, hit.position, hit.normal, half_width * 2.4)
		ElementWorld.soak_sphere(hit.position, half_width * 1.5, 4.0)


func _ripple(pos: Vector3, strength: float) -> void:
	var l := _mesh.to_local(pos)
	_hits[_hit_i] = Vector4(l.x, l.y, _t, strength)
	_hit_i = (_hit_i + 1) % MAX_HITS
	_mat.set_shader_parameter(&"hits", _hits)


## Outline of the wall: a superellipse |s|^4 + |t|^4 = 1 (a rounded
## rectangle). Returns its radius along direction angle `a`.
static func _outline(a: float) -> float:
	var c := absf(cos(a))
	var s := absf(sin(a))
	return 1.0 / pow(pow(c, 4.0) + pow(s, 4.0), 0.25)


## Local transforms + sizes of the panels the wall is made of (for
## collision and heat blocking): PANELS strips across its width.
func _build_panels() -> void:
	_panels.clear()
	_panel_size.clear()
	var w := 2.0 * half_width / PANELS
	for i in PANELS:
		var u := -half_width + w * (i + 0.5)
		var a := u / curve_radius
		var center := Vector3(curve_radius * sin(a), 0.0, curve_radius * (1.0 - cos(a)))
		var out := Vector3(sin(a), 0.0, -cos(a))
		var basis := Basis(out.cross(Vector3.UP), Vector3.UP, -out)   # x across, y up, -z out
		# Height of the outline at the panel's inner edge.
		var s_edge := minf(absf(u) - w * 0.5, half_width) / half_width
		var h := 2.0 * half_height * pow(maxf(1.0 - pow(maxf(s_edge, 0.0), 4.0), 0.0), 0.25)
		_panels.append(Transform3D(basis, center))
		_panel_size.append(Vector2(w, h))


## The wall's sheet: rounded-rectangle outline, curved around +Z.
## UV = outline coordinates (s, t) mapped to 0..1 (the shader uses them for
## the rim).
static func _wall_mesh(hw: float, hh: float, curv: float) -> ArrayMesh:
	var rings := 30
	var segs := 120
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in rings + 1:
		var rho := float(i) / rings
		for j in segs + 1:
			var ang := TAU * float(j) / segs
			var k := _outline(ang) * rho
			var s := cos(ang) * k
			var t := sin(ang) * k
			var a := s * hw / curv
			verts.append(Vector3(curv * sin(a), t * hh, curv * (1.0 - cos(a))))
			norms.append(Vector3(sin(a), 0.0, -cos(a)))
			uvs.append(Vector2(s, t) * 0.5 + Vector2(0.5, 0.5))
	for i in rings:
		for j in segs:
			var a0 := i * (segs + 1) + j
			var b0 := a0 + segs + 1
			idx.append_array(PackedInt32Array([a0, b0, a0 + 1, a0 + 1, b0, b0 + 1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
