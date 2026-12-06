extends Control

@onready var deathsLabel: Label = $MarginContainer/VBoxContainer/HBoxContainer/DeathsLabel
@onready var timeLabel: Label = $MarginContainer/VBoxContainer/HBoxContainer2/TimeLabel
@onready var coinsLabel: Label = $MarginContainer/VBoxContainer/HBoxContainer3/CoinsLabel
@onready var timer: Timer = $Timer

var start: bool = false
var seconds: int = 0
var h: int
var m: int
var s: int
var total_coins: int = 0

@export var player: Player

func _ready() -> void:
	total_coins = get_tree().get_nodes_in_group("Coins").size()

func _process(_delta: float) -> void:
	update()

func _on_timer_timeout() -> void:
	seconds += 1
	
	h = int(seconds / 3600)
	m = int(seconds / 60) - h * 60
	s = seconds - m * 60 - h * 3600

func update():
	deathsLabel.text = str(player.deaths)
	
	var secured := SaverLoader.secured_coins.size()
	var pending := SaverLoader.pending_coins.size()
	if pending > 0:
		coinsLabel.text = "%d+%d/%d" % [secured, pending, total_coins]
	else:
		coinsLabel.text = "%d/%d" % [secured, total_coins]
	
	if seconds > 0:
		if seconds < 3600:
			timeLabel.text = "%02d:%02d" % [m, s]
		else:
			timeLabel.text = "%02d:%02d:%02d" % [h, m, s]
