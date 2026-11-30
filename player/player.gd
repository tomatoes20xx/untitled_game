extends CharacterBody3D
## First-person player: WASD + mouse look, sprint, jump.
## Has a Health (child): when it runs out the player drops (the view sinks
## to the ground and tips over) and can no longer move, look or cast.
## The body never rotates; yaw/pitch live on the Head, which is top-level and
## drawn between the last two physics positions so the view stays smooth on
## high-refresh displays without turning on global physics interpolation.

@export var walk_speed := 5.0
@export var sprint_speed := 8.5
@export var ground_accel := 12.0
@export var air_accel := 2.5
@export var jump_velocity := 4.8
@export var mouse_sensitivity := 0.0022
@export var eye_height := 1.62

@onready var head: Node3D = $Head
@onready var hands: Node3D = $Head/Camera3D/Hands
@onready var health: Health = $Health

var yaw := 0.0
var pitch := 0.0
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

var _prev_pos: Vector3
var _curr_pos: Vector3
var dead := false
var _death_t := 0.0


func _ready() -> void:
	yaw = rotation.y
	rotation = Vector3.ZERO
	head.top_level = true
	_prev_pos = global_position
	_curr_pos = global_position
	hands.player = self
	health.died.connect(_on_died)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_head()


func _unhandled_input(event: InputEvent) -> void:
	if dead:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = event.relative
		yaw -= rel.x * mouse_sensitivity
		pitch = clampf(pitch - rel.y * mouse_sensitivity, deg_to_rad(-89.0), deg_to_rad(89.0))
		hands.add_look_delta(rel)
	elif event.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	_prev_pos = global_position

	if not is_on_floor():
		velocity.y -= gravity * delta
	elif Input.is_action_just_pressed("jump") and not dead:
		velocity.y = jump_velocity
		hands.on_jump()

	var input := Vector2.ZERO if dead else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	var target := dir * speed
	var accel := ground_accel if is_on_floor() else air_accel
	var k := 1.0 - exp(-accel * delta)
	velocity.x = lerpf(velocity.x, target.x, k)
	velocity.z = lerpf(velocity.z, target.z, k)

	var was_on_floor := is_on_floor()
	var fall_speed := -velocity.y
	move_and_slide()
	if is_on_floor() and not was_on_floor:
		hands.on_land(fall_speed)

	_curr_pos = global_position


func _process(delta: float) -> void:
	if dead:
		_death_t += delta
	_update_head()


func _on_died() -> void:
	dead = true
	hands.visible = false


func _update_head() -> void:
	var f := Engine.get_physics_interpolation_fraction()
	# Dead: slump to the ground, tipping over to one side.
	var k := 1.0 - exp(-_death_t * 3.5) if dead else 0.0
	var eye := lerpf(eye_height, 0.3, k)
	head.global_position = _prev_pos.lerp(_curr_pos, f) + Vector3.UP * eye
	head.global_basis = Basis.from_euler(Vector3(lerpf(pitch, 0.25, k), yaw, 0.75 * k))
