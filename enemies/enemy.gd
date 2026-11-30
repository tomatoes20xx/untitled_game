class_name Enemy
extends CharacterBody3D
## Placeholder enemy: a hooded fire-caster (robe, head with glowing eyes, a
## fire orb floating at its right hand). It keeps its distance from the
## player - strafing, backing off when they come too close, closing in when
## they are far, never straying more than `leash` m from where it was placed -
## and casts its `spell` at the player whenever it can see them, through the
## same spell system the player uses (an EnemyCaster): a FLICK spell is
## thrown (a fireball, a water ball), a PALM spell is held for burst_time (a
## gust, a fire spray). Before each throw or burst the orb swells and
## brightens for `charge_time`: that is the tell to dodge or raise the right
## defence (the spell's on_deflect / shield_blocks decide which works).
##
## Health: the player's fire hurts it (BodyHeat: blasts, flames, radiant
## heat; it smoulders while burnt), water balls hit it and knock it down
## (KNOCKDOWN_TIME on the ground), which also breaks its charge. At 0 HP it
## collapses and is gone a few seconds later.
##
## SIZE scales the whole body: its mass goes with the volume (size^3), the
## area the wind catches with size^2. Wind (ElementWorld air jets ->
## apply_wind) has to beat its grip (grip x its weight) before it moves at
## all; then it is off its feet - it can't walk or cast, slides with
## friction or flies - until it slows down again. So a gust bowls a small
## one over from far away, shoves a person-sized one up close and barely
## budges a big one. Slamming into a wall or the ground hard while blown
## about hurts. Enemies are one team: their fireballs pass through each
## other and never burn each other.
## Enemy.active switches every enemy's attacks (T in game).

signal defeated

static var active := true

@export var max_hp := 100.0
## Body size: 1 = person-sized (1.8 m), 0.7 = a small one, 1.5 = a brute.
@export_range(0.4, 2.5, 0.05) var size := 1.0
@export var spell: Spell = preload("res://enemies/enemy_fireball.tres")
## Seconds between throws (randomised +-25 %).
@export var interval := 5.0
## The tell: seconds the orb charges before a throw.
@export var charge_time := 0.8
## PALM spells (gust, fire spray): seconds it keeps the spell going after
## each charge.
@export var burst_time := 1.2
@export var sight_range := 45.0
## It tries to stay between these distances (m) from the player.
@export var keep_distance := Vector2(8.0, 20.0)
@export var move_speed := 2.4
## How far (m) it roams from where it was placed (0 = holds its spot).
@export var leash := 5.0
## Mass (kg) at size 1 (scales with size^3): what wind and blows have to move.
@export var knockback_mass := 35.0
## Friction of its feet: wind has to push harder than grip x its weight
## to move it.
@export var grip := 0.5
@export var robe_color := Color(0.22, 0.15, 0.16)
@export var eye_color := Color(1.0, 0.45, 0.1)

const HEIGHT := 1.8
const RADIUS := 0.32
const CHEST := 1.2
const MUZZLE := Vector3(0.36, 1.3, -0.44)
const BAR_HEIGHT := 2.2
## Seconds it keeps fighting after losing sight of the player.
const MEMORY := 3.0
## Hitting something faster than this (m/s) while blown about hurts:
## SLAM_HP_PER_MS HP for every m/s above it.
const SLAM_SAFE_SPEED := 5.0
const SLAM_HP_PER_MS := 4.0
## Strong wind also lifts a body a little (share of the force beyond its grip).
const WIND_LIFT := 0.2
## Falling this far below the level kills it.
const KILL_Y := -30.0
## Seconds on the ground after a blow that knocks down (a water ball).
const KNOCKDOWN_TIME := 1.0

var health: Health
var heat: BodyHeat
var caster: EnemyCaster
## 0..1 the orb's charge before a throw (the caster's flick wind-up).
var charge := 0.0
var cast_blend := 1.0
var dead := false
## kg (knockback_mass * size^3).
var mass := 35.0

