extends Node

# Coins (segment numbers) secured by reaching the next checkpoint; saved in the save file.
var secured_coins: Array[int] = []
# Coins picked up but not secured yet; lost on death, never saved.
var pending_coins: Array[int] = []
var last_checkpoint: int = 0
# Set when the level is completed: the finished run is not saved again
# (e.g. by Exit in the pause menu on the end screen), so it cannot be continued.
var game_completed: bool = false

func _ready() -> void:
	if FileAccess.file_exists("user://savegame.tres"):
		load_game()
	else:
		print("Game not load.")

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_pause_game("window_close")

func _process(_delta: float) -> void:
	if Input.is_action_just_pressed("exit"):
		_pause_game("esc")

## Opens the pause menu if the current scene has one
## (the main menu and the controls screen do not).
## reason: what paused the game, sent with game_paused ("esc" or "window_close").
func _pause_game(reason: String) -> void:
	var pause_menu = get_tree().get_first_node_in_group("PauseMenuScreen")
	if pause_menu != null:
		pause_menu.pause_game(reason)

## Coin picked up: not secured until the next checkpoint (or the end of the level).
## coin: number of the coin, the same as the segment it lies in (node "CoinN").
func pick_coin(coin: int) -> void:
	if coin in pending_coins:
		return
	pending_coins.append(coin)
	# segment: where the player is now (the last checkpoint reached); usually
	# the same as coin, but not when the player went back for an earlier coin.
	Telemetry.track("coin_picked", {"coin": coin, "segment": last_checkpoint})

## Player died: all coins not secured yet are lost.
## Sends coin_lost only when there was something to lose (the API rejects an
## empty list). The level connects this after player_died, so it comes second.
func lose_pending_coins() -> void:
	if pending_coins.is_empty():
		return
	# duplicate(): the event is sent later, and the list is cleared right below;
	# without a copy the event would hold the same, already empty list.
	Telemetry.track("coin_lost", {"coins": pending_coins.duplicate()})
	pending_coins.clear()

## New checkpoint or the end of the level reached: picked coins become secured.
## checkpoint: number of the checkpoint, or LEVEL_END (8) from end_game_zone.gd
## at the end of the level. Sends coin_secured only when coins were picked.
func secure_pending_coins(checkpoint: int) -> void:
	if pending_coins.is_empty():
		return
	for coin in pending_coins:
		if coin not in secured_coins:
			secured_coins.append(coin)
	Telemetry.track("coin_secured", {
		"coins": pending_coins.duplicate(),
		"checkpoint": checkpoint,
	})
	pending_coins.clear()

## New game: removes the save file and resets the state of the previous run.
func start_new_game() -> void:
	_delete_save_file()
	secured_coins.clear()
	pending_coins.clear()
	last_checkpoint = 0
	game_completed = false

## Level completed: removes the save file and blocks saving until a new game,
## so the finished run cannot be continued and completed again.
## Coins stay in memory: the GUI and the end screen still show them.
func complete_game() -> void:
	game_completed = true
	_delete_save_file()

func _delete_save_file() -> void:
	if FileAccess.file_exists("user://savegame.tres"):
		DirAccess.open("user://").remove("savegame.tres")

func save_game():
	# A completed run is not saved again.
	if game_completed:
		return
	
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
	saved_game.secured_coins = secured_coins
		
	ResourceSaver.save(saved_game, "user://savegame.tres")
	print("The game is saved!")
	
func load_game():
	var saved_game:SavedGame = load("user://savegame.tres")
	
	# Some variables to gloabl variables
	secured_coins = saved_game.secured_coins.duplicate()
	pending_coins.clear()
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
