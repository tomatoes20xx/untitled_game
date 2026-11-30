extends CharacterBody3D
## First-person player: WASD + mouse look, sprint, jump, double jump, ledges.
## Has a Health (child): when it runs out the player drops (the view sinks
## to the ground and tips over) and can no longer move, look or cast.
## The body never rotates; yaw/pitch live on the Head, which is top-level and
## drawn between the last two physics positions so the view stays smooth on
## high-refresh displays without turning on global physics interpolation.
##
## JUMPING. Jump still works for coyote_time after walking off an edge, and a
## jump pressed up to jump_buffer before landing fires on landing. In the air,
## jump again for an air jump (max_air_jumps), which also turns you toward the
## keys you hold.
##
## LEDGES. In the air, looking at a ledge within reach of your hands (its top
## between hands_min_height and ledge_max_height above your feet), you catch
## it with both hands - unless your jump would carry you over it anyway, or
## you're moving away from it. Pushing toward it also catches lower ledges
## (down to ledge_min_height) and climbs ones up to quick_mantle_height
## straight away. Catching refills the air jumps. While hanging:
##   press jump, or hold forward (climb_hold)  - climb up onto it
##   jump while holding back                   - kick off backward
##   jump while looking well to one side       - leap that way
##   hold back (let_go_hold)                   - let go
## The head turns like a person's while hanging or climbing (hang_look_*).
##
## DASH (dash action, Ctrl). A short burst the way the movement keys point
## (forward when none are held), level, on the ground or in the air: gravity
## pauses for it and it ends at dash_exit_speed. One per dash_cooldown, and
## max_air_dashes per jump (refilled on landing or catching a ledge). Jumping
## during a dash ends it.
## Moving props (crates) can be grabbed too: the hold follows the body it's
## on. Hands are busy while hanging or climbing: hands_busy() stops casting.
##
## KNOCKDOWN. Blows (knockback(): a water ball) shove the body by
## impulse / knock_mass; wind (apply_wind(), from ElementWorld air jets)
## pushes it like an enemy of the same size: it stands its ground until the
## wind beats grip x its weight, and in the air it drifts. A blow from a
## spell that knocks_down, or wind like that, knocks the player down: off a
## ledge, out of a dash, no moving, jumping or casting (hands_busy), sliding
## to a stop with down_friction, then down_time on the ground before getting
## up; wind that keeps beating the grip keeps them down. The view drops low
## and tips to one side. A dash can't be knocked down by wind (dash out of
## a gust); the player's own spells never knock them.

enum Move { NORMAL, HANG, CLIMB }

@export var walk_speed := 5.0
@export var sprint_speed := 8.5
@export var ground_accel := 12.0
@export var air_accel := 2.5
@export var mouse_sensitivity := 0.0022
@export var eye_height := 1.62

@export_group("Jump")
@export var jump_velocity := 4.8
## Extra jumps in the air before landing (or catching a ledge).
@export var max_air_jumps := 1
@export var air_jump_velocity := 4.6
## How much an air jump turns you toward the keys you hold (0 = keeps momentum).
@export_range(0.0, 1.0) var air_jump_steer := 0.7
## Seconds after walking off an edge that jump still counts as a ground jump.
@export var coyote_time := 0.12
## Seconds a jump pressed before landing is remembered.
@export var jump_buffer := 0.12

@export_group("Dash")
## Burst speed (m/s) and how long it lasts (s): about 4 m.
@export var dash_speed := 22.0
@export var dash_time := 0.2
## Speed it ends with (m/s).
@export var dash_exit_speed := 9.0
## Seconds from the start of one dash to the next.
@export var dash_cooldown := 0.5
## Dashes in the air before landing (or catching a ledge).
@export var max_air_dashes := 1
## How much the view widens during a dash (deg).
@export var dash_fov := 8.0

