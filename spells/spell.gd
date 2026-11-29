class_name Spell
extends Resource
## A spell the player can select and cast: its name, how the hand moves
## while casting it, its tuning numbers (in subclasses), and a factory for the
## runtime SpellCast that does the work. Each spell is a .tres of a Spell
## subclass (see spells/fire/); list it in the player's SpellCaster.spells and
## it shows up on the spell bar.
##
## To add a spell: subclass Spell (numbers as @export vars), subclass
## SpellCast (behaviour), return it from create_cast(), make a .tres.

## How the casting hand moves (matches fp_hands.gd CastStyle).
enum HandStyle { PALM, FLICK }

@export var id: StringName = &""
@export var display_name := "Spell"
@export_multiline var description := ""
@export var element: StringName = &"fire"
## PALM = hand raised palm-out while held; FLICK = repeating flicks, the spell
## gets on_flick() at every snap.
@export var hand_style: HandStyle = HandStyle.PALM
@export var icon_color := Color(1.0, 0.5, 0.15)


## The runtime object for one cast by one hand. Override in each spell.
func create_cast() -> SpellCast:
	push_error("Spell '%s' does not implement create_cast()" % display_name)
	return SpellCast.new()
