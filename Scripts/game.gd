extends Node2D

## Root script of the game level.
## Restores the saved game state once all child nodes (player, GUI) are ready.
func _ready() -> void:
	if FileAccess.file_exists("user://savegame.tres"):
		SaverLoader.load_game()