@export_group("Ledges")
## Ledge top above the feet that can be caught (m): from hands_min_height
## (from ledge_min_height while pushing toward it) up to ledge_max_height.
@export var hands_min_height := 1.1
@export var ledge_min_height := 0.5
@export var ledge_max_height := 2.2
## How far in front of the body a ledge can be caught (m).
@export var ledge_reach := 0.3
## Feet below the ledge top while hanging: eye just over the lip, looking
## down at both hands on the top.
@export var hang_height := 1.5
## Ledges at most this high above the feet are climbed straight away.
@export var quick_mantle_height := 1.05
## Holding forward this long while hanging climbs up (s).
@export var climb_hold := 0.12
## Seconds to climb up from a full hang (lower ledges are quicker).
@export var climb_time := 0.55
## Holding back this long while hanging lets go (s); jump before that kicks off.
@export var let_go_hold := 0.2
## Speed of a kick off the wall (away from it; up = jump_velocity).
@export var kick_off_speed := 5.0
## Looking further than this from the wall (deg), jump leaps that way.
@export var leap_look_angle := 55.0
## While hanging or climbing: how far the head turns from facing the wall,
## and looks down / up (deg).
@export var hang_look_yaw := 80.0
@export var hang_look_down := 60.0
@export var hang_look_up := 70.0
## What can be grabbed: world (1) and props (4).
@export_flags_3d_physics var ledge_mask := 9

@export_group("Knockdown")
## What blows and wind have to move (kg): the same as a person-sized enemy.
@export var knock_mass := 35.0
## Wind has to push harder than grip x weight to take you off your feet.
@export var grip := 0.5
## Seconds on the ground, once you've stopped sliding, before getting up.
@export var down_time := 0.7
## Sliding to a stop while down (m/s^2): grip x g, like a blown enemy.
@export var down_friction := 5.0
## Eye height while down (m).
@export var down_eye_height := 0.55

## Strong wind also lifts the body a little (share of the force beyond its grip).
const WIND_LIFT := 0.2

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var hands: Node3D = $Head/Camera3D/Hands
@onready var health: Health = $Health
@onready var _shape: CapsuleShape3D = $CollisionShape3D.shape

var yaw := 0.0
var pitch := 0.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var _prev_pos: Vector3
var _curr_pos: Vector3
var dead := false
var _death_t := 0.0

var _move := Move.NORMAL
var _air_jumps := 0
var _coyote := 0.0
var _jump_buffered := 0.0
var _regrab_wait := 0.0

var _dash_t := -1.0         # time into the current dash (< 0: not dashing)
var _dash_dir := Vector3.FORWARD
var _dash_wait := 0.0
var _air_dashes := 0
var _base_fov := 75.0
var _fov_kick := 0.0
var _dash_lean := 0.0

# The ledge being held, kept in the space of the body it's on so it follows a
# moving prop. Frame: origin on the edge, +X along it (right when facing the
# wall), +Y up, +Z out of the wall toward the player.
var _ledge_body: Node3D
var _ledge_local: Transform3D
# Body positions (feet) in the ledge frame.
var _from_l: Vector3       # where the catch/climb started
var _hang_l: Vector3       # hanging spot
var _rise_l: Vector3       # level with the top, still at the wall
var _stand_l: Vector3      # standing on top
var _hang_t := 0.0
var _push_t := 0.0
var _back_t := 0.0
var _climb_t := 0.0
var _climb_dur := 0.5

# Camera spring (grab / climb jolts) and climb tilt.
var _dip := 0.0
var _dip_vel := 0.0

# Knockdown.
var _knocked := false
var _down_t := 0.0          # s left on the ground (counts once stopped)
var _down_k := 0.0          # 0..1 view blend into lying down
var _down_roll := 1.0       # which way the view tips
var _wind := Vector3.ZERO   # wind force gathered for this tick (N)
var _wind_knocks := false
var _own_tag := 0           # heat tag of the player's own spells


func _ready() -> void:
	yaw = rotation.y
	rotation = Vector3.ZERO
	head.top_level = true
	_prev_pos = global_position
	_curr_pos = global_position
	hands.player = self
	_base_fov = camera.fov
	health.died.connect(_on_died)
	for c in get_children():
		if c is Caster:
			_own_tag = (c as Caster).heat_tag()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_head()


func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		turn_view(event.relative)
	elif event.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## True while both hands are on a ledge or the player is knocked down (no
## casting).
func hands_busy() -> bool:
	return _move != Move.NORMAL or _knocked


func is_knocked_down() -> bool:
	return _knocked


