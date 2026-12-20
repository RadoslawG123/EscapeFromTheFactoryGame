extends CharacterBody2D

class_name Player

## Signals
# Emitted once when the player dies (start of the death animation).
# killer is the body that touched the spikes hitbox (a TileMap or an obstacle);
# the level script uses it to tell what killed the player (telemetry, D32).
signal died(killer: Node2D)
# Emitted when the player has been moved back to the respawn point.
signal respawned

## Exported variables
@export var STARTING_POSITION := Vector2(-14.0, -9.0)
@export var SPEED := 10400

@export var JUMP_VELOCITY := -30000
@export var JUMPPAD_VELOCITY := -38000
@export var START_GRAVITY := 1700
@export var COYOTE_TIME := 100 # in ms
@export var JUMP_BUFFER_TIME := 100 # in ms
@export var JUMP_CUT_MULTIPLIER := 0.4
@export var AIR_HANG_MULTIPLIER := 0.93
@export var AIR_HANG_THRESHOLD := 50
@export var Y_SMOOTHING := 0.8
@export var AIR_X_SMOOTHING := 0.1
@export var MAX_FALL_SPEED := 25000

@export var tile_map: TileMap

## Objects variables
@onready var death_timer: Timer = $Timers/DeathTimer
@onready var sprite: AnimatedSprite2D = $"AnimatedSprite2D"
@onready var dash_timer: Timer = $Timers/DashTimer
@onready var dash_cooldawn: Timer = $Timers/DashCooldawn
@onready var wall_jump_timer: Timer = $Timers/WallJumpTimer
@onready var collision_shape: CollisionShape2D = $CollisionShape
@onready var spikes_collision_shape: CollisionShape2D = $SpikesHitbox/SpikesCollisionShape
@onready var left_up: RayCast2D = $Raycasts/LeftUp
@onready var left_bottom: RayCast2D = $Raycasts/LeftBottom
@onready var right_up: RayCast2D = $Raycasts/RightUp
@onready var right_bottom: RayCast2D = $Raycasts/RightBottom

## States variables and enumerations
enum States {
	IDLE,
	RUN,
	JUMP,
	AIR,
	DEAD,
	DASH,
	WALL
}
@onready var state: States = States.AIR

## Dash variables
var dashSpeed := 15000
var dashDistance := 1000
var isDashing := false
var canDash := true
var prev_direction := 1.0

## WallJump variables
var doWallJump := false
var wallJumpTimerActive := false
var prevPosition := STARTING_POSITION

## Other variables
var prevVelocity := Vector2.ZERO
var lastFloorMsec := 0
var wasOnFloor := false
var lastJumpQueueMsec: int
var gravity: int = START_GRAVITY
var onTheSpikes := false
var jumpPadActivate := false
var doubleJumpActive := true
var deaths: int = 0
var checkpointPosition := STARTING_POSITION

func _ready():
	set_meta("tag", "player")
	# Default respawn point is where the player is placed in the scene.
	# Checkpoints and loading a saved game overwrite it later.
	checkpointPosition = position

