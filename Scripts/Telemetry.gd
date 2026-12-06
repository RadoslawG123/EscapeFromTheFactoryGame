extends Node

## Telemetry client (D2), registered as the autoload "Telemetry".
## Builds gameplay events in the format expected by POST /events of the
## telemetry API (events.py in game-telemetry-pipeline). Sending them comes in
## step 4a-3; for now track() only prints the event.
##
## Usage: Telemetry.track("player_died", {"x": 120.0, "y": -48.0})
##
## Configuration (Project Settings, saved in project.godot):
## - application/config/version: game version sent with every event (D3),
## - telemetry/enabled: when false, track() does nothing and no file is created,
## - telemetry/api_url: address of POST /events.

const SETTING_ENABLED := "telemetry/enabled"
const SETTING_API_URL := "telemetry/api_url"
const SETTING_VERSION := "application/config/version"

## File with the player ID. Kept apart from the save game, so starting a new
## game does not create a new player.
const PLAYER_FILE := "user://telemetry.cfg"

## Version of the event format; must match schema_version in events.py.
const SCHEMA_VERSION := 1

var enabled := false
var api_url := ""
var game_version := ""
## Random pseudonymous ID of this game installation (D5), kept between launches.
var player_id := ""
## Random ID of this launch of the game, from start to exit.
var session_id := ""

var _crypto := Crypto.new()
# Lower-case UUID as written by _uuid_v4(), e.g. 3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f708192.
var _uuid_regex := RegEx.create_from_string(
	"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
)


func _ready() -> void:
	enabled = ProjectSettings.get_setting(SETTING_ENABLED, false)
	if not enabled:
		print("Telemetry is disabled.")
		return

	game_version = ProjectSettings.get_setting(SETTING_VERSION, "")
	api_url = ProjectSettings.get_setting(SETTING_API_URL, "")
	# Without these values every event would be rejected by the API (422)
	# or could not be sent at all, so telemetry is switched off instead.
	if game_version.is_empty() or api_url.is_empty():
		push_error("Telemetry disabled: set %s and %s in Project Settings."
				% [SETTING_VERSION, SETTING_API_URL])
		enabled = false
		return

	player_id = _load_or_create_player_id()
	session_id = _uuid_v4()
	print("Telemetry enabled: player %s, session %s, started at %s"
			% [player_id, session_id, _utc_now()])


## Records one gameplay event. event_type is the event name (D19), fields are
## the event's own fields, e.g. {"x": 120.0, "y": -48.0} for player_died.
## The envelope (D18) is created here, once: retries in step 4a-3 will send the
## same event_id and occurred_at, so the API can drop duplicates (D27).
func track(event_type: String, fields: Dictionary = {}) -> void:
	if not enabled:
		return

	var event := {
		"event_id": _uuid_v4(),
		"event_type": event_type,
		"schema_version": SCHEMA_VERSION,
		"player_id": player_id,
		"session_id": session_id,
		"occurred_at": _utc_now(),
		"game_version": game_version,
	}
	# merge() skips keys that already exist, so an event field cannot replace
	# an envelope field by mistake.
	event.merge(fields)

	print("Telemetry event: ", JSON.stringify(event))


## Returns the player ID saved in PLAYER_FILE, or creates and saves a new one
## (first launch, deleted file, or a value that is not a valid UUID).
func _load_or_create_player_id() -> String:
	var config := ConfigFile.new()
	if config.load(PLAYER_FILE) == OK:
		var saved_id = config.get_value("telemetry", "player_id", "")
		if saved_id is String and _uuid_regex.search(saved_id) != null:
			return saved_id

	var new_id := _uuid_v4()
	config.set_value("telemetry", "player_id", new_id)
	var save_error := config.save(PLAYER_FILE)
	if save_error != OK:
		# The ID still works for this launch; the next launch creates a new one.
		push_warning("Telemetry: could not save %s (error %d)." % [PLAYER_FILE, save_error])
	return new_id


## Random UUID version 4 (RFC 9562), e.g. "3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f708192".
## Godot has no built-in UUID generator. The bytes come from Crypto, a
## cryptographically secure source, so IDs of different players do not collide (D27).
func _uuid_v4() -> String:
	var bytes := _crypto.generate_random_bytes(16)
	print("BYTES | Before:", bytes[6], " ", bytes[8])
	bytes[6] = (bytes[6] & 0x0f) | 0x40  # version 4: first hex digit of the 3rd group is "4"
	bytes[8] = (bytes[8] & 0x3f) | 0x80  # RFC variant: 4th group starts with 8, 9, a or b
	print("BYTES | After:", bytes[6], " ", bytes[8])
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [
		hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4),
		hex.substr(16, 4), hex.substr(20, 12),
	]


## Current UTC time in ISO 8601 with milliseconds, e.g. "2026-12-06T12:17:16.437Z".
## "Z" marks UTC; the API rejects times without a timezone.
func _utc_now() -> String:
	var unix_time := Time.get_unix_time_from_system()  # seconds since 1970-01-01 UTC, with a fraction
	var seconds := int(unix_time)
	var millis := int((unix_time - seconds) * 1000.0)
	return "%s.%03dZ" % [Time.get_datetime_string_from_unix_time(seconds), millis]