func is_hanging() -> bool:
	return _move == Move.HANG


func is_climbing() -> bool:
	return _move == Move.CLIMB


## Turns the view by a mouse movement (pixels). On a ledge the head only turns
## as far as a person's would (hang_look_*): it can't go further out, though
## a view that is already outside the range may come back in.
func turn_view(rel: Vector2) -> void:
	var old_yaw := yaw
	var old_pitch := pitch
	yaw -= rel.x * mouse_sensitivity
	pitch = clampf(pitch - rel.y * mouse_sensitivity, deg_to_rad(-89.0), deg_to_rad(89.0))
	if _move != Move.NORMAL and _ledge_ok():
		var wall := _wall_yaw()
		var lim := deg_to_rad(hang_look_yaw)
		var d_old := wrapf(old_yaw - wall, -PI, PI)
		var d := d_old + (yaw - old_yaw)
		yaw = wall + clampf(d, minf(-lim, d_old), maxf(lim, d_old))
		pitch = clampf(pitch, minf(-deg_to_rad(hang_look_down), old_pitch), maxf(deg_to_rad(hang_look_up), old_pitch))
	hands.add_look_delta(Vector2(old_yaw - yaw, old_pitch - pitch) / mouse_sensitivity)


## Eases a view that is outside the hanging head range back into it.
func _ease_look_in(delta: float) -> void:
	var k := 1.0 - exp(-10.0 * delta)
	var wall := _wall_yaw()
	var lim := deg_to_rad(hang_look_yaw)
	var d := wrapf(yaw - wall, -PI, PI)
	yaw = wall + lerpf(d, clampf(d, -lim, lim), k)
	pitch = lerpf(pitch, clampf(pitch, -deg_to_rad(hang_look_down), deg_to_rad(hang_look_up)), k)


## Yaw that faces the held wall.
func _wall_yaw() -> float:
	var n := _ledge_frame().basis.z
	return atan2(n.x, n.z)


func _physics_process(delta: float) -> void:
	_prev_pos = global_position
	_feel_wind(delta)
	match _move:
		Move.HANG:
			_hang_tick(delta)
		Move.CLIMB:
			_climb_tick(delta)
		_:
			_move_tick(delta)
	_curr_pos = global_position


func _wish_dir() -> Vector3:
	var input := Vector2.ZERO if dead else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)


# --- Walking, jumping ----------------------------------------------------------

func _move_tick(delta: float) -> void:
	var on_floor := is_on_floor()
	var can_act := not dead and not _knocked
	if on_floor:
		_air_jumps = max_air_jumps
		_air_dashes = max_air_dashes
		_coyote = coyote_time
	else:
		_coyote -= delta
		if not is_dashing():
			velocity.y -= gravity * delta
	_regrab_wait -= delta
	_dash_wait -= delta
	if Input.is_action_just_pressed("jump") and can_act:
		_jump_buffered = jump_buffer
	else:
		_jump_buffered -= delta

	var wish := _wish_dir() if can_act else Vector3.ZERO
	if Input.is_action_just_pressed("dash") and can_act and _dash_wait <= 0.0 and (on_floor or _air_dashes > 0):
		_start_dash(wish, on_floor)
	if _jump_buffered > 0.0 and can_act:
		if on_floor or _coyote > 0.0:
			_ground_jump()
		elif _air_jumps > 0:
			_air_jump(wish)

	if is_dashing():
		_dash_tick(delta)
	elif _knocked:
		_down_tick(on_floor, delta)
	else:
		var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
		var target := wish * speed
		var accel := ground_accel if on_floor else air_accel
		var k := 1.0 - exp(-accel * delta)
		velocity.x = lerpf(velocity.x, target.x, k)
		velocity.z = lerpf(velocity.z, target.z, k)

	var fall_speed := -velocity.y
	move_and_slide()
	if is_on_floor() and not on_floor:
		hands.on_land(fall_speed)
	elif not is_on_floor() and can_act and _regrab_wait <= 0.0:
		_try_grab(wish)


func _ground_jump() -> void:
	_end_dash()
	velocity.y = jump_velocity
	_jump_buffered = 0.0
	_coyote = 0.0
	hands.on_jump()


