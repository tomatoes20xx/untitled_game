@tool
extends Node3D
## First-person hands: rigged model built in Blender by
## art_tools/hands/build_hands.py (assets/hands/fp_hands.glb). Child of the
## Camera3D (camera looks -Z).
##
## Each hand is its own armature (RightHand / LeftHand) with bones
## forearm, hand, thumb/index/middle/ring/pinky_01..03 (+ ".R"/".L").
## Hand space: wrist at the origin, fingers -Z, back of the hand +Y.
## Finger bones curl about their local X (negative = toward the palm) and
## splay about local Z.
##
## CASTING. Holding cast_right / cast_left plays that hand's cast style:
##   PALM  - hand raised palm-out, fingers spread (held stance)
##   FLICK - repeating flick incantation: gather the fingertips to the thumb,
##           snap them open (index -> pinky ripple, wrist snaps forward),
##           settle; every other flick is a two-finger flick. Emits `flicked`
##           at each snap - spawn spell effects there.
## Each hand has its own style: set_cast_style() (the SpellCaster sets it
## from the selected spell). When a SpellCaster drives the hands
## (external_input) it decides when a hand casts via set_casting(); otherwise
## the hands read cast_right / cast_left themselves.
## get_hand_point() gives spells the palm / fingertip positions.
##
## Poses blend smoothly: set_pose() picks the resting pose.
## Whole-hand motion: idle breathing, walk bob, look sway, jump/land kick.
##
## WHERE THE HANDS SIT is set by Marker3D children you move in the editor
## (open player.tscn, select a marker, drag/rotate it; the hands follow live):
##   RightRest       - hand down, normal play
##   RightRaised     - PALM cast with that hand alone
##   RightRaisedBoth - PALM cast with both hands (keep them apart here)
##   RightFlick      - FLICK cast (where the flicking hand hovers)
## The left hand mirrors the right ones (turn off mirror_left and add
## LeftRest / LeftRaised / LeftRaisedBoth / LeftFlick to place it separately).
## "Editor Preview" picks which of these the editor shows.

## Emitted at the snap of every flick (side: 1 = right hand, -1 = left hand).
signal flicked(side: float)

enum CastStyle { PALM, FLICK }

@export var hands_scene: PackedScene = preload("res://assets/hands/fp_hands.glb")
@export var right_albedo: Texture2D = preload("res://assets/hands/hand_R_albedo.png")
@export var left_albedo: Texture2D = preload("res://assets/hands/hand_L_albedo.png")
## Slightly above life size reads better in first person.
@export var hand_scale := 1.25
## Which placement the editor shows while you move the markers.
@export_enum("Rest", "Raised (one hand)", "Raised (both hands)", "Flick (animated)") var editor_preview := 0
## Left hand uses the mirrored Right* markers. Off: uses Left* markers.
@export var mirror_left := true

@export_group("Casting")
@export var right_cast_style: CastStyle = CastStyle.PALM
@export var left_cast_style: CastStyle = CastStyle.PALM
## Seconds per flick (gather, snap, settle).
@export var flick_period := 0.62
## Seconds from pressing cast to the first snap (how fast a click throws).
## Clicking again while the last flick is still settling keeps its rhythm,
## so clicking never throws faster than holding.
@export var first_flick_delay := 0.09
## How hard the flick snaps the hand forward (1 = default).
@export var flick_strength := 1.0

@export_group("Wrist")
## Wrist bend at rest, in the palm cast and while flicking
## (negative = hand dips at the wrist).
@export var wrist_droop_deg := -8.0
@export var raised_wrist_deg := 14.0
@export var flick_wrist_deg := 2.0

@export_group("Motion")
@export var start_pose := "relaxed"
@export var pose_speed := 12.0
@export var sway_amount := 0.00035
@export var bob_amount := 0.012

@export_group("Ledge grip")
## Hands apart along the edge, from the middle (m).
@export var grip_spread := 0.24
## Wrist above the ledge top and back from the edge toward the player (m).
@export var grip_lift := 0.03
@export var grip_back := 0.03
## Where the arms come from while holding a ledge: the shoulders, from the
## eye, in the body's frame facing the wall (out to the side, up, back; m;
## mirrored for the left). The forearms aim here and an upper-arm sleeve runs
## on to it, ending in a rounded shoulder, so the arms never show an open end.
## They stay put when the head turns, like a body's.
@export var grip_shoulder := Vector3(0.2, -0.32, 0.08)

@export_group("Look")
@export var ink_thickness := 0.0011
@export var cuff_glow := Color(0.85, 0.93, 1.0)
@export var cuff_glow_energy := 3.5

