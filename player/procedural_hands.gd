extends Node3D
## UNUSED fallback: the original procedural hands (replaced by the model in fp_hands.gd).
## Procedural first-person hands (left + right), built from primitive meshes
## so they can be posed per finger. Child of the Camera3D (camera looks -Z).
##
## Hand model space (right hand): wrist at the origin, fingers point -Z,
## back of the hand faces +Y, palm faces -Y, thumb on the -X side.
## The left hand is the same build mirrored on X (side = -1).
##
## Animation: idle breathing, walk bob, look sway, jump/land kick, finger idle.

@export var skin_color := Color(0.85, 0.63, 0.51)
@export var nail_color := Color(0.93, 0.76, 0.70)
@export var sleeve_color := Color(0.13, 0.15, 0.19)
## Rest pose of the RIGHT hand in camera space; the left hand mirrors it.
@export var rest_position := Vector3(0.165, -0.15, -0.33)
## Rest rotation of the right hand in degrees: x = pitch (fingers up),
## y = yaw (fingers toward screen centre), z = roll (negative turns palm inward).
@export var rest_rotation_deg := Vector3(24.0, 12.0, -4.0)
## FPS hands read better slightly larger than life.
@export var hand_scale := 1.15
## Negative bends the hand down at the wrist (fingers forward, forearm low).
@export var wrist_droop_deg := -10.0
@export var sway_amount := 0.00035
@export var bob_amount := 0.012

var player: CharacterBody3D

# [finger name, x (thumb side = -), knuckle z, segment lengths, radius, splay deg, rest curls deg]
const FINGERS := [
	["Index", -0.0285, -0.086, [0.041, 0.025, 0.020], 0.0102, 2.5, [12.0, 16.0, 10.0]],
	["Middle", -0.0095, -0.091, [0.046, 0.028, 0.021], 0.0106, 0.0, [16.0, 20.0, 12.0]],
	["Ring", 0.0095, -0.088, [0.042, 0.026, 0.020], 0.0100, -2.0, [20.0, 24.0, 14.0]],
	["Little", 0.0275, -0.079, [0.033, 0.020, 0.017], 0.0089, -5.0, [24.0, 27.0, 15.0]],
]
const THUMB_LENGTHS := [0.036, 0.029, 0.024]
const THUMB_RADII := [0.0135, 0.0115, 0.0105]
const THUMB_CURLS := [0.0, 14.0, 20.0]

var _skin: StandardMaterial3D
var _nail: StandardMaterial3D
var _sleeve: StandardMaterial3D

var _hands := {}         # side (1 / -1) -> root Node3D
var _wrists := {}        # side -> wrist Node3D (palm + fingers)
var _joints := {}        # side -> Array of [Node3D joint, rest curl deg, finger index]

var _t := 0.0
var _bob_phase := 0.0
var _move_blend := 0.0
var _air_blend := 0.0
var _sway := Vector2.ZERO
var _sway_target := Vector2.ZERO
var _kick := 0.0
var _kick_vel := 0.0


func _ready() -> void:
	_skin = _material(skin_color, 0.55)
	_skin.rim_enabled = true
	_skin.rim = 0.25
	_skin.rim_tint = 0.6
	_nail = _material(nail_color, 0.3)
	_sleeve = _material(sleeve_color, 0.9)
	for side in [1.0, -1.0]:
		_build_hand(side)


# --- Public hooks (called by the player) ---------------------------------

func add_look_delta(rel: Vector2) -> void:
	_sway_target += rel * sway_amount
	_sway_target = _sway_target.limit_length(0.03)


func on_jump() -> void:
	_kick_vel += 0.35


func on_land(fall_speed: float) -> void:
	_kick_vel -= clampf(fall_speed, 0.0, 12.0) * 0.09


# --- Animation -----------------------------------------------------------

func _process(delta: float) -> void:
	_t += delta
	var hspeed := 0.0
	var on_floor := true
	if player:
		hspeed = Vector2(player.velocity.x, player.velocity.z).length()
		on_floor = player.is_on_floor()

	var smooth := 1.0 - exp(-8.0 * delta)
	_move_blend = lerpf(_move_blend, clampf(hspeed / 5.0, 0.0, 1.7) if on_floor else 0.0, smooth)
	_air_blend = lerpf(_air_blend, 0.0 if on_floor else 1.0, smooth)
	_bob_phase += delta * (5.5 + hspeed * 0.9) * minf(_move_blend * 3.0, 1.0)

	# Look sway: target decays to zero, sway chases the target (lags behind).
	_sway_target = _sway_target.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))
	_sway = _sway.lerp(_sway_target, 1.0 - exp(-14.0 * delta))

	# Jump / land kick: damped spring.
	_kick_vel += (-_kick * 140.0 - _kick_vel * 14.0) * delta
	_kick += _kick_vel * delta

	var breathe := sin(_t * 1.7) * 0.0035

	for side: float in _hands:
		var hand: Node3D = _hands[side]
		var phase := _bob_phase + (0.0 if side > 0.0 else PI)
		var bob := Vector3(
			cos(phase) * bob_amount * 0.6,
			-absf(sin(phase)) * bob_amount,
			0.0) * _move_blend

		var pos := Vector3(rest_position.x * side, rest_position.y, rest_position.z)
		pos += bob
		pos.y += breathe + _kick * 0.08 + _air_blend * 0.015
		pos.x -= _sway.x
		pos.y += _sway.y
		hand.position = pos

		var rot := Vector3(rest_rotation_deg.x, rest_rotation_deg.y * side, rest_rotation_deg.z * side)
		rot.x += _kick * 25.0 + sin(_t * 1.7 + 0.6) * 0.8 - _sway.y * 300.0
		rot.z += _sway.x * 400.0
		hand.rotation = Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z))

		# Wrist: small idle drift, bends back a bit while airborne.
		var wrist: Node3D = _wrists[side]
		wrist.rotation.x = deg_to_rad(wrist_droop_deg + sin(_t * 1.1 + side) * 1.5 + _air_blend * 6.0)

		# Fingers: slow idle flex, a wave from index to little finger.
		for j in _joints[side]:
			var joint: Node3D = j[0]
			var curl: float = j[1] + sin(_t * 1.3 - j[2] * 0.7 + side) * 2.5
			joint.rotation.x = -deg_to_rad(curl)