func _air_jump(wish: Vector3) -> void:
	_end_dash()
	velocity.y = air_jump_velocity
	_air_jumps -= 1
	_jump_buffered = 0.0
	if wish.length() > 0.1:
		var h := Vector2(velocity.x, velocity.z)
		var to := Vector2(wish.x, wish.z).normalized() * maxf(h.length(), walk_speed * minf(wish.length(), 1.0))
		h = h.lerp(to, air_jump_steer)
		velocity.x = h.x
		velocity.z = h.y
	hands.on_jump(1.4)


# --- Dash ----------------------------------------------------------------------

func is_dashing() -> bool:
	return _dash_t >= 0.0


func _start_dash(wish: Vector3, on_floor: bool) -> void:
	var dir := Vector3(wish.x, 0.0, wish.z)
	if dir.length() < 0.1:
		dir = Basis(Vector3.UP, yaw) * Vector3.FORWARD
	_dash_dir = dir.normalized()
	_dash_t = 0.0
	_dash_wait = dash_cooldown
	if not on_floor:
		_air_dashes -= 1
	velocity.y = 0.0
	hands.on_dash(_dash_dir)


## Full speed, then easing down to dash_exit_speed; level the whole way.
func _dash_tick(delta: float) -> void:
	_dash_t += delta
	var u := _dash_t / dash_time
	var s := lerpf(dash_speed, dash_exit_speed, _smooth((u - 0.55) / 0.45))
	velocity = _dash_dir * s
	if u >= 1.0:
		_dash_t = -1.0


## Stops a dash early (a jump, a ledge), keeping at most dash_exit_speed.
func _end_dash() -> void:
	if not is_dashing():
		return
	_dash_t = -1.0
	var h := Vector2(velocity.x, velocity.z).limit_length(dash_exit_speed)
	velocity.x = h.x
	velocity.z = h.y


# --- Blows, wind, knockdown ----------------------------------------------------

## A shove (N*s) - a water ball. `tag` is the heat tag of whoever caused it
## (the player's own spells never shove them); `knocks_down` puts them on
## the ground.
func knockback(impulse: Vector3, tag := 0, knocks_down := false) -> void:
	if dead or (tag != 0 and tag == _own_tag):
		return
	var dv := impulse / knock_mass
	dv.y = maxf(dv.y, 0.0) + dv.length() * 0.2
	if knocks_down:
		_knock_down(dv)
	elif _move != Move.NORMAL:
		return            # a light blow doesn't tear the hands off a ledge
	velocity += dv


## Wind on the body this tick (N), from ElementWorld. Used in _feel_wind.
func apply_wind(force: Vector3, knocks_down := true) -> void:
	_wind += force
	_wind_knocks = _wind_knocks or knocks_down


## Wind gathered this tick: past the grip of the feet it takes the body off
## them (knocking it down if the wind does that), in the air or once down it
## drifts the body; a dash goes straight through.
func _feel_wind(delta: float) -> void:
	var f := _wind
	var knocks := _wind_knocks
	_wind = Vector3.ZERO
	_wind_knocks = false
	if dead or f == Vector3.ZERO or is_dashing():
		return
	var fh := Vector3(f.x, 0.0, f.z)
	var hold := grip * knock_mass * gravity
	if fh.length() > hold:
		if knocks:
			_knock_down(fh)             # (again every tick: kept down while it holds)
		elif _move != Move.NORMAL:
			_let_go()
		velocity += f / knock_mass * delta
		velocity.y += WIND_LIFT * (fh.length() - hold) / knock_mass * delta
	elif _move == Move.NORMAL and (_knocked or not is_on_floor()):
		velocity += f / knock_mass * delta


func _knock_down(push: Vector3) -> void:
	if dead:
		return
	if _move != Move.NORMAL:
		_let_go()
	_dash_t = -1.0
	_jump_buffered = 0.0
	if not _knocked:
		var right := Basis(Vector3.UP, yaw) * Vector3.RIGHT
		var s := signf(push.dot(right))
		_down_roll = s if s != 0.0 else (1.0 if randf() < 0.5 else -1.0)
		hands.on_knockdown()
		_dip_vel -= 0.6
	_knocked = true
	_down_t = down_time


