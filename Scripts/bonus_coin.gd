extends Node2D

## Segment number of this coin, taken from the node name "CoinN" (N = number
## of the checkpoint that starts the segment); 0 means the name has no number.
var segment: int = 0

@onready var player: Player = %Player

func _ready() -> void:
	segment = String(name).to_int()
	if segment <= 0:
		push_warning("Coin %s has no segment number in its name" % get_path())
	
	# Coins secured in a loaded game stay hidden.
	if segment in SaverLoader.secured_coins:
		visible = false
	
	player.respawned.connect(_on_player_respawned)

func _on_area_player_entered(body: Node2D) -> void:
	# A hidden coin (picked or secured) ignores the player. The pickup area stays
	# on all the time: switching it off and on while the player is teleported
	# to the checkpoint makes physics report a false entry at the old position.
	# A dead player cannot pick up coins (death animation over a coin).
	if body.name == "Player" and visible and player.state != Player.States.DEAD:
		visible = false
		SaverLoader.pick_coin(segment)

## A coin lost on death comes back when the player respawns.
func _on_player_respawned() -> void:
	var lost := segment not in SaverLoader.secured_coins and segment not in SaverLoader.pending_coins
	if not visible and lost:
		visible = true