## finger -> [[curl1, curl2, curl3] deg toward the palm, splay deg (+ = pinky side)].
## Same data as POSES in art_tools/hands/build_hands.py.
const POSES := {
	"relaxed": {"index": [[10, 16, 8], 2], "middle": [[14, 20, 10], 0], "ring": [[18, 24, 12], -2],
		"pinky": [[22, 28, 14], -5], "thumb": [[4, 8, 10], 0]},
	"fist": {"index": [[82, 98, 50], 4], "middle": [[86, 100, 52], 0], "ring": [[88, 100, 52], -4],
		"pinky": [[90, 100, 50], -8], "thumb": [[18, 40, 35], 22]},
	"point": {"index": [[0, 4, 2], 0], "middle": [[86, 100, 52], 0], "ring": [[88, 100, 52], -4],
		"pinky": [[90, 100, 50], -8], "thumb": [[14, 34, 30], 18]},
	"claw": {"index": [[22, 62, 48], -2], "middle": [[24, 64, 50], 0], "ring": [[26, 64, 50], 3],
		"pinky": [[28, 64, 48], 6], "thumb": [[10, 30, 40], -8]},
	"open": {"index": [[-6, 2, 2], -6], "middle": [[-6, 2, 2], 0], "ring": [[-6, 2, 2], 6],
		"pinky": [[-4, 2, 2], 12], "thumb": [[0, 4, 6], 10]},
}
const POSE_KEYS := ["relaxed", "fist", "point", "claw", "open"]
const FINGER_NAMES := ["thumb", "index", "middle", "ring", "pinky"]

# Flick key poses: finger -> [curl1, curl2, curl3, splay] (deg).
const FLICK_SETTLE := {"thumb": [6, 10, 10, 6], "index": [6, 10, 6, -4], "middle": [8, 12, 8, 0],
	"ring": [10, 14, 8, 3], "pinky": [12, 16, 10, 7]}
const FLICK_GATHER := {"thumb": [22, 34, 28, 30], "index": [40, 52, 30, 5], "middle": [44, 56, 32, 0],
	"ring": [48, 58, 32, -4], "pinky": [52, 60, 32, -8]}
const FLICK_RELEASE := {"thumb": [-8, -8, -4, -18], "index": [-16, -6, -2, -12], "middle": [-14, -6, -2, -2],
	"ring": [-12, -6, -2, 7], "pinky": [-10, -4, -2, 16]}
# Holding a ledge: palm flat on the top, fingers pressing into it.
const GRIP := {"thumb": [8, 22, 18, 14], "index": [14, 20, 12, -4], "middle": [16, 22, 12, 0],
	"ring": [18, 22, 12, 4], "pinky": [20, 24, 12, 9]}
# Two-finger flick: ring and pinky stay tucked while index + middle snap.
const FLICK_TUCK := {"ring": [58, 72, 40, -2], "pinky": [62, 74, 40, -6]}
# Timeline (fractions of flick_period): gather until GATHER_END, each finger
# snaps over SNAP after its stagger delay, then everything settles.
const FLICK_GATHER_END := 0.42
const FLICK_SNAP := 0.08
const FLICK_STAGGER := [0.0, 0.0, 0.025, 0.05, 0.075]   # thumb, index, middle, ring, pinky
const FLICK_FIRE_AT := 0.44                              # when `flicked` is emitted

# Length of each finger's last bone (fingertip = its origin + Y * length), m.
const TIP_LEN := {"thumb": 0.030, "index": 0.026, "middle": 0.027, "ring": 0.027, "pinky": 0.024}
# Upper-arm sleeve (shown while holding a ledge): starts this far up the
# forearm (hand units; the sleeve ends at 0.2), just over the sleeve there
# (radii x / y, hand units), widening to ARM_R1 at the shoulder.
const ARM_START := 0.19
const ARM_R0 := Vector2(0.054, 0.0435)
const ARM_R1 := Vector2(0.066, 0.056)
## Render layer of the hands (bit value): layer 3 "first person", kept out of
## the flame-collision height map and scorch decals.
const FP_LAYER := 4

const MIRROR_X := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3.ZERO)

var player: CharacterBody3D
## Set by a SpellCaster: then casting comes from set_casting(), not the input.
var external_input := false
## The ledge both hands hold (world; origin on the edge, +X along it, +Y up,
## +Z out of the wall), or null. Set by the player every frame.
var ledge_grip: Variant = null
## 0..1 how far the player is knocked down (set by the player every frame):
## both hands drop out and down, bracing.
var knocked := 0.0

