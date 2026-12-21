extends Node

## Telemetry client (D2), registered as the autoload "Telemetry".
## Builds gameplay events in the format expected by POST /events of the
## telemetry API (events.py in game-telemetry-pipeline) and sends them,
## one request at a time, in the order they happened (D20). When the API or
## its database is temporarily unreachable, the event is sent again later,
## after a delay that grows with every failed attempt (D34).
##
## Usage: Telemetry.track("checkpoint_reached", {"checkpoint": 3})
##
## Configuration (Project Settings, saved in project.godot):
## - application/config/version: game version sent with every event (D3),
## - telemetry/enabled: when false, track() does nothing and no file is created.
##   It is false in project.godot and switched on by the override
##   telemetry/enabled.debug=true, so telemetry works only in debug builds
##   (the editor and debug exports), never in a release export by accident,
## - telemetry/api_url: address of POST /events,
## - telemetry/study_end: end of the study in UTC (D37). From this moment
##   telemetry stays off, so old builds do not send data after the study.
##   One value for all builds, without feature-tag overrides.

const SETTING_ENABLED := "telemetry/enabled"
const SETTING_API_URL := "telemetry/api_url"
const SETTING_STUDY_END := "telemetry/study_end"
const SETTING_VERSION := "application/config/version"

## File with the player ID. Kept apart from the save game, so starting a new
## game does not create a new player.
const PLAYER_FILE := "user://telemetry.cfg"

## Version of the event format; must match schema_version in events.py
## (2 since D32: seq in the envelope and the full set of event types).
const SCHEMA_VERSION := 2

## Seconds to wait for the API before giving up on a request. Without a limit
## (the HTTPRequest default) a hanging connection would block the queue forever.
const REQUEST_TIMEOUT := 10.0

## HTTP status codes that mean a temporary problem, so the event is sent again
## later (D34): 408 the server did not get the whole request in time,
## 429 too many requests (rate limit, D4), 502 and 504 the reverse proxy got
## no valid or no timely answer from the API (e.g. the API is restarting),
## 503 the database is not reachable (D28). Every other code is final (D28).
const RETRY_CODES := [408, 429, 502, 503, 504]

## Seconds to wait before the first retry after a temporary problem. The delay
## doubles after every failed attempt (5, 10, 20, 30, 30... s) and goes back to
## this value after the first final answer from the API.
const RETRY_DELAY_MIN := 5.0

## Longest delay between retries. Kept short because the queue is only in
## memory: when the server is back, waiting events are sent at most this many
## seconds later, so closing the game in the meantime loses less data.
const RETRY_DELAY_MAX := 30.0

var enabled := false
var api_url := ""
var game_version := ""
## Random pseudonymous ID of this game installation (D5), kept between launches.
var player_id := ""
## Random ID of this launch of the game, from start to exit.
var session_id := ""

## Number of the last event recorded in this session (seq, D32): the first
## event gets 1, the next one 2, and so on. It orders events that have the same
## occurred_at (e.g. player_died and coin_lost in one frame), and a gap in the
## numbers shows that an event was lost on the way.
var _seq := 0

var _crypto := Crypto.new()
# Lower-case UUID as written by _uuid_v4(), e.g. 3f2b8c1e-9a4d-4e7b-8c2a-1d5e6f708192.
var _uuid_regex := RegEx.create_from_string(
	"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"
)
# Events waiting to be sent, oldest first. Kept only in memory (D34): events
# not sent before the game is closed are lost.
var _queue: Array[Dictionary] = []
# Sends the requests. Created in _ready() only when telemetry is enabled.
var _http: HTTPRequest
# True from the start of a request until its answer (or failure) arrives.
var _sending := false
# Counts down the delay before a retry; created in _ready().
var _retry_timer: Timer
# Delay before the next retry, between RETRY_DELAY_MIN and RETRY_DELAY_MAX.
var _retry_delay := RETRY_DELAY_MIN


func _ready() -> void:
	enabled = _setting(SETTING_ENABLED, false)
	if not enabled:
		print("Telemetry is disabled.")
		return

	game_version = _setting(SETTING_VERSION, "")
	api_url = _setting(SETTING_API_URL, "")
	# Without these values every event would be rejected by the API (422)
	# or could not be sent at all, so telemetry is switched off instead.
	if game_version.is_empty() or api_url.is_empty():
		push_error("Telemetry disabled: set %s and %s in Project Settings."
				% [SETTING_VERSION, SETTING_API_URL])
		enabled = false
		return

	# Checked before the player ID is created: after the study the game neither
	# sends anything nor writes PLAYER_FILE.
	if not _is_study_open():
		enabled = false
		return

	player_id = _load_or_create_player_id()
	session_id = _uuid_v4()

	# Keep working while the game is paused (get_tree().paused); otherwise a
	# request in progress or the retry countdown would stop until the player
	# resumes the game. The HTTPRequest and Timer children inherit this mode.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_http = HTTPRequest.new()
	_http.timeout = REQUEST_TIMEOUT
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)

	# The wait time is given each time in start(), because it changes (D34).
	_retry_timer = Timer.new()
	_retry_timer.one_shot = true
	_retry_timer.timeout.connect(_send_next)
	add_child(_retry_timer)

	print("Telemetry enabled: player %s, session %s, started at %s"
			% [player_id, session_id, _utc_now()])
	# The first event of every session (seq 1): the game was launched.
	track("session_started")


