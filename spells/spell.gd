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
## What a Deflect whirlwind does to the spell when it comes at its caster.
enum Deflect {
	CATCH,     ## caught, spun round the hand and thrown back
	PASS,      ## goes straight through the whirlwind (too heavy, or nothing to hold)
	BACKFIRE,  ## blows up in the whirlwind - in the face of whoever raised it
}

@export var id: StringName = &""
@export var display_name := "Spell"
@export_multiline var description := ""
@export var element: StringName = &"fire"
## PALM = hand raised palm-out while held; FLICK = repeating flicks, the spell
## gets on_flick() at every snap.
@export var hand_style: HandStyle = HandStyle.PALM
@export var icon_color := Color(1.0, 0.5, 0.15)

## How an attack spell fares against the defences and what it does to
## whoever it hits. The defences read these instead of checking spell names,
## so a new spell only sets them. Defence spells (shield, deflect) ignore them.
## Honoured so far: on_deflect by projectiles (CATCH / PASS / BACKFIRE) and
## fire streams (BACKFIRE: the whirlwind turns into a fire whirl);
## shield_blocks by streams and air jets (a projectile that should pass a
## shield needs hooking up when the first one is made); knocks_down by
## projectile hits and air jets.
@export_group("Against defences")
@export var on_deflect: Deflect = Deflect.PASS
## True: a Water Shield stops it. False: it goes through the shield.
@export var shield_blocks := true
## Knocks whoever it hits off their feet: they can't move or cast until
## they are back up.
@export var knocks_down := false


## The runtime object for one cast by one hand. Override in each spell.
func create_cast() -> SpellCast:
	push_error("Spell '%s' does not implement create_cast()" % display_name)
	return SpellCast.new()