## Down: no control; slide to a stop, lie there down_time, get up.
func _down_tick(on_floor: bool, delta: float) -> void:
	if not on_floor:
		return
	var hv := Vector3(velocity.x, 0.0, velocity.z)
	var s := hv.length()
	if s > 0.0:
		velocity -= hv / s * minf(s, down_friction * delta)
	if s < 1.5:
		_down_t -= delta
		if _down_t <= 0.0:
			_knocked = false


# --- Ledges --------------------------------------------------------------------

## Looks for a ledge in front of the hands (the way the player looks) and
## catches it.
func _try_grab(wish: Vector3) -> bool:
	var fwd := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var space := get_world_3d().direct_space_state
	var feet := global_position
	var r := _shape.radius

	# 1. A walkable top within reach in front of us.
	var probe := feet + fwd * (r + ledge_reach)
	var hit := _ray(space, probe + Vector3.UP * (ledge_max_height + 0.05), probe + Vector3.UP * (ledge_min_height - 0.05))
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7:
		return false
	var top_y: float = (hit["position"] as Vector3).y
	# Our jump carries us over it anyway: let physics land us on it.
	if velocity.y > 0.0 and feet.y + velocity.y * velocity.y / (2.0 * gravity) > top_y + 0.05:
		return false

	# 2. The face under that top: where the edge is and which way it faces.
	var from := Vector3(feet.x, top_y - 0.06, feet.z)
	var face := _ray(space, from, from + fwd * (r + ledge_reach + 0.15))
	if face.is_empty():
		return false
	var fn: Vector3 = face["normal"]
	if absf(fn.y) > 0.35:
		return false
	var n := Vector3(fn.x, 0.0, fn.z).normalized()
	if fwd.dot(-n) < 0.4:
		return false
	# Moving away from it: leave it. Pushing toward it: reach low ledges too.
	var push := wish.dot(-n)
	if push < -0.3:
		return false
	var reaching := push > 0.4

	# 3. The exact top just behind the edge.
	var fp: Vector3 = face["position"]
	var behind := fp - n * 0.08
	var top := _ray(space, Vector3(behind.x, top_y + 0.4, behind.z), Vector3(behind.x, top_y - 0.3, behind.z))
	if top.is_empty() or (top["normal"] as Vector3).y < 0.7:
		return false
	var ledge_y: float = (top["position"] as Vector3).y
	var h := ledge_y - feet.y
	if h < (ledge_min_height if reaching else hands_min_height) or h > ledge_max_height:
		return false
	var body := top["collider"] as Node3D
	if body == null:
		return false
	var edge := Vector3(fp.x, ledge_y, fp.z)
	var frame := Transform3D(Basis(Vector3.UP.cross(n), Vector3.UP, n), edge)

	# 4. Room to hang, to come up level with the top, and to stand on it.
	# Hang from straight arms - or, about to climb on (pushing) or too near the
	# ground for that, hold on where we are.
	var hang := frame * Vector3(0.0, -(minf(h, hang_height) if reaching else hang_height), r + 0.03)
	if _blocked(space, hang):
		hang = frame * Vector3(0.0, -minf(h, hang_height), r + 0.03)
	var rise := frame * Vector3(0.0, 0.08, r + 0.03)
	# Stand a body's width in; on a narrow top (a thin wall) stand on its middle.
	var stand := Vector3.INF
	var depths: Array[float] = [r + 0.12, 0.25]
	for i in depths.size():
		var p := edge - n * depths[i]
		var floor_hit := _ray(space, p + Vector3.UP * 0.5, p + Vector3.DOWN * 0.3)
		if floor_hit.is_empty() or (floor_hit["normal"] as Vector3).y < 0.7:
			continue
		var past := p - n * 0.12
		if i < depths.size() - 1 and _ray(space, past + Vector3.UP * 0.5, past + Vector3.DOWN * 0.3).is_empty():
			continue
		var s := Vector3(p.x, (floor_hit["position"] as Vector3).y + 0.03, p.z)
		if not _blocked(space, s) and _clear_path(space, rise, s):
			stand = s
			break
	if stand == Vector3.INF:
		return false
	rise.y = maxf(rise.y, stand.y + 0.05)
	if _blocked(space, hang) or _blocked(space, rise) or not _clear_path(space, hang, rise):
		return false

	_ledge_body = body
	_ledge_local = body.global_transform.affine_inverse() * frame
	var inv := frame.affine_inverse()
	_from_l = inv * feet
	_hang_l = inv * hang
	_rise_l = inv * rise
	_stand_l = inv * stand
	_air_jumps = max_air_jumps
	_air_dashes = max_air_dashes
	_dash_t = -1.0
	_jump_buffered = 0.0
	_dip_vel -= clampf(0.25 + maxf(-velocity.y, 0.0) * 0.05, 0.0, 0.6)
	velocity = Vector3.ZERO
	if reaching and h <= quick_mantle_height:
		_start_climb()
	else:
		_move = Move.HANG
		_hang_t = 0.0
		_push_t = 0.0
		_back_t = 0.0
	return true