var _hands := {}        # side (1 right / -1 left) -> Node3D pivot (moved/rotated as a whole)
var _skel := {}         # side -> Skeleton3D
var _bones := {}        # side -> {finger: [idx1, idx2, idx3]}, plus "hand": idx
var _rest := {}         # side -> {bone idx: rest Quaternion}
var _cur := {}          # side -> {finger: [c1, c2, c3, splay]} current (smoothed) angles
var _pose := {}         # side -> pose name
var _palm := {1.0: 0.0, -1.0: 0.0}       # blend into the palm cast stance
var _flick := {1.0: 0.0, -1.0: 0.0}      # blend into the flick stance
var _flick_t := {1.0: 0.0, -1.0: 0.0}    # flick clock (s)
var _flick_on := {1.0: false, -1.0: false}
var _flick_wind := {1.0: 0.0, -1.0: 0.0}
var _flick_press := {1.0: -1e9, -1.0: -1e9}   # _t when the hand last started flicking
var _last_snap := {1.0: -1e9, -1.0: -1e9}     # _t of its last snap
var _snap_clock := {1.0: 0.0, -1.0: 0.0}      # its flick clock at that snap
var _cast_input := {1.0: false, -1.0: false}

var _t := 0.0
var _bob_phase := 0.0
var _move_blend := 0.0
var _air_blend := 0.0
var _sway := Vector2.ZERO
var _sway_target := Vector2.ZERO
var _kick := 0.0
var _kick_vel := 0.0
var _lag := Vector3.ZERO      # both hands trailing a dash (camera space)
var _lag_vel := Vector3.ZERO
var _push := {1.0: 0.0, -1.0: 0.0}       # per-hand forward shove (throwing off the palm)
var _push_vel := {1.0: 0.0, -1.0: 0.0}
var _arm := {}          # side -> MeshInstance3D upper-arm sleeve (ledge grip only)
var _cap := {}          # side -> MeshInstance3D rounded shoulder closing it
var _shoulders := {1.0: Vector3(0.2, -0.4, 0.1), -1.0: Vector3(-0.2, -0.4, 0.1)}
var _ledge := 0.0                         # blend into the ledge grip
var _grip_frame := Transform3D.IDENTITY   # last ledge held (kept while letting go)


func _ready() -> void:
	# In the editor the hands are built without an owner, so they show in the
	# viewport but are never saved into the scene.
	for n in get_children():
		if n.owner == null and n.name in [&"RightHand", &"LeftHand", &"RightUpperArm", &"LeftUpperArm",
				&"RightShoulder", &"LeftShoulder"]:
			n.free()
	var model := hands_scene.instantiate()
	for side in [1.0, -1.0]:
		_setup_hand(model, side)
		_setup_arm(side)
	model.free()
	_place_hand(1.0, 0.0, 0.0, 0.0)
	_place_hand(-1.0, 0.0, 0.0, 0.0)


# --- Public hooks ---------------------------------------------------------

## Sets the resting pose for one hand (side 1 = right, -1 = left) or both (side 0).
func set_pose(pose_name: String, side := 0.0) -> void:
	if not POSES.has(pose_name):
		push_warning("Unknown hand pose: %s" % pose_name)
		return
	for s: float in _hands:
		if side == 0.0 or side == s:
			_pose[s] = pose_name


## Sets how a hand casts (side 1 = right, -1 = left, 0 = both).
func set_cast_style(style: CastStyle, side := 0.0) -> void:
	if side >= 0.0:
		right_cast_style = style
	if side <= 0.0:
		left_cast_style = style


func get_cast_style(side: float) -> CastStyle:
	return right_cast_style if side > 0.0 else left_cast_style


## Tells a hand to cast (used when external_input is on).
func set_casting(side: float, on: bool) -> void:
	_cast_input[side] = on


## How far a hand has moved into its casting stance (0 = resting, 1 = in it).
func get_cast_blend(side: float) -> float:
	return clampf(_palm[side] + _flick[side], 0.0, 1.0)


## The flicking hand's wind-up (0..1): rises while the fingertips gather,
## drops at the snap.
func get_flick_wind(side: float) -> float:
	return _flick_wind[side] * _flick[side]


## A point on a hand in world space:
##   &"palm"  - centre of the palm on its skin; basis: -Z out of the palm,
##              +Y toward the fingers
##   &"pinch" - between the thumb, index and middle fingertips
func get_hand_point(side: float, kind: StringName) -> Transform3D:
	var skel: Skeleton3D = _skel[side]
	var bones: Dictionary = _bones[side]
	var hand := skel.global_transform * skel.get_bone_global_pose(bones["hand"])
	var basis := hand.basis.orthonormalized()
	if kind == &"pinch":
		var sum := Vector3.ZERO
		for f in ["thumb", "index", "middle"]:
			var tip := skel.global_transform * skel.get_bone_global_pose(bones[f][2])
			sum += tip * Vector3(0.0, TIP_LEN[f], 0.0)
		return Transform3D(basis, sum / 3.0)
	return Transform3D(basis, hand * Vector3(0.0, 0.055, -0.016))


func add_look_delta(rel: Vector2) -> void:
	_sway_target += rel * sway_amount
	_sway_target = _sway_target.limit_length(0.03)


func on_jump(strength := 1.0) -> void:
	_kick_vel += 0.35 * strength


