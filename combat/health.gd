class_name Health
extends Node
## Hit points of a living thing (the player, an enemy). Put it as a direct
## child of the body; Health.of(body) finds it (spells use that to hurt
## whatever they hit). Damage comes in through damage(); the body listens to
## `damaged` / `died`.

signal damaged(amount: float, kind: StringName, from: Vector3)
signal healed(amount: float)
signal died

@export var max_hp := 100.0
## Seconds without damage before regeneration starts (0 = never regenerates).
@export var regen_delay := 0.0
## HP per second regenerated once regen_delay has passed.
@export var regen_rate := 0.0

var hp := 100.0
var dead := false
## Seconds since the last damage.
var since_hit := 1e9


## The Health of `node` (itself or a direct child), or null.
static func of(node: Object) -> Health:
	if node is Health:
		return node
	if node is Node:
		for c in (node as Node).get_children():
			if c is Health:
				return c
	return null


func _ready() -> void:
	hp = max_hp


func fraction() -> float:
	return clampf(hp / max_hp, 0.0, 1.0) if max_hp > 0.0 else 0.0


## Takes `amount` HP. `kind` is what hurt it (&"fire", &"impact", ...),
## `from` where from (for hit direction effects).
func damage(amount: float, kind := &"", from := Vector3.ZERO) -> void:
	if dead or amount <= 0.0:
		return
	hp = maxf(hp - amount, 0.0)
	since_hit = 0.0
	damaged.emit(amount, kind, from)
	if hp <= 0.0:
		dead = true
		died.emit()


func heal(amount: float) -> void:
	if dead or amount <= 0.0 or hp >= max_hp:
		return
	var before := hp
	hp = minf(hp + amount, max_hp)
	healed.emit(hp - before)


func _process(delta: float) -> void:
	since_hit += delta
	if regen_delay > 0.0 and regen_rate > 0.0 and since_hit >= regen_delay:
		heal(regen_rate * delta)
