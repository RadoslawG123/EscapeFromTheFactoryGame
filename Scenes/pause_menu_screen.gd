extends Control

## Pauses the whole game and shows the pause menu.
## Called by SaverLoader on Esc and on window close request;
## reason ("esc" or "window_close") is sent with game_paused (D32).
## Uses the SceneTree pause: every pausable node stops (physics, timers,
## animations, moving blocks, conveyor obstacles). This menu runs only while
## paused (process_mode = When Paused, set in pause_menu_screen.tscn).
func pause_game(reason: String) -> void:
	# Already paused: the window's close button can still reach SaverLoader in
	# the pause menu (the pause stops processing, not notifications), and a
	# second game_paused for the same pause would be false.
	if get_tree().paused:
		return
	visible = true
	get_tree().paused = true
	if _is_level_in_progress():
		Telemetry.track("game_paused", {"reason": reason})

func _on_play_button_pressed() -> void:
	visible = false
	get_tree().paused = false
	if _is_level_in_progress():
		Telemetry.track("game_resumed")

func _on_exit_button_pressed() -> void:
	if _is_level_in_progress():
		_track_level_exited()
	# Unpause first: the pause flag belongs to the SceneTree, not to the scene,
	# so the main menu would start paused otherwise.
	get_tree().paused = false
	SaverLoader.save_game()
	get_tree().change_scene_to_file("res://Scenes/main_menu.tscn")

## False on the end screen: after the level is completed the pause menu still
## works, but pausing, resuming and leaving are no longer part of the gameplay,
## so no game_paused, game_resumed or level_exited is sent (decision 19.12).
func _is_level_in_progress() -> bool:
	return not SaverLoader.game_completed

## Reports where the player left the level: the segment and the position in
## level coordinates (local to the Game node, the root of the current scene),
## the same as in player_died.
func _track_level_exited() -> void:
	var player: Player = get_tree().get_first_node_in_group("Player")
	var level: Node2D = get_tree().current_scene
	var position_in_level := level.to_local(player.global_position)
	Telemetry.track("level_exited", {
		"segment": SaverLoader.last_checkpoint,
		"x": position_in_level.x,
		"y": position_in_level.y,
	})