func on_land(fall_speed: float) -> void:
	_kick_vel -= clampf(fall_speed, 0.0, 12.0) * 0.09


## A dash (world direction): both hands trail behind the burst, then catch up.
func on_dash(dir: Vector3) -> void:
	_lag_vel -= (global_transform.basis.inverse() * dir) * 0.9


## Knocked off the feet: both hands fly up, then drop out to brace.
func on_knockdown() -> void:
	_kick_vel += 0.9
	_lag_vel += Vector3(0.0, 0.5, 0.4)


## One hand shoves forward and springs back (throwing something off the palm).
func push_kick(side: float, strength := 1.0) -> void:
	_push_vel[side] += 5.0 * strength


# --- Animation -------------------------------------------------------------

func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		_editor_preview(delta)
		return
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

	_sway_target = _sway_target.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))
	_sway = _sway.lerp(_sway_target, 1.0 - exp(-14.0 * delta))

	_kick_vel += (-_kick * 140.0 - _kick_vel * 14.0) * delta
	_kick += _kick_vel * delta
	_lag_vel += (-_lag * 120.0 - _lag_vel * 13.0) * delta
	_lag += _lag_vel * delta

	var breathe := sin(_t * 1.7) * 0.0035

	for side: float in _hands:
		var action := "cast_right" if side > 0.0 else "cast_left"
		var casting: bool = _cast_input[side] if external_input \
			else (InputMap.has_action(action) and Input.is_action_pressed(action))
		var style := get_cast_style(side)
		_update_cast_blends(side, casting and style == CastStyle.PALM, casting and style == CastStyle.FLICK, delta)
	# Both hands in the palm stance: use the RaisedBoth placement so they stay apart.
	var both: float = minf(_palm[1.0], _palm[-1.0])
	# Holding a ledge: snap onto it, ease back when letting go.
	var holding := ledge_grip != null
	if holding:
		_grip_frame = ledge_grip
	_ledge = lerpf(_ledge, 1.0 if holding else 0.0, 1.0 - exp(-(22.0 if holding else 10.0) * delta))

	for side: float in _hands:
		var cp: float = _palm[side]
		var cf: float = _flick[side]
		var c := clampf(cp + cf, 0.0, 1.0)
		var phase := _bob_phase + (0.0 if side > 0.0 else PI)
		var bob := Vector3(cos(phase) * bob_amount * 0.6, -absf(sin(phase)) * bob_amount, 0.0) * _move_blend
		var pos_off := bob * (1.0 - c * 0.6)
		pos_off += Vector3(-_sway.x, breathe + _kick * 0.08 + _air_blend * 0.015 + _sway.y, 0.0) + _lag
		var rot_off := Vector3(_kick * 25.0 + sin(_t * 1.7 + 0.6) * 0.8 - _sway.y * 300.0, 0.0, _sway.x * 400.0)

		var fl := _flick_eval(side, _flick_t[side])
		_flick_wind[side] = fl["wind"]
		pos_off += (fl["pos"] as Vector3) * cf
		rot_off += (fl["rot"] as Vector3) * cf
		_push_vel[side] += (-_push[side] * 150.0 - _push_vel[side] * 15.0) * delta
		_push[side] += _push_vel[side] * delta
		pos_off += Vector3(0.0, 0.01, -0.22) * _push[side]
		rot_off.x -= 25.0 * _push[side]
		pos_off += Vector3(0.07 * side, -0.06, 0.03) * knocked
		rot_off += Vector3(-35.0, 0.0, -25.0 * side) * knocked
		_place_hand(side, cp, cf, both, pos_off, rot_off)

		var wrist := lerpf(wrist_droop_deg + sin(_t * 1.1 + side) * 1.5 + _air_blend * 6.0, raised_wrist_deg, cp)
		wrist = lerpf(wrist, flick_wrist_deg + float(fl["wrist"]), cf)
		if _ledge > 0.001:
			var g := _grip(side)
			var pivot: Node3D = _hands[side]
			pivot.transform = pivot.transform.interpolate_with(g[0], _ledge)
			wrist = lerpf(wrist, g[1], _ledge)
		_place_arm(side)
		_apply_fingers(side, delta, cp, cf, fl["fingers"], wrist)


