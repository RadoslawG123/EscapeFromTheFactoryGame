extends Node2D

@onready var player: Player = %Player

## Root script of the game level.
## Restores the saved game state once all child nodes (player, GUI) are ready
## and reports gameplay events of this level to Telemetry.
func _ready() -> void:
	# Telemetry is connected here, not in the player script: the main menu has
	# its own player instance, and deaths there must not be reported.
	# Connected first, so the death is recorded before its effects (lost coins).
	player.died.connect(_on_player_died)
	# Coins picked but not secured yet are lost when the player dies.
	player.died.connect(SaverLoader.lose_pending_coins)
	
	if FileAccess.file_exists("user://savegame.tres"):
		SaverLoader.load_game()


## Reports the death with the player's position in level coordinates
## (local to this Game node, the same as positions shown in the editor).
func _on_player_died() -> void:
	var position_in_level := to_local(player.global_position)
	Telemetry.track("player_died", {
		"x": position_in_level.x,
		"y": position_in_level.y,
	})
