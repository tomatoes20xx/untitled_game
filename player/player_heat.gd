class_name PlayerHeat
extends BodyHeat
## The player's BodyHeat: fire reaching the player drives the burn flash at
## the screen edges (HandHUD) and hurts the player's Health.


func _ready() -> void:
	super()
	add_to_group(&"player_heat")