## Eases the palm / flick stance blends toward what the player is doing and
## runs the flick clock (firing `flicked` at each snap).
func _update_cast_blends(side: float, want_palm: bool, want_flick: bool, delta: float) -> void:
	_palm[side] = lerpf(_palm[side], 1.0 if want_palm else 0.0, 1.0 - exp(-(14.0 if want_palm else 9.0) * delta))
	_flick[side] = lerpf(_flick[side], 1.0 if want_flick else 0.0, 1.0 - exp(-(16.0 if want_flick else 9.0) * delta))
	if want_flick and not _flick_on[side]:
		_flick_on[side] = true
		_flick_t[side] = _flick_start_time(side)
		_flick_press[side] = _t
	elif not want_flick:
		_flick_on[side] = false
	if _flick[side] > 0.001:
		var before: float = _flick_t[side]
		_flick_t[side] = before + delta
		if _flick_on[side] and not Engine.is_editor_hint():
			var u0 := fposmod(before, flick_period) / flick_period
			var u1 := fposmod(before + delta, flick_period) / flick_period
			if (u0 < FLICK_FIRE_AT and u1 >= FLICK_FIRE_AT) or (u1 < u0 and u1 >= FLICK_FIRE_AT):
				_last_snap[side] = _t
				_snap_clock[side] = before + delta
				flicked.emit(side)


## Where a hand's flick clock starts when it begins flicking:
## - its last flick is still settling: carry on in that rhythm, so clicking
##   again throws no faster than holding;
## - the other hand began flicking together with it and hasn't snapped yet:
##   half a cycle behind it, so the two hands alternate;
## - otherwise just before the snap, so a click throws after first_flick_delay.
func _flick_start_time(side: float) -> float:
	var snap_at := FLICK_FIRE_AT * flick_period
	var since: float = _t - _last_snap[side]
	if since < flick_period - first_flick_delay:
		return _snap_clock[side] + since
	if _flick_on[-side] and _last_snap[-side] < _flick_press[-side]:
		var alt: float = _flick_t[-side] + flick_period * 0.5
		var wait := fposmod(snap_at - alt, flick_period)
		if wait >= first_flick_delay and wait <= first_flick_delay + flick_period * 0.55:
			return alt
	return snap_at - first_flick_delay


## The flick at time `time`: finger angles, wrist bend, and hand offsets
## (camera-space position, local rotation in degrees).
func _flick_eval(side: float, time: float) -> Dictionary:
	var u := fposmod(time, flick_period) / flick_period
	var two_finger := int(floor(time / flick_period)) % 2 == 1
	var fingers := {}
	for fi in FINGER_NAMES.size():
		var f: String = FINGER_NAMES[fi]
		var settle: Array = FLICK_SETTLE[f]
		var gather: Array = FLICK_GATHER[f]
		var release: Array = FLICK_RELEASE[f]
		if two_finger and FLICK_TUCK.has(f):
			gather = FLICK_TUCK[f]
			release = FLICK_TUCK[f]
		var d: float = FLICK_STAGGER[fi]
		var snap_at := FLICK_GATHER_END + d
		var a: Array
		if u < FLICK_GATHER_END:
			a = _lerp4(settle, gather, _smooth(u / FLICK_GATHER_END))
		elif u < snap_at:
			a = gather
		elif u < snap_at + FLICK_SNAP:
			a = _lerp4(gather, release, _ease_out((u - snap_at) / FLICK_SNAP))
		else:
			var back := (u - snap_at - FLICK_SNAP) / (1.0 - snap_at - FLICK_SNAP)
			a = _lerp4(release, settle, _smooth(clampf(back * 1.35, 0.0, 1.0)))
		fingers[f] = a
	# Whole hand: wind up (cock back, lift a little), then snap forward and settle.
	var wind: float
	var kick: float
	if u < FLICK_GATHER_END:
		wind = _smooth(u / FLICK_GATHER_END)
		kick = 0.0
	else:
		var e := _ease_out(clampf((u - FLICK_GATHER_END) / FLICK_SNAP, 0.0, 1.0))
		var back := _smooth(clampf((u - FLICK_GATHER_END - FLICK_SNAP) / (1.0 - FLICK_GATHER_END - FLICK_SNAP), 0.0, 1.0))
		wind = 1.0 - e
		kick = e * (1.0 - back)
	kick *= flick_strength * (0.75 if two_finger else 1.0)
	return {
		"wind": wind,
		"fingers": fingers,
		"wrist": 14.0 * wind - 22.0 * kick,
		"pos": Vector3(0.0, 0.008, 0.012) * wind + Vector3(-0.008 * side, -0.004, -0.03) * kick,
		"rot": Vector3(6.0 * wind - 8.0 * kick, 0.0, 3.0 * kick * side),
	}


