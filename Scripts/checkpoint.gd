extends Node2D

@onready var player: Player = %Player
@onready var sprite: Sprite2D = $Sprite2D

## Checkpoint number in the level (1 = start, then in the order the player reaches them).
## Must be unique and greater than 0
var index: int = 0

const ACTIVE_TEXTURE := preload("res://Assets/Others/Map_Markers_Flagpole.png")

func _ready() -> void:
	# Adding index as a number based on name of the checkpoint in scene tree
	index = String(name).to_int()
	
	if index <= 0:
		push_warning("Checkpoint %s has no index set" % get_path())
	# Checkpoints already reached in a loaded game show the raised flag.
	elif index <= SaverLoader.last_checkpoint:
		sprite.texture = ACTIVE_TEXTURE

func _on_body_entered(body: Node2D) -> void:
	# Activate only checkpoints further than the last one reached:
	# ignores respawning inside the current checkpoint and walking back.
	if body.name == "Player" and index > SaverLoader.last_checkpoint:
		SaverLoader.last_checkpoint = index
		Telemetry.track("checkpoint_reached", {"checkpoint": index})
		SaverLoader.secure_pending_coins(index)
		player.checkpointPosition = position
		sprite.texture = ACTIVE_TEXTURE
		SaverLoader.save_game()
