extends Control

@onready var load_button: Button = $CanvasLayer/UILayer/VBoxContainerButtons/LoadButton

func _ready() -> void:
	get_tree().set_auto_accept_quit(true)
	
	## Disable button 'continue' while savegame.tres file does not exist.
	load_button.disabled = not FileAccess.file_exists("user://savegame.tres")
	
## Load
func _on_load_button_pressed() -> void:
	get_tree().set_auto_accept_quit(false)
	
	## Changing scene to "game"
	get_tree().change_scene_to_file("res://Scenes/game.tscn")

## Start
func _on_start_button_pressed() -> void:
	SaverLoader.start_new_game()
	
	get_tree().set_auto_accept_quit(false)
	
	## Changing scene to "game"
	get_tree().change_scene_to_file("res://Scenes/game_controls_screen.tscn")

## Exit
func _on_exit_button_pressed() -> void:
	get_tree().quit()