var _cast: SpellCast
var _ending: Array[SpellCast] = []
var _timer := 0.0
var _home := Vector3.ZERO
var _yaw := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _wander := Vector3.ZERO
var _wander_t := 0.0
var _sees := false
var _unseen_t := 1e9
var _target := Vector3.ZERO
var _player: CharacterBody3D
var _player_hp: Health
var _stagger := 0.0
var _flash := 0.0
var _lag := 1.0
var _t := randf() * 10.0
var _wind := Vector3.ZERO       # wind force gathered for this tick (N)
var _blown := 0.0               # > 0: off its feet (s left once it slows down)
var _down := 0.0                # > 0: knocked down by a blow (s left on the ground)
var _down_k := 0.0              # 0..1 how far the body has toppled (looks)
var _burst := 0.0               # PALM spells: s left of the current burst
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var _visual: Node3D
var _robe_mat: StandardMaterial3D
var _eye_mat: StandardMaterial3D
var _orb: MeshInstance3D
var _orb_mat: StandardMaterial3D
var _light: OmniLight3D
var _bar: MeshInstance3D
var _bar_mat: ShaderMaterial
var _flames: GPUParticles3D
var _flames_prev := Vector3.ZERO

const BAR_SHADER := preload("res://enemies/health_bar.gdshader")


func _ready() -> void:
	add_to_group(&"enemy")
	collision_layer = 4                 # enemies
	collision_mask = 1 | 2 | 4 | 8      # world, player, enemies, props
	_home = global_position
	_yaw = global_rotation.y
	rotation = Vector3.ZERO             # the body stays upright; the visual turns
	_wander = _home
	mass = knockback_mass * size * size * size
	health = Health.new()
	health.name = "Health"
	health.max_hp = max_hp
	add_child(health)
	health.damaged.connect(_on_damaged)
	health.died.connect(_die)
	caster = EnemyCaster.new()
	caster.name = "Caster"
	caster.enemy = self
	add_child(caster)
	heat = BodyHeat.new()
	heat.name = "Heat"
	heat.position = Vector3(0, CHEST * size, 0)
	heat.area *= size * size
	heat.hit_energy = 30000.0         # flames hurt it faster than they hurt the player
	add_child(heat)
	_build()
	_timer = 3.0 + randf() * 4.0    # first throw: give the player time to look around


# --- Body ----------------------------------------------------------------------

