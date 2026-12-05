extends Node

var current_bonus_coins: int = 0
var collected_coins_ids: Array = []
var last_checkpoint: int = 0

func _ready() -> void:
	if FileAccess.file_exists("user://savegame.tres"):
		load_game()
	else:
		print("Game not load.")

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_pause_game()

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("exit"):
		_pause_game()

## Opens the pause menu if the current scene has one
## (the main menu and the controls screen do not).
func _pause_game() -> void:
	var pause_menu = get_tree().get_first_node_in_group("PauseMenuScreen")
	if pause_menu != null:
		pause_menu.pause_game()

func save_game():
	## Instances
	var player: Player = get_tree().get_first_node_in_group("Player")
	var gui: Control = get_tree().get_first_node_in_group("GUI")
	
	var saved_game: SavedGame = SavedGame.new()
	
	if player != null and gui != null:
		saved_game.checkpoint_position = player.checkpointPosition
		saved_game.deaths = player.deaths
		saved_game.game_time = gui.seconds
	else:
		if FileAccess.file_exists("user://savegame.tres"):
			var old_save = load("user://savegame.tres")
			saved_game.checkpoint_position = old_save.checkpoint_position
			saved_game.deaths = old_save.deaths
			saved_game.game_time = old_save.game_time
	
	saved_game.last_checkpoint = last_checkpoint
	saved_game.bonus_coins = current_bonus_coins
	saved_game.collected_coins_ids = collected_coins_ids
		
	ResourceSaver.save(saved_game, "user://savegame.tres")
	print("The game is saved!")
	
func load_game():
	var saved_game:SavedGame = load("user://savegame.tres")
	
	# Some variables to gloabl variables
	current_bonus_coins = saved_game.bonus_coins
	collected_coins_ids = saved_game.collected_coins_ids
	last_checkpoint = saved_game.last_checkpoint
	
	## Instances
	var player: Player = get_tree().get_first_node_in_group("Player")
	var gui: Control = get_tree().get_first_node_in_group("GUI")
	
	## Checking if player and gui are rechable then loading variables
	if player != null and gui != null:
		player.position = saved_game.checkpoint_position
		player.checkpointPosition = saved_game.checkpoint_position
		player.deaths = saved_game.deaths
		gui.seconds = saved_game.game_time