func _physics_process(delta):
	#print("isDashing: ", isDashing)
	#print("canDash: ", canDash)
	#print("state: ", state)

	## Direction
	var direction = Input.get_axis("move_left", "move_right")
	if direction != 0 and state != States.WALL:
		prev_direction = direction
	
	#if Input.is_action_just_pressed("reload"):
		#get_tree().reload_current_scene()
	#if Input.is_action_just_pressed("exit"):
		#get_tree().quit()
	
	## Spikes
	#var tile_pos = tile_map.local_to_map(global_position)
	#var tile_data = tile_map.get_cell_tile_data(0, tile_pos)
	#if tile_data and tile_data.get_custom_data("Spikes") == true and onTheSpikes == false:
		#die()

	## Falling and calculating time for coyote time
	if is_on_floor():
		lastFloorMsec = Time.get_ticks_msec()
	elif state != States.JUMP and state != States.AIR and state != States.DEAD and state != States.DASH and state != States.WALL:
		state = States.AIR
		sprite.play("Jump") #fall
	
	## All States 
	match state:
		## Jump
		States.JUMP:
			if not jumpPadActivate:
				velocity.y = JUMP_VELOCITY * delta
				if not doubleJumpActive:
					sprite.play("Jump")
				else:
					sprite.play("AirIdle")
			else:
				velocity.y = JUMPPAD_VELOCITY * delta
				sprite.play("Jump")
			
			state = States.AIR
		## Air
		States.AIR:
			## Action - Wall Jump
			if ((Input.is_action_pressed("move_left") and leftRaycasts()) or 
			(Input.is_action_pressed("move_right") and rightRaycasts())) and is_on_wall_only():
				state = States.WALL
			
			#if prevPosition.y < position.y and (raycast_left.is_colliding() or raycast_right.is_colliding()):
				#state = States.WALL
				#print("Sliding: ", number)
				#number += 1
			
			## Action - Dash
			if Input.is_action_just_pressed("dash") and not isDashing and canDash:
				isDashing = true
				state = States.DASH
			
			## On the floor
			if is_on_floor():
				canDash = true
				jumpPadActivate = false
				doubleJumpActive = true
				state = States.IDLE
			
			## Jump cut by multiplier
			if Input.is_action_just_released("jump"):
				velocity.y *= JUMP_CUT_MULTIPLIER
			
			## Smooth air movement of X axis
			run(direction, delta)
			velocity.x = lerp(prevVelocity.x, velocity.x, AIR_X_SMOOTHING)
			
			## Action - Jump
			if Input.is_action_just_pressed("jump") and not isDashing:
				## Coyote Time
				if Time.get_ticks_msec() - lastFloorMsec < COYOTE_TIME and not jumpPadActivate and not doubleJumpActive:
					state = States.JUMP
				elif doubleJumpActive and not jumpPadActivate:
					doubleJumpActive = false
					state = States.JUMP
				else:
					lastJumpQueueMsec = Time.get_ticks_msec()
			
			## Gravity
			velocity.y += gravity * delta
			if abs(velocity.y) < AIR_HANG_THRESHOLD:
				gravity *= AIR_HANG_MULTIPLIER
			else:
				gravity = START_GRAVITY
				
		## Dash
		States.DASH:
			dash(delta)
			if raycasts():
				if is_on_floor():
					canDash = true
					state = States.IDLE
				else:
					state = States.AIR
					sprite.play("AirIdle")
				
		## Wall
		States.WALL:
			## Action - Jump
			if Input.is_action_just_pressed("jump"):
				doWallJump = true
			
			## Action - Fall
			if Input.is_action_just_pressed("crouch"):
				state = States.AIR
				sprite.play("AirIdle")
			
			if doWallJump:
				wall_jump(direction, delta)
			elif prevPosition.y < velocity.y and raycasts() and not is_on_floor() and state != States.AIR:
				wall_slide(delta)
			elif not is_on_floor():
				state = States.AIR
			else:
				state = States.IDLE
				
			## Gravity
			velocity.y += gravity * delta
			if abs(velocity.y) < AIR_HANG_THRESHOLD:
				gravity *= AIR_HANG_MULTIPLIER
			else:
				gravity = START_GRAVITY
		## Idle
		States.IDLE:
			doubleJumpActive = true 
			
			## Action - Jump or Run
			if Time.get_ticks_msec() - lastJumpQueueMsec < JUMP_BUFFER_TIME or Input.is_action_just_pressed("jump"): # jump buffer
				state = States.JUMP
			else:
				canDash = true
				velocity.x = 0
				sprite.play("Idle")
				if direction != 0:
					state = States.RUN
					
			## Action - Crouch
			if Input.is_action_pressed("crouch"):
				crouch()
			else:
				collision_shape.shape.size.y = 13.0
				collision_shape.position.y = 1.5
				spikes_collision_shape.position.y = 1.5
		## Run
		States.RUN:
			sprite.play("Run")
			run(direction, delta)
			canDash = true
			
			## State changes to IDLE or JUMP
			if direction == 0:
				state = States.IDLE
			elif Input.is_action_just_pressed("jump"): 
				state = States.JUMP
				
			## Action - Crouch
			if Input.is_action_pressed("crouch"):
				crouch()
			else:
				## Changing collision shape to smaller 
				collision_shape.shape.size.y = 13.0
				collision_shape.position.y = 1.5
				spikes_collision_shape.position.y = 1.5
		## Dead
		States.DEAD:
			velocity.x = 0
			velocity.y = 0

	## Y position smoothing
	if not jumpPadActivate:
		velocity.y = lerp(prevVelocity.y, velocity.y, Y_SMOOTHING)
	else:
		velocity.y = lerp(velocity.y, velocity.y, 0.1)
	
	## Max falling speed
	velocity.y = min(velocity.y, MAX_FALL_SPEED * delta)
	
	## Others
	wasOnFloor = is_on_floor()
	prevVelocity = velocity
	#prevPosition = position
	move_and_slide()