func _hang_tick(delta: float) -> void:
	if not _ledge_ok():
		_let_go()
		return
	var frame := _ledge_frame()
	_hang_t += delta
	global_position = frame * _from_l.lerp(_hang_l, _smooth(_hang_t / 0.15))
	velocity = Vector3.ZERO

	var wish := _wish_dir()
	var n := frame.basis.z
	var push := wish.dot(-n)
	if Input.is_action_just_pressed("jump") and not dead:
		var look := Basis(Vector3.UP, yaw) * Vector3.FORWARD
		if push < -0.3:
			# Back (and to the side held): push off the wall.
			var away := n
			if wish.dot(n) > 0.0:
				away = (n + wish.normalized()).normalized()
			_kick_off(away)
		elif look.dot(-n) < cos(deg_to_rad(leap_look_angle)):
			# Looking along the wall: leap where we look, off the wall.
			_kick_off((look + n * 0.5).normalized())
		else:
			_start_climb()
		return
	if push > 0.5:
		_back_t = 0.0
		_push_t += delta
		if _push_t >= climb_hold:
			_start_climb()
	elif push < -0.5:
		_push_t = 0.0
		_back_t += delta
		if _back_t >= let_go_hold:
			_let_go()
	else:
		_push_t = 0.0
		_back_t = 0.0


func _start_climb() -> void:
	_move = Move.CLIMB
	_climb_t = 0.0
	_from_l = _ledge_frame().affine_inverse() * global_position
	var rise := _rise_l.y - _from_l.y
	_climb_dur = lerpf(0.28, climb_time, clampf(rise / hang_height, 0.0, 1.0))
	velocity = Vector3.ZERO


func _climb_tick(delta: float) -> void:
	if not _ledge_ok():
		_let_go()
		return
	var frame := _ledge_frame()
	_climb_t += delta
	var u := clampf(_climb_t / _climb_dur, 0.0, 1.0)
	# Haul up along the wall first (slow pull, fast push), then over the lip.
	var up_k := _smooth(u / 0.62)
	var over_k := _smooth((u - 0.42) / 0.58)
	var p := Vector3(
		lerpf(_from_l.x, _stand_l.x, over_k),
		lerpf(lerpf(_from_l.y, _rise_l.y, up_k), _stand_l.y, over_k),
		lerpf(_from_l.z, _stand_l.z, over_k))
	global_position = frame * p
	velocity = Vector3.ZERO
	if u >= 1.0:
		_move = Move.NORMAL
		var push := _wish_dir().dot(-frame.basis.z)
		var carry := -frame.basis.z * walk_speed * 0.6 if push > 0.5 else Vector3.ZERO
		velocity = carry + Vector3.DOWN
		_regrab_wait = 0.2
		_dip_vel -= 0.25
		hands.on_land(2.0)


## Jumps off the ledge in a horizontal direction (up = jump_velocity).
func _kick_off(dir: Vector3) -> void:
	_move = Move.NORMAL
	velocity = Vector3(dir.x, 0.0, dir.z).normalized() * kick_off_speed + Vector3.UP * jump_velocity
	_regrab_wait = 0.35
	hands.on_jump()


func _let_go() -> void:
	_move = Move.NORMAL
	velocity = Vector3.ZERO
	if _ledge_body and is_instance_valid(_ledge_body):
		velocity = _ledge_frame().basis.z * 0.5
	# Long enough to drop out of reach, now that a ledge is caught without input.
	_regrab_wait = 0.5