## Returns a project setting, taking feature-tag overrides into account
## (e.g. telemetry/enabled.debug=true in debug builds). get_setting() ignores
## them; get_setting_with_override() has no default value, hence has_setting().
func _setting(setting_name: String, default_value: Variant) -> Variant:
	if not ProjectSettings.has_setting(setting_name):
		return default_value
	return ProjectSettings.get_setting_with_override(setting_name)


## Returns true until the end of the study (SETTING_STUDY_END), false afterwards
## (D37). A missing or invalid date also returns false: it is better to lose
## data than to send it with no end date, and the red error shows the mistake
## at the first launch. The date must be in UTC, without an offset such as
## "+01:00", because Godot ignores the offset without any warning.
func _is_study_open() -> bool:
	var study_end: String = _setting(SETTING_STUDY_END, "")
	# Seconds since 1970-01-01 UTC, or 0 / -1 when the text is not a valid date.
	var end_time := Time.get_unix_time_from_datetime_string(study_end)
	if end_time <= 0:
		push_error("Telemetry disabled: %s is not a valid date: \"%s\"."
				% [SETTING_STUDY_END, study_end])
		return false

	if Time.get_unix_time_from_system() >= end_time:
		print("Telemetry is disabled: the study ended at %s UTC." % study_end)
		return false

	return true


## Records one gameplay event. event_type is the event name (D19), fields are
## the event's own fields, e.g. {"checkpoint": 3} for checkpoint_reached.
## The envelope (D18) is created here, once: a retry sends the same event_id,
## seq and occurred_at, so the API can drop duplicates (D27).
func track(event_type: String, fields: Dictionary = {}) -> void:
	if not enabled:
		return

	# Numbered here, when the event is recorded, not when it is sent: a retry
	# keeps the same number, like event_id.
	_seq += 1
	var event := {
		"event_id": _uuid_v4(),
		"event_type": event_type,
		"schema_version": SCHEMA_VERSION,
		"player_id": player_id,
		"session_id": session_id,
		"seq": _seq,
		"occurred_at": _utc_now(),
		"game_version": game_version,
	}
	# merge() skips keys that already exist, so an event field cannot replace
	# an envelope field by mistake.
	event.merge(fields)

	_queue.push_back(event)
	_send_next()


## Sends the oldest waiting event, unless a request is already in progress
## (HTTPRequest handles one request at a time) or the retry delay is not over
## yet (the timer calls this function itself when it is). Called after every
## new event and after every finished request, so the queue empties itself in order.
func _send_next() -> void:
	if _sending or _queue.is_empty() or not _retry_timer.is_stopped():
		return

	_sending = true
	var body := JSON.stringify(_queue.front())
	var error := _http.request(api_url, ["Content-Type: application/json"],
			HTTPClient.METHOD_POST, body)
	if error != OK:
		# request() fails at once only when it cannot even start, e.g. because
		# api_url is malformed; sending the same event again would fail the same way.
		push_error("Telemetry: request not started (error %d), event dropped." % error)
		_sending = false
		_queue.pop_front()
		_send_next()


## Called by HTTPRequest when the request has finished, with or without an answer.
## result says whether the API answered (RESULT_SUCCESS) or why not;
## response_code is the HTTP status code of the answer, e.g. 202 or 422.
func _on_request_completed(result: int, response_code: int,
		_headers: PackedStringArray, body: PackedByteArray) -> void:
	_sending = false
	var event_type: String = _queue.front()["event_type"]
	var answer := body.get_string_from_utf8()

	if result != HTTPRequest.RESULT_SUCCESS or response_code in RETRY_CODES:
		# Temporary problem: no answer (the server is not reachable, the
		# connection broke or the time limit passed) or a code from RETRY_CODES.
		# The event stays at the front of the queue and is sent again later;
		# events recorded meanwhile wait behind it, so the order is kept.
		push_warning("Telemetry: %s not sent (result %d, code %d), retrying in %d s."
				% [event_type, result, response_code, int(_retry_delay)])
		_retry_timer.start(_retry_delay)
		# Wait twice as long after the next failure, but not longer than the limit.
		_retry_delay = minf(_retry_delay * 2.0, RETRY_DELAY_MAX)
		return

	# A final answer: the server works again, so the next problem starts
	# with the shortest delay.
	_retry_delay = RETRY_DELAY_MIN

	if response_code >= 200 and response_code < 300:
		# 202 accepted or 202 duplicate (D28): stored in the database either way.
		print("Telemetry: %s sent (%d %s)." % [event_type, response_code, answer])
	else:
		# 422: the event is invalid (a bug in the game); other codes, e.g. 500:
		# a bug on the server. Sending again would not help (D28).
		push_error("Telemetry: %s rejected by the API (%d): %s"
				% [event_type, response_code, answer])

	_queue.pop_front()
	_send_next()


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
	bytes[6] = (bytes[6] & 0x0f) | 0x40  # version 4: first hex digit of the 3rd group is "4"
	bytes[8] = (bytes[8] & 0x3f) | 0x80  # RFC variant: 4th group starts with 8, 9, a or b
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