func _build() -> void:
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS * size
	cap.height = HEIGHT * size
	shape.shape = cap
	shape.position.y = HEIGHT * size * 0.5
	add_child(shape)

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_visual.scale = Vector3.ONE * size
	_visual.rotation.y = _yaw
	_robe_mat = StandardMaterial3D.new()
	_robe_mat.albedo_color = robe_color
	_robe_mat.roughness = 0.92
	_robe_mat.emission_enabled = true
	_robe_mat.emission = Color(1.0, 0.3, 0.12)
	_robe_mat.emission_energy_multiplier = 0.0
	var robe := CylinderMesh.new()
	robe.top_radius = 0.17
	robe.bottom_radius = 0.36
	robe.height = 1.4
	robe.radial_segments = 20
	_part(robe, _robe_mat, Vector3(0, 0.7, 0))
	var head := SphereMesh.new()
	head.radius = 0.19
	head.height = 0.4
	_part(head, _robe_mat, Vector3(0, 1.58, 0.01))
	var hood := CylinderMesh.new()     # the hood's peak, leaning back
	hood.top_radius = 0.0
	hood.bottom_radius = 0.15
	hood.height = 0.26
	_part(hood, _robe_mat, Vector3(0, 1.78, 0.07), Basis(Vector3.RIGHT, 0.45))
	var face := SphereMesh.new()       # dark face in the hood
	face.radius = 0.13
	face.height = 0.24
	var face_mat := StandardMaterial3D.new()
	face_mat.albedo_color = Color(0.03, 0.025, 0.025)
	face_mat.roughness = 1.0
	_part(face, face_mat, Vector3(0, 1.57, -0.09))
	_eye_mat = StandardMaterial3D.new()
	_eye_mat.albedo_color = eye_color
	_eye_mat.emission_enabled = true
	_eye_mat.emission = eye_color
	_eye_mat.emission_energy_multiplier = 3.0
	for x in [-0.055, 0.055]:
		var eye := SphereMesh.new()
		eye.radius = 0.024
		eye.height = 0.03
		_part(eye, _eye_mat, Vector3(x, 1.6, -0.2), Basis(), false)
	# Arms: the right one reaches out to the orb, the left hangs.
	_limb(Vector3(0.24, 1.36, -0.02), MUZZLE + Vector3(-0.02, -0.06, 0.08), 0.06)
	_limb(Vector3(-0.24, 1.36, 0.0), Vector3(-0.33, 0.82, -0.08), 0.06)

	var col := spell.icon_color if spell else Color(1, 0.5, 0.1)
	_orb = MeshInstance3D.new()
	var om := SphereMesh.new()
	om.radius = 0.075
	om.height = 0.15
	_orb_mat = StandardMaterial3D.new()
	_orb_mat.albedo_color = col.darkened(0.4)
	_orb_mat.emission_enabled = true
	_orb_mat.emission = col
	om.material = _orb_mat
	_orb.mesh = om
	_orb.layers = FireFx.LAYER_PROPS
	_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb.position = MUZZLE
	_visual.add_child(_orb)
	_light = OmniLight3D.new()
	_light.light_color = col
	_light.omni_range = 3.5
	_light.position = MUZZLE
	_visual.add_child(_light)

	_bar = MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.8, 0.085)
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = BAR_SHADER
	quad.material = _bar_mat
	_bar.mesh = quad
	_bar.layers = FireFx.LAYER_VFX
	_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bar.position.y = BAR_HEIGHT * size
	add_child(_bar)

	# Flames on the robe while it is burnt.
	_flames = FireFx.make_flames({
		"emit_shape": 1, "emit_extents": Vector3(0.3 * size, 0, 0), "emit_dir": Vector3.UP, "speed": 0.5,
		"speed_random": 0.5, "cone_deg": 25.0, "drag_length": 1.5, "buoyancy": 1.0, "turbulence": 2.5,
		"t_start": 1500.0, "cool_time": 0.3, "burn_frac": 0.35, "life_min": 0.3, "life_max": 0.6,
		"size_start": 0.16 * size, "size_end": 0.42 * size,
	}, 70, 0.6, {"intensity": 2.2, "soot_opacity": 0.3})
	_flames.emitting = false
	add_child(_flames)
	_flames_prev = global_position + Vector3.UP * size


func _part(mesh: PrimitiveMesh, mat: Material, pos: Vector3, b := Basis(), shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mesh.material = mat
	mi.mesh = mesh
	mi.layers = FireFx.LAYER_PROPS
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(b, pos)
	_visual.add_child(mi)
	return mi


func _limb(from: Vector3, to: Vector3, r: float) -> void:
	var cap := CapsuleMesh.new()
	cap.radius = r
	cap.height = from.distance_to(to) + r * 2.0
	_part(cap, _robe_mat, (from + to) * 0.5, Basis(Quaternion(Vector3.UP, (to - from).normalized())))


# --- Aim (EnemyCaster reads these) ---------------------------------------------------

func muzzle() -> Vector3:
	return _visual.global_transform * (MUZZLE + Vector3(0, sin(_t * 2.1) * 0.025, 0))


func muzzle_transform() -> Transform3D:
	var m := muzzle()
	var dir := _target - m
	if dir.length() < 0.01:
		dir = _visual.global_basis * Vector3.FORWARD
	return Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), m)


func aim_target() -> Vector3:
	return _target


## Where to aim to hit it.
func chest() -> Vector3:
	return global_position + Vector3(0, CHEST * size, 0)


# --- Damage --------------------------------------------------------------------------

