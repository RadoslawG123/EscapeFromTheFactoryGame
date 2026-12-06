extends Node2D

@onready var player: Player = %Player

## Root script of the game level.
## Restores the saved game state once all child nodes (player, GUI) are ready.
func _ready() -> void:
	# Coins picked but not secured yet are lost when the player dies.
	player.died.connect(SaverLoader.lose_pending_coins)
	
	if FileAccess.file_exists("user://savegame.tres"):
		SaverLoader.load_game()