static func _lerp4(a: Array, b: Array, t: float) -> Array:
	return [lerpf(a[0], b[0], t), lerpf(a[1], b[1], t), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


static func _smooth(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _ease_out(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - t, 3.0)


## A hand holding the ledge (_grip_frame): [placement in this node's space,
## wrist bend in degrees]. The palm lies flat on the top just behind the edge,
## fingers pointing away from the player (turned a little toward the
## shoulder); the forearm points straight at the shoulder and the wrist bends
## so the palm stays flat (hanging: forearm down, hauling up: forearm up,
## pushing).
func _grip(side: float) -> Array:
	var f := _grip_frame
	var wrist_w := f * Vector3(side * grip_spread, grip_lift, grip_back)
	var cam := global_transform
	var shoulder_w := cam.origin + f.basis * Vector3(grip_shoulder.x * side, grip_shoulder.y, grip_shoulder.z)
	_shoulders[side] = _out_of_view(cam.affine_inverse() * shoulder_w)
	shoulder_w = cam * _shoulders[side]
	var d := f.basis.inverse() * (shoulder_w - wrist_w)
	var turn := clampf(atan2(d.x, maxf(d.z, 0.01)), -0.6, 0.6)
	var a := clampf(atan2(-d.y, Vector2(d.x, d.z).length()), deg_to_rad(-85.0), deg_to_rad(85.0))
	var b := f.basis * Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, a)
	var world := Transform3D(b.scaled(Vector3.ONE * hand_scale), wrist_w)
	return [cam.affine_inverse() * world, -rad_to_deg(a)]


## A shoulder point (camera space) moved just out of the view if it is in it:
## there's no body, so a visible shoulder would end the arm in mid-air. It
## keeps its distance and slides past the nearest screen edge (down when it
## is near the middle), so the arm runs off-screen instead.
func _out_of_view(s: Vector3) -> Vector3:
	var depth := -s.z
	var camera := get_parent() as Camera3D
	if depth < 0.05 or camera == null:
		return s
	var tv := tan(deg_to_rad(camera.fov) * 0.5)
	var vp := get_viewport().get_visible_rect().size
	var th := tv * vp.x / maxf(vp.y, 1.0)
	# Out of view = the whole rounded end past an edge.
	var r := ARM_R1.x * hand_scale + 0.03
	var need := Vector2(depth * th + r, depth * tv + r)
	var q := Vector2(s.x / need.x, s.y / need.y)
	var m := maxf(absf(q.x), absf(q.y))
	if m >= 1.0:
		return s
	q += Vector2(0.0, -0.6) * (1.0 - m)
	q /= maxf(absf(q.x), absf(q.y))
	return Vector3(q.x * need.x, q.y * need.y, s.z)


## Runs the upper-arm sleeve from the end of the forearm sleeve to the
## shoulder (set by _grip, this node's space) while the hand holds a ledge,
## closed off by a rounded shoulder. The forearm alone is a short open tube:
## aimed back at the camera you'd look into it.
func _place_arm(side: float) -> void:
	var arm: MeshInstance3D = _arm[side]
	var cap: MeshInstance3D = _cap[side]
	arm.visible = _ledge > 0.001
	cap.visible = arm.visible
	if not arm.visible:
		return
	var pivot := (_hands[side] as Node3D).transform
	var start := pivot * Vector3(0.0, 0.0, ARM_START)
	var shoulder: Vector3 = _shoulders[side]
	var d := shoulder - start
	var length := d.length()
	var z := d / maxf(length, 0.001)
	var x := pivot.basis.x.normalized()
	# The forearm already reaches the shoulder: just round off its end.
	if length < 0.01 or d.dot(pivot.basis.z) <= 0.0:
		arm.visible = false
		z = pivot.basis.z.normalized()
		shoulder = pivot * Vector3(0.0, 0.0, 0.2)
	x = (x - z * x.dot(z)).normalized()
	var y := z.cross(x)
	if arm.visible:
		arm.transform = Transform3D(Basis(x, y, z * length), start)
	var r := (ARM_R1 if arm.visible else Vector2(0.053, 0.0426)) * hand_scale
	cap.transform = Transform3D(Basis(x * r.x, y * r.y, z * r.x), shoulder)


func _setup_arm(side: float) -> void:
	var arm := MeshInstance3D.new()
	arm.name = ("Right" if side > 0.0 else "Left") + "UpperArm"
	arm.mesh = _arm_mesh()
	# Flat ink, like the forearm sleeves: their outer shell faces inward, so
	# what shows of them is the outline pass (toon_outline.gdshader ink_color).
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.albedo_color = Color(0.13, 0.10, 0.13)
	arm.material_override = ink
	arm.layers = FP_LAYER
	arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arm.visible = false
	add_child(arm)
	_arm[side] = arm
	# Rounded shoulder closing the sleeve (unit sphere, scaled when placed).
	var cap := MeshInstance3D.new()
	cap.name = ("Right" if side > 0.0 else "Left") + "Shoulder"
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	cap.mesh = ball
	cap.material_override = ink
	cap.layers = FP_LAYER
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.visible = false
	add_child(cap)
	_cap[side] = cap


## Open elliptical tube along +Z from 0 to 1 (stretched to length when
## placed), radii ARM_R0 -> ARM_R1 in metres at hand_scale.
func _arm_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r0 := ARM_R0 * hand_scale
	var r1 := ARM_R1 * hand_scale
	var segs := 24
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var c0 := Vector2(cos(a0), sin(a0))
		var c1 := Vector2(cos(a1), sin(a1))
		var n0 := Vector3(c0.x / r0.x, c0.y / r0.y, 0.0).normalized()
		var n1 := Vector3(c1.x / r0.x, c1.y / r0.y, 0.0).normalized()
		var a := Vector3(c0.x * r0.x, c0.y * r0.y, 0.0)
		var b := Vector3(c1.x * r0.x, c1.y * r0.y, 0.0)
		var c := Vector3(c1.x * r1.x, c1.y * r1.y, 1.0)
		var e := Vector3(c0.x * r1.x, c0.y * r1.y, 1.0)
		# Godot's front faces wind clockwise seen from outside.
		for v in [[a, n0], [c, n1], [b, n1], [a, n0], [e, n0], [c, n1]]:
			st.set_normal(v[1])
			st.set_uv(Vector2.ZERO)
			st.add_vertex(v[0])
	return st.commit()


## Puts a hand at its marker placement: rest blended toward the cast stance by
## palm + flick, the stance itself picked by their ratio; the palm stance
## blends toward "both raised" by `both`. Plus motion offsets (camera-space
## position, local rotation in degrees).
func _place_hand(side: float, palm: float, flick: float, both: float, pos_off := Vector3.ZERO,
		rot_off := Vector3.ZERO) -> void:
	var raised := _marker(side, "Raised").interpolate_with(_marker(side, "RaisedBoth"), both)
	var stance := raised.interpolate_with(_marker(side, "Flick"), flick / maxf(palm + flick, 0.0001))
	var t := _marker(side, "Rest").interpolate_with(stance, clampf(palm + flick, 0.0, 1.0))
	t.origin += pos_off
	t.basis = t.basis * Basis.from_euler(Vector3(deg_to_rad(rot_off.x), deg_to_rad(rot_off.y), deg_to_rad(rot_off.z)))
	t.basis = t.basis.scaled(Vector3.ONE * hand_scale)
	(_hands[side] as Node3D).transform = t


## Marker transform for a side (left = mirrored right unless mirror_left is off).
func _marker(side: float, kind: String) -> Transform3D:
	var use_left := side < 0.0 and not mirror_left
	var m := get_node_or_null(("Left" if use_left else "Right") + kind) as Node3D
	var t := m.transform if m else _default_marker(kind)
	t.basis = t.basis.orthonormalized()
	if side < 0.0 and not use_left:
		t = MIRROR_X * t * MIRROR_X
	return t


## Fallback placements if a marker node is missing.
func _default_marker(kind: String) -> Transform3D:
	match kind:
		"Raised":
			return Transform3D(Basis.from_euler(Vector3(deg_to_rad(68), deg_to_rad(18), deg_to_rad(-4))),
				Vector3(0.105, -0.09, -0.36))
		"RaisedBoth":
			return Transform3D(Basis(Vector3.BACK, deg_to_rad(-16)) *
				Basis.from_euler(Vector3(deg_to_rad(68), deg_to_rad(4), deg_to_rad(-4))), Vector3(0.18, -0.09, -0.36))
		"Flick":
			return Transform3D(Basis.from_euler(Vector3(deg_to_rad(28), deg_to_rad(12), deg_to_rad(-10))),
				Vector3(0.19, -0.115, -0.34))
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(16), deg_to_rad(10), deg_to_rad(-14))),
		Vector3(0.15, -0.165, -0.29))