## A shove (N*s) - a water ball, a blast. `tag` is the heat tag of whoever
## caused it: the enemies' own team doesn't shove each other. Breaks a
## charge; `knocks_down` also puts it on the ground for KNOCKDOWN_TIME.
func knockback(impulse: Vector3, tag := 0, knocks_down := false) -> void:
	if dead or tag == EnemyCaster.TEAM_TAG:
		return
	var dv := impulse / mass
	dv.y = maxf(dv.y, 0.0) + dv.length() * 0.2
	velocity += dv
	_stagger = 0.5
	_interrupt()
	if knocks_down:
		_down = KNOCKDOWN_TIME


## Wind on the body this tick (N), from ElementWorld. Used in _physics_process.
## (Wind that beats its grip already has it off its feet - "blown".)
func apply_wind(force: Vector3, _knocks_down := true) -> void:
	_wind += force


## True while knocked down by a blow or blown about by wind.
func is_down() -> bool:
	return _down > 0.0 or _blown > 0.0


func _is_palm() -> bool:
	return spell != null and spell.hand_style == Spell.HandStyle.PALM


## Ends a PALM spell's burst (a FLICK spell's cast keeps burning at the orb).
func _stop_palm() -> void:
	if _is_palm():
		_stop_cast()
		_burst = 0.0


## Knocked out of its cast: the charge is lost, a held spell stops.
func _interrupt() -> void:
	if charge > 0.0 or _cast and _is_palm():
		_stop_palm()
		_timer = charge_time + 0.6
		charge = 0.0


## True while the wind has it off its feet.
func is_blown() -> bool:
	return _blown > 0.0


func _on_damaged(amount: float, _kind: StringName, _from: Vector3) -> void:
	_flash = minf(_flash + amount / 12.0, 1.0)
	_unseen_t = 0.0     # it knows where you are now


func _die() -> void:
	dead = true
	remove_from_group(&"enemy")
	_stop_cast()
	charge = 0.0
	collision_layer = 0                 # spells and the player pass the body
	collision_mask = 1
	_bar.visible = false
	_orb.visible = false
	_light.visible = false
	_eye_mat.emission_energy_multiplier = 0.0
	_eye_mat.albedo_color = Color(0.05, 0.05, 0.05)
	defeated.emit()
	# Topple backwards, lie there, sink away.
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_visual, "rotation:x", deg_to_rad(86.0), 0.75).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_visual, "position:y", 0.3 * size, 0.75)
	tw.chain().tween_interval(2.5)
	tw.chain().tween_property(_visual, "position:y", -0.6 * size, 1.5)
	tw.chain().tween_callback(queue_free)


func _exit_tree() -> void:
	for c in _ending:
		if is_instance_valid(c):
			c.queue_free()
	if is_instance_valid(_cast):
		_cast.queue_free()


# --- Brain -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_stagger = maxf(_stagger - delta, 0.0)
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= _gravity * delta
	var want := Vector3.ZERO
	if not dead:
		_update_target()
		_unseen_t = 0.0 if _sees else _unseen_t + delta
		want = _steer(delta)
	_feel_wind(on_floor, delta)
	if on_floor:
		_down = maxf(_down - delta, 0.0)
	if is_down():
		# Off its feet: only the wind, its weight and sliding friction move it.
		var hv := Vector3(velocity.x, 0.0, velocity.z)
		if on_floor and hv.length() > 0.0:
			velocity -= hv.normalized() * minf(hv.length(), grip * _gravity * delta)
	else:
		var speed := move_speed * (0.35 if charge > 0.05 else 1.0)
		var k := 1.0 - exp(-(1.5 if _stagger > 0.0 or dead else 7.0) * delta)
		velocity.x = lerpf(velocity.x, want.x * speed, k)
		velocity.z = lerpf(velocity.z, want.z * speed, k)
	var before := velocity
	move_and_slide()
	if _blown > 0.0 and not dead:
		_check_slam(before)
	if is_on_wall():
		_strafe = -_strafe
	_visual.rotation.y = _yaw
	if global_position.y < KILL_Y and not dead:
		health.damage(health.hp + 1.0, &"fall", global_position)


