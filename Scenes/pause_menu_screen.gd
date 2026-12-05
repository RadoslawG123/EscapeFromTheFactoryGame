extends Control

## Pauses the whole game and shows the pause menu.
## Called by SaverLoader on Esc and on window close request.
## Uses the SceneTree pause: every pausable node stops (physics, timers,
## animations, moving blocks, conveyor obstacles). This menu runs only while
## paused (process_mode = When Paused, set in pause_menu_screen.tscn).
func pause_game() -> void:
	visible = true
	get_tree().paused = true

func _on_play_button_pressed() -> void:
	visible = false
	get_tree().paused = false

func _on_exit_button_pressed() -> void:
	# Unpause first: the pause flag belongs to the SceneTree, not to the scene,
	# so the main menu would start paused otherwise.
	get_tree().paused = false
	SaverLoader.save_game()
	get_tree().change_scene_to_file("res://Scenes/main_menu.tscn")