## Editor: show the chosen placement (no walk/look motion), fingers snapped.
## "Flick (animated)" plays the flick on both hands so you can place RightFlick.
func _editor_preview(delta: float) -> void:
	if _hands.is_empty():
		return
	var flicking := editor_preview == 3
	var palm_r := 1.0 if editor_preview == 1 or editor_preview == 2 else 0.0
	var palm_l := 1.0 if editor_preview == 2 else 0.0
	var both := minf(palm_r, palm_l)
	for side: float in _hands:
		var cp := palm_r if side > 0.0 else palm_l
		var cf := 1.0 if flicking else 0.0
		if flicking:
			if not _flick_on[side]:
				_flick_on[side] = true
				_flick_t[side] = 0.0 if side > 0.0 else flick_period * 0.5
			_flick_t[side] += delta
		else:
			_flick_on[side] = false
		var fl := _flick_eval(side, _flick_t[side])
		_place_hand(side, cp, cf, both, (fl["pos"] as Vector3) * cf, (fl["rot"] as Vector3) * cf)
		_pose[side] = start_pose
		var wrist := lerpf(wrist_droop_deg, raised_wrist_deg, cp)
		wrist = lerpf(wrist, flick_wrist_deg + float(fl["wrist"]), cf)
		_apply_fingers(side, 0.0, cp, cf, fl["fingers"], wrist, true)


