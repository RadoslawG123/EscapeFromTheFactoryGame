extends Node2D

@onready var coin_id: String = str(get_path())

func _ready() -> void:
	if coin_id in SaverLoader.collected_coins_ids:
		queue_free()

func _on_area_player_entered(body: Node2D) -> void:
	if body.name == "Player":
		SaverLoader.current_bonus_coins += 1
		print("BONUS COINS:", SaverLoader.current_bonus_coins)
		
		if not coin_id in SaverLoader.collected_coins_ids:
			SaverLoader.collected_coins_ids.append(coin_id)
		
		queue_free()