# --- Construction --------------------------------------------------------

func _build_hand(side: float) -> void:
	var root := Node3D.new()
	root.name = "RightHand" if side > 0.0 else "LeftHand"
	root.scale = Vector3.ONE * hand_scale
	add_child(root)
	_hands[side] = root
	_joints[side] = []

	# Forearm (extends back toward the camera, +Z) and sleeve.
	_add_mesh(root, _cylinder(0.027, 0.04, 0.16), _skin, Vector3(0, 0, 0.095), Vector3(90, 0, 0), Vector3(1.0, 1.0, 0.82))
	_add_mesh(root, _cylinder(0.05, 0.062, 0.42), _sleeve, Vector3(0, 0.002, 0.32), Vector3(90, 0, 0), Vector3(1.0, 1.0, 0.88))
	_add_mesh(root, _cylinder(0.053, 0.053, 0.035), _sleeve, Vector3(0, 0.002, 0.12), Vector3(90, 0, 0), Vector3(1.0, 1.0, 0.88))

	var wrist := Node3D.new()
	wrist.name = "Wrist"
	root.add_child(wrist)
	_wrists[side] = wrist

	# Wrist joint, palm body, thumb muscle, knuckle ridge.
	_add_ellipsoid(wrist, Vector3(0, 0, 0.004), Vector3(0.031, 0.02, 0.028))
	_add_ellipsoid(wrist, Vector3(0, 0.001, -0.046), Vector3(0.043, 0.016, 0.053))
	_add_ellipsoid(wrist, Vector3(-0.021 * side, -0.006, -0.03), Vector3(0.022, 0.0155, 0.03))
	_add_ellipsoid(wrist, Vector3(0.022 * side, -0.004, -0.045), Vector3(0.018, 0.013, 0.038))
	var knuckles := CapsuleMesh.new()
	knuckles.radius = 0.0115
	knuckles.height = 0.077
	_add_mesh(wrist, knuckles, _skin, Vector3(0, 0.002, -0.084), Vector3(0, 0, 90), Vector3(1.0, 1.0, 1.0))

	# Four fingers.
	for i in FINGERS.size():
		var f: Array = FINGERS[i]
		var base := Node3D.new()
		base.name = f[0]
		base.position = Vector3(f[1] * side, 0.002, f[2])
		base.rotation.y = deg_to_rad(f[5] * side)
		wrist.add_child(base)
		var lengths: Array = f[3]
		var curls: Array = f[6]
		var r: float = f[4]
		_build_chain(side, base, lengths, [r, r * 0.92, r * 0.85], curls, i)

	# Thumb: starts low on the palm, angled forward-inward and under the palm.
	var thumb := Node3D.new()
	thumb.name = "Thumb"
	thumb.position = Vector3(-0.025 * side, -0.011, -0.016)
	thumb.basis = Basis.from_euler(Vector3(deg_to_rad(-32.0), deg_to_rad(30.0 * side), deg_to_rad(-60.0 * side)))
	wrist.add_child(thumb)
	_build_chain(side, thumb, THUMB_LENGTHS, THUMB_RADII, THUMB_CURLS, 4)


## Builds a chain of jointed capsule segments along -Z, nail on the last one.
func _build_chain(side: float, parent: Node3D, lengths: Array, radii: Array, curls: Array, finger_index: int) -> void:
	var p := parent
	for s in lengths.size():
		var joint := Node3D.new()
		joint.name = "J%d" % s
		p.add_child(joint)
		joint.rotation.x = -deg_to_rad(curls[s])
		_joints[side].append([joint, curls[s], finger_index])

		var length: float = lengths[s]
		var r: float = radii[s]
		var cap := CapsuleMesh.new()
		cap.radius = r
		cap.height = length + r * 1.8
		cap.radial_segments = 14
		cap.rings = 4
		_add_mesh(joint, cap, _skin, Vector3(0, 0, -length * 0.5), Vector3(90, 0, 0), Vector3(1.0, 1.0, 0.88))

		if s == lengths.size() - 1:
			var nail := SphereMesh.new()
			nail.radius = 1.0
			nail.height = 2.0
			nail.radial_segments = 12
			nail.rings = 6
			_add_mesh(joint, nail, _nail, Vector3(0, r * 0.62, -length * 0.62), Vector3(-6, 0, 0),
				Vector3(r * 0.78, r * 0.28, length * 0.42))

		var next := Node3D.new()
		next.position = Vector3(0, 0, -length)
		joint.add_child(next)
		p = next


func _add_ellipsoid(parent: Node3D, pos: Vector3, radii: Vector3) -> void:
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 20
	s.rings = 10
	_add_mesh(parent, s, _skin, pos, Vector3.ZERO, radii)


func _add_mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3, scl: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cylinder(bottom_r: float, top_r: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = bottom_r
	c.top_radius = top_r
	c.height = height
	c.radial_segments = 20
	c.rings = 1
	return c


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m