## Functions
func wall_slide(delta):
	velocity.x = 0
	velocity.y = SPEED/2.5 * delta
	sprite.play("WallSlide")

func wall_jump(direction, delta):
	doubleJumpActive = false
	jumpPadActivate = false
	
	if raycasts():
		#print(prev_direction)
		velocity.x = SPEED*1.3 * -prev_direction * delta
	velocity.y = JUMP_VELOCITY*1.1 * delta
	sprite.play("AirIdle")
	
	doWallJump = false
	#if not wallJumpTimerActive:
		#wallJumpTimerActive = true
		#wall_jump_timer.start()

func crouch():
	## Changing collision shape to smaller 
	collision_shape.shape.size.y = 7.0
	collision_shape.position.y = 4.5
	spikes_collision_shape.position.y = 4.5
	
	velocity.x = 0
	velocity.y = 0
	sprite.play("Crouch")

func dash(delta):
	if isDashing:
		canDash = false
		isDashing = false
		dash_timer.start()
		#dash_cooldawn.start()
		
	sprite.play("Dash")
	velocity.x = SPEED*2 * prev_direction * delta
	velocity.y = 0

func run(direction, delta):
	velocity.x = SPEED * direction * delta
	if not direction == 0:
		sprite.flip_h = direction < 0
	
## killer: the body that killed the player, passed on with the died signal.
func die(killer: Node2D):
	# Ignore further spike contacts while already dead (e.g. touching
	# tile spikes and a moving spike block at the same time).
	if state == States.DEAD:
		return
		
	deaths += 1
	onTheSpikes = true
	
	state = States.DEAD
	sprite.play("Die")
	death_timer.start()
	died.emit(killer)

func jump_pad():
	jumpPadActivate = true
	state = States.JUMP

## Timeout - dieing
func _on_timer_timeout() -> void:
	onTheSpikes = false
	
	isDashing = false
	canDash = true
	doubleJumpActive = true
	
	state = States.IDLE
	position = checkpointPosition
	respawned.emit()

## Timeout - changing state after dash perform
func _on_dash_timer_timeout() -> void:
	#print("Dash ends")

	if is_on_floor():
		canDash = true
		state = States.IDLE
	else:
		state = States.AIR
		sprite.play("AirIdle")

### Timeout - dash cooldawn
#func _on_dash_cooldawn_timeout() -> void:
	#canDash = true

## Touches the spikes
func _on_spikes_entered(body: Node2D) -> void:
	die(body)

func _on_wall_jump_timer_timeout() -> void:
	doWallJump = false
	wallJumpTimerActive = false

## Raycasts functions
func raycasts():
	return (left_up.is_colliding() or 
			left_bottom.is_colliding() or 
			right_up.is_colliding() or 
			right_bottom.is_colliding())

func leftRaycasts():
	return left_up.is_colliding() or left_bottom.is_colliding()
	
func rightRaycasts():
	return right_up.is_colliding() or right_bottom.is_colliding()
