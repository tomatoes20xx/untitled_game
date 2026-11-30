class_name Arena
extends Node
## The fight: keeps count of the enemies and restarts the level - on R, or a
## few seconds after the player dies. HandHUD reads it for the enemy count
## and the end-of-round messages.

## Seconds between the player dying and the level restarting.
@export var restart_delay := 3.5

## Enemies there were at the start.
var total := 0
var _player_hp: Health
var _dead_t := 0.0


func _ready() -> void:
	add_to_group(&"arena")


func alive() -> int:
	return get_tree().get_nodes_in_group(&"enemy").size()


func player_dead() -> bool:
	return _player_hp != null and _player_hp.dead


func won() -> bool:
	return total > 0 and alive() == 0 and not player_dead()


## Seconds until the automatic restart (after the player died).
func restart_in() -> float:
	return maxf(restart_delay - _dead_t, 0.0)


func _process(delta: float) -> void:
	total = maxi(total, alive())
	if _player_hp == null or not is_instance_valid(_player_hp):
		_player_hp = Health.of(get_tree().get_first_node_in_group(&"player"))
	if player_dead():
		_dead_t += delta
		if _dead_t >= restart_delay:
			restart()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart"):
		restart()


func restart() -> void:
	set_process(false)
	ElementWorld.reset()
	get_tree().reload_current_scene.call_deferred()