## Wind gathered this tick. While it can't beat the grip of its feet (its
## weight x grip) the body stands its ground; once it does, the body is off
## its feet - the full force (and a little lift) moves it - until it has
## slowed down below a walk.
func _feel_wind(on_floor: bool, delta: float) -> void:
	var f := _wind
	_wind = Vector3.ZERO
	var fh := Vector3(f.x, 0.0, f.z)
	var hold := grip * mass * _gravity if on_floor else 0.0
	if fh.length() > maxf(hold, 1.0):
		if _blown <= 0.0:
			_interrupt()                   # knocked out of its cast
		_blown = 0.3
		velocity += f / mass * delta
		velocity.y += WIND_LIFT * (fh.length() - hold) / mass * delta
	elif _blown > 0.0:
		velocity += f / mass * delta
		var hv := Vector3(velocity.x, 0.0, velocity.z)
		if on_floor and hv.length() < move_speed * 0.8:
			_blown = maxf(_blown - delta, 0.0)


## Hitting a wall or the ground hard while blown about hurts.
func _check_slam(before: Vector3) -> void:
	var worst := 0.0
	var at := global_position
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var vn := -before.dot(c.get_normal())
		if vn > worst:
			worst = vn
			at = c.get_position()
	if worst > SLAM_SAFE_SPEED:
		health.damage((worst - SLAM_SAFE_SPEED) * SLAM_HP_PER_MS, &"impact", at)
		_stagger = 0.4


func _engaged() -> bool:
	return _player != null and _unseen_t < MEMORY and _player_alive()


func _player_alive() -> bool:
	return _player_hp == null or not _player_hp.dead


## Where it wants to go (length <= 1).
func _steer(delta: float) -> Vector3:
	var pos := global_position
	var want := Vector3.ZERO
	if _engaged():
		var to := _player.global_position - pos
		to.y = 0.0
		var dist := to.length()
		var dir := to / maxf(dist, 0.01)
		_face(dir, delta)
		if dist > keep_distance.y:
			want += dir
		elif dist < keep_distance.x:
			want -= dir
		_strafe_t -= delta
		if _strafe_t <= 0.0:
			_strafe = [-1.0, -1.0, 0.0, 1.0, 1.0].pick_random()
			_strafe_t = randf_range(1.2, 2.8)
		want += dir.cross(Vector3.UP) * _strafe * 0.8
	else:
		_wander_t -= delta
		if _wander_t <= 0.0:
			var a := randf() * TAU
			_wander = _home + Vector3(cos(a), 0, sin(a)) * leash * randf_range(0.2, 0.7)
			_wander_t = randf_range(2.5, 5.0)
		var w := _wander - pos
		w.y = 0.0
		if w.length() > 0.4:
			want = w.normalized() * 0.45
			_face(w.normalized(), delta)
	var off := pos - _home
	off.y = 0.0
	if leash <= 0.05:
		return -off.limit_length(0.3) / 0.3 if off.length() > 0.05 else Vector3.ZERO
	if off.length() > leash:
		want -= off.normalized() * minf((off.length() - leash) * 2.0 + 0.5, 2.0)
	return want.limit_length(1.0)


func _face(dir: Vector3, delta: float) -> void:
	if dir.length() < 0.01:
		return
	_yaw = lerp_angle(_yaw, atan2(-dir.x, -dir.z), 1.0 - exp(-8.0 * delta))