func _apply_fingers(side: float, delta: float, palm: float, flick: float, flick_fingers: Dictionary,
		wrist_deg: float, snap := false) -> void:
	var skel: Skeleton3D = _skel[side]
	var bones: Dictionary = _bones[side]
	var rest: Dictionary = _rest[side]
	var target: Dictionary = POSES[_pose[side]]
	# The flick is already shaped in time: follow it directly, don't smooth it away.
	var k := 1.0 if snap else lerpf(1.0 - exp(-pose_speed * delta), 1.0, flick)

	var hb: int = bones["hand"]
	skel.set_bone_pose_rotation(hb, rest[hb] * Quaternion(Vector3.RIGHT, deg_to_rad(wrist_deg)))

	for fi in FINGER_NAMES.size():
		var finger: String = FINGER_NAMES[fi]
		var tgt: Array = target[finger]
		var open_tgt: Array = POSES["open"][finger]
		var fl: Array = flick_fingers[finger]
		var cur: Array = _cur[side][finger]
		# Idle: a slow wave through the fingers so they never freeze.
		var idle := sin(_t * 1.3 - fi * 0.7 + side) * 2.0 * (1.0 - clampf(palm + flick, 0.0, 1.0))
		for j in 3:
			var goal := lerpf(float(tgt[0][j]), float(open_tgt[0][j]), palm) + idle
			goal = lerpf(goal, float(fl[j]), flick)
			goal = lerpf(goal, float(GRIP[finger][j]), _ledge)
			cur[j] = lerpf(cur[j], goal, k)
		var splay := lerpf(float(tgt[1]), float(open_tgt[1]) * 1.4, palm)
		splay = lerpf(lerpf(splay, float(fl[3]), flick), float(GRIP[finger][3]), _ledge)
		cur[3] = lerpf(cur[3], splay, k)
		var idx: Array = bones[finger]
		for j in 3:
			var b: int = idx[j]
			var q := Quaternion(Vector3.RIGHT, -deg_to_rad(cur[j]))
			if j == 0:
				q = Quaternion(Vector3.BACK, -deg_to_rad(cur[3]) * side) * q
			skel.set_bone_pose_rotation(b, rest[b] * q)


# --- Setup -------------------------------------------------------------------

func _setup_hand(model: Node, side: float) -> void:
	var tag := "Right" if side > 0.0 else "Left"
	var sfx := ".R" if side > 0.0 else ".L"
	var armature := model.find_child(tag + "Hand", true, false) as Node3D
	assert(armature != null, "fp_hands.glb has no %sHand node" % tag)
	var skel := armature.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D

	var pivot := Node3D.new()
	pivot.name = tag + "Hand"
	add_child(pivot)
	armature.get_parent().remove_child(armature)
	armature.owner = null
	for n in armature.find_children("*", "", true, false):
		n.owner = null
	armature.transform = Transform3D.IDENTITY
	pivot.add_child(armature)
	_hands[side] = pivot
	_skel[side] = skel

	var bones := {"hand": _bone(skel, "hand" + sfx)}
	var rest := {bones["hand"]: skel.get_bone_rest(bones["hand"]).basis.get_rotation_quaternion()}
	var cur := {}
	for finger in FINGER_NAMES:
		var idx := []
		for j in 3:
			var b := _bone(skel, "%s_%02d%s" % [finger, j + 1, sfx])
			idx.append(b)
			rest[b] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		bones[finger] = idx
		cur[finger] = [0.0, 0.0, 0.0, 0.0]
	_bones[side] = bones
	_rest[side] = rest
	_cur[side] = cur
	_pose[side] = start_pose

	var albedo := right_albedo if side > 0.0 else left_albedo
	for mi: MeshInstance3D in armature.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = FP_LAYER
		if mi.name.ends_with("Mesh"):
			mi.material_override = _toon(albedo, Color.WHITE)
		elif mi.name.ends_with("Sleeve"):
			mi.material_override = _toon(null, Color(0.20, 0.21, 0.27))
		elif mi.name.ends_with("Cuff"):
			var glow := StandardMaterial3D.new()
			glow.albedo_color = Color.WHITE
			glow.emission_enabled = true
			glow.emission = cuff_glow
			glow.emission_energy_multiplier = cuff_glow_energy
			mi.material_override = glow


func _bone(skel: Skeleton3D, bone_name: String) -> int:
	var b := skel.find_bone(bone_name)
	if b < 0:
		b = skel.find_bone(bone_name.replace(".", "_"))
	assert(b >= 0, "Hand skeleton is missing bone " + bone_name)
	return b


func _toon(albedo: Texture2D, color: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://materials/toon_hand.gdshader")
	if albedo:
		m.set_shader_parameter("albedo_tex", albedo)
	m.set_shader_parameter("base_color", color)
	var outline := ShaderMaterial.new()
	outline.shader = preload("res://materials/toon_outline.gdshader")
	outline.set_shader_parameter("thickness", ink_thickness / hand_scale)
	m.next_pass = outline
	return m