func _ledge_ok() -> bool:
	if dead or _ledge_body == null or not is_instance_valid(_ledge_body) or not _ledge_body.is_inside_tree():
		return false
	return _ledge_frame().basis.y.dot(Vector3.UP) > 0.85


## World transform of the held edge (see _ledge_local).
func _ledge_frame() -> Transform3D:
	var t := _ledge_body.global_transform * _ledge_local
	return t.orthonormalized()


## Where the hands hold the ledge, for fp_hands (world space; see _ledge_local).
## Null when not holding one.
func get_ledge_grip() -> Variant:
	if _move == Move.NORMAL or not _ledge_ok():
		return null
	if _move == Move.CLIMB and _climb_t / _climb_dur > 0.68:
		return null
	return _ledge_frame()


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, ledge_mask, [get_rid()])
	return space.intersect_ray(q)


## Would the body overlap anything with its feet at `feet`?
func _blocked(space: PhysicsDirectSpaceState3D, feet: Vector3) -> bool:
	var q := _shape_query(feet)
	return not space.intersect_shape(q, 1).is_empty()


func _clear_path(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	var q := _shape_query(a)
	q.motion = b - a
	var res := space.cast_motion(q)
	return res.size() > 0 and res[0] >= 1.0


func _shape_query(feet: Vector3) -> PhysicsShapeQueryParameters3D:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape
	q.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * ($CollisionShape3D as Node3D).position.y)
	q.collision_mask = collision_mask
	q.exclude = [get_rid()]
	return q


static func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _ease_out(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


# --- View ----------------------------------------------------------------------

func _process(delta: float) -> void:
	if dead:
		_death_t += delta
	_dip_vel += (-_dip * 110.0 - _dip_vel * 15.0) * delta
	_dip += _dip_vel * delta
	if _move != Move.NORMAL and _ledge_ok():
		_ease_look_in(delta)
	# Dash: the view widens and leans into a sideways dash, then settles.
	var dashing := is_dashing()
	_fov_kick = lerpf(_fov_kick, 1.0 if dashing else 0.0, 1.0 - exp(-(20.0 if dashing else 7.0) * delta))
	camera.fov = _base_fov + dash_fov * _fov_kick
	var side := _dash_dir.dot(Basis(Vector3.UP, yaw) * Vector3.RIGHT) if dashing else 0.0
	_dash_lean = lerpf(_dash_lean, side, 1.0 - exp(-(16.0 if dashing else 7.0) * delta))
	# Knocked down: the view drops fast; getting up is slower.
	_down_k = move_toward(_down_k, 1.0 if _knocked else 0.0, delta * (5.0 if _knocked else 2.8))
	hands.knocked = _smooth(_down_k)
	_update_head()
	hands.ledge_grip = get_ledge_grip()


func _on_died() -> void:
	dead = true
	hands.visible = false
	_end_dash()
	if _move != Move.NORMAL:
		_let_go()


func _update_head() -> void:
	var f := Engine.get_physics_interpolation_fraction()
	# Dead: slump to the ground, tipping over to one side.
	var k := 1.0 - exp(-_death_t * 3.5) if dead else 0.0
	# Knocked down: low, looking a little up, tipped to one side.
	var d := _smooth(_down_k)
	var eye := lerpf(lerpf(eye_height, down_eye_height, d), 0.3, k) + _dip
	# Climbing: the view dips toward the hands as you haul up, with a slight roll.
	var tilt := 0.0
	if _move == Move.CLIMB:
		var u := clampf((_climb_t + f * get_physics_process_delta_time()) / _climb_dur, 0.0, 1.0)
		tilt = sin(PI * pow(u, 0.8))
	var view_pitch := clampf(pitch - 0.22 * tilt + 0.3 * d, -1.55, 1.55)
	head.global_position = _prev_pos.lerp(_curr_pos, f) + Vector3.UP * eye
	head.global_basis = Basis.from_euler(Vector3(lerpf(view_pitch, 0.25, k), yaw,
		0.75 * k + 0.035 * tilt - 0.045 * _dash_lean + 0.28 * d * _down_roll))
