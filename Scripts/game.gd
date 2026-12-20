extends Node2D

## Scene of the conveyor-belt spikes (OB_SPIKES, OB_SPIKES2... in the level).
const CONVEYOR_SPIKES_SCENE := "res://Scenes/Obstacles/OB_Spikes.tscn"
## Seconds between heartbeat events (D32).
const HEARTBEAT_INTERVAL := 15.0

@onready var player: Player = %Player

# Sends heartbeat; created in _ready().
var _heartbeat_timer: Timer

## Root script of the game level.
## Restores the saved game state once all child nodes (player, GUI) are ready
## and reports gameplay events of this level to Telemetry.
func _ready() -> void:
	# Telemetry is connected here, not in the player script: the main menu has
	# its own player instance, and deaths there must not be reported.
	# Connected first, so the death is recorded before its effects (lost coins).
	player.died.connect(_on_player_died)
	# Coins picked but not secured yet are lost when the player dies.
	# unbind(1) drops the signal's argument (killer): lose_pending_coins()
	# takes no arguments and would not be called with one.
	player.died.connect(SaverLoader.lose_pending_coins.unbind(1))
	
	# Continue is possible only with a save file; Start deletes it
	# (SaverLoader.start_new_game) before the level is opened.
	var continuing := FileAccess.file_exists("user://savegame.tres")
	if continuing:
		SaverLoader.load_game()
	# After load_game(): segment is the last checkpoint from the save
	# (0 in a new game, before the first checkpoint is reached).
	Telemetry.track("level_started", {
		"mode": "continue" if continuing else "new_game",
		"segment": SaverLoader.last_checkpoint,
	})

	# Created in code, not in the scene. Like the rest of the level it is
	# pausable: it stands still in the pause menu (no heartbeat in pause, D32)
	# and goes on from where it stopped. The first heartbeat comes after 15 s.
	_heartbeat_timer = Timer.new()
	_heartbeat_timer.wait_time = HEARTBEAT_INTERVAL
	_heartbeat_timer.timeout.connect(_on_heartbeat_timeout)
	add_child(_heartbeat_timer)
	_heartbeat_timer.start()


## Reports the death with the player's position in level coordinates
## (local to this Game node, the same as positions shown in the editor),
## the segment and the obstacle that killed the player (D32).
func _on_player_died(killer: Node2D) -> void:
	var death := _death_cause(killer)
	if death.is_empty():
		return

	var position_in_level := to_local(player.global_position)
	Telemetry.track("player_died", {
		"x": position_in_level.x,
		"y": position_in_level.y,
		"segment": SaverLoader.last_checkpoint,
		"cause": death["cause"],
		"obstacle": death["obstacle"],
	})


## Shows that the level is still being played (D32): when the events of a
## session stop without level_exited, the last heartbeat tells roughly when
## and where the player stopped playing (e.g. the game crashed or was killed).
func _on_heartbeat_timeout() -> void:
	# On the end screen the level is no longer played: stop for good.
	if SaverLoader.game_completed:
		_heartbeat_timer.stop()
		return

	var position_in_level := to_local(player.global_position)
	Telemetry.track("heartbeat", {
		"segment": SaverLoader.last_checkpoint,
		"x": position_in_level.x,
		"y": position_in_level.y,
	})


## Tells what killed the player: returns {"cause": ..., "obstacle": ...} with
## the values expected by the API (DeathCause in events.py), or an empty
## dictionary for an unknown body. killer is the body that touched the
## player's SpikesHitbox:
## - the TileMap itself, for spikes drawn as tiles,
## - the AnimatableBody2D inside a moving block (movingBlock_*, group
##   MovingBlocks); the obstacle is the block, so the name of its parent,
## - the root of an OB_Spikes.tscn instance, for spikes on the conveyor belt.
func _death_cause(killer: Node2D) -> Dictionary:
	if killer is TileMap:
		return {"cause": "tile_spikes", "obstacle": String(killer.name)}

	var parent := killer.get_parent()
	if parent != null and parent.is_in_group("MovingBlocks"):
		return {"cause": "moving_block", "obstacle": String(parent.name)}

	if killer.scene_file_path == CONVEYOR_SPIKES_SCENE:
		return {"cause": "conveyor_spikes", "obstacle": String(killer.name)}

	# A new kind of deadly obstacle in the level: the event model (D32) has no
	# cause for it, so the API would reject the event anyway.
	push_error("Telemetry: unknown cause of death %s, player_died not sent."
			% killer.get_path())
	return {}