## Aim at the player's chest, leading their movement and allowing for the
## projectile's drop; check there is a clear line to them.
func _update_target() -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as CharacterBody3D
		_player_hp = Health.of(_player)
		if _player == null:
			_sees = false
			return
	var head := _player.get_node_or_null("Head") as Node3D
	var chest := (head.global_position if head else _player.global_position + Vector3.UP * 1.6) - Vector3(0, 0.35, 0)
	var m := muzzle()
	var dist := m.distance_to(chest)
	var aim := chest
	var spd: Variant = spell.get(&"speed") if spell else null
	if spd != null and float(spd) > 0.0:
		var t := dist / float(spd)
		aim += Vector3(_player.velocity.x, 0.0, _player.velocity.z) * t
		var gs: Variant = spell.get(&"gravity_scale")
		if gs != null:
			aim.y += 0.5 * 9.8 * float(gs) * t * t
	_target = aim
	_sees = false
	if dist <= sight_range:
		var q := PhysicsRayQueryParameters3D.create(m, chest, 1 | 8)
		q.exclude = [get_rid()]
		_sees = get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# --- Casting and looks --------------------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	if not dead:
		_think_cast(delta)
	if _cast:
		_cast.cast_process(delta)
	for c in _ending.duplicate():
		c.cast_process(delta)
		if c.is_finished():
			_ending.erase(c)
			c.queue_free()
	_update_looks(delta)


## FLICK spells: the cast burns at the orb the whole fight and every charge
## ends in a flick (a throw). PALM spells (gust, spray): each charge ends in
## a burst - the spell is held for burst_time, then let go.
func _think_cast(delta: float) -> void:
	if not active or spell == null or not _engaged():
		_stop_cast()
		charge = move_toward(charge, 0.0, delta * 3.0)
		_timer = maxf(_timer, charge_time + randf_range(0.3, 0.9))
		return
	var palm := _is_palm()
	if not palm:
		_start_cast()       # fire burns at the orb while it fights
	elif _cast:
		_burst -= delta
		charge = 1.0
		if _burst <= 0.0 or not _sees or is_down():
			_stop_palm()
			_timer = interval * randf_range(0.75, 1.25)
			charge = 0.0
		return
	if not _sees or is_down():
		charge = move_toward(charge, 0.0, delta * 3.0)
		_timer = maxf(_timer, charge_time + 0.3)
		return
	_timer -= delta
	charge = clampf(1.0 - _timer / charge_time, 0.0, 1.0)
	if _timer <= 0.0:
		if palm:
			_start_cast()
			_burst = burst_time
		else:
			_cast.on_flick()
			_timer = interval * randf_range(0.75, 1.25)
			charge = 0.0


func _start_cast() -> void:
	if _cast:
		return
	_cast = spell.create_cast()
	_cast.spell = spell
	_cast.caster = caster
	_cast.side = 1.0
	caster.world_root().add_child(_cast)
	_cast.begin()


func _stop_cast() -> void:
	if _cast:
		_cast.release()
		_ending.append(_cast)
		_cast = null


func _update_looks(delta: float) -> void:
	var on := active and not dead
	# Knocked down / blown off its feet: it topples backwards, then gets up.
	if not dead:
		var down := is_down()
		_down_k = move_toward(_down_k, 1.0 if down else 0.0, delta * (5.0 if down else 2.5))
		_visual.rotation.x = 1.25 * smoothstep(0.0, 1.0, _down_k)
	_orb.position = MUZZLE + Vector3(0, sin(_t * 2.1) * 0.025, 0)
	_orb.scale = Vector3.ONE * (1.0 + charge * 0.9)
	var glow := 0.8 + charge * 4.0
	_orb_mat.emission_energy_multiplier = glow if on else 0.2
	_light.light_energy = glow * 0.4 if on else 0.0
	_light.position = _orb.position
	_flash = move_toward(_flash, 0.0, delta * 4.0)
	_robe_mat.emission_energy_multiplier = _flash * 2.5 + clampf(heat.burn, 0.0, 1.0) * 0.4
	var f := health.fraction()
	_lag = move_toward(_lag, f, delta * 0.45) if _lag > f else f
	_bar_mat.set_shader_parameter(&"fill", f)
	_bar_mat.set_shader_parameter(&"lag", _lag)
	var chest := global_position + Vector3.UP * size
	_flames.emitting = heat.burn > 0.3
	_flames.amount_ratio = clampf(heat.burn, 0.15, 1.0)
	FireFx.move_emitter(_flames, chest, _flames_prev)
	_flames_prev = chest
