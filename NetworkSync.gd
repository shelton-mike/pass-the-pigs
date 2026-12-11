extends Node

signal connection_status_changed(status_text: String, is_connected: bool)
signal match_ready()

var nearby: Object = null
var is_host := false
var is_connected := false
var match_in_progress := false

func _ready() -> void:
	if Engine.has_singleton("NearbyBridge"):
		nearby = Engine.get_singleton("NearbyBridge")
		nearby.peer_connected.connect(_on_peer_connected)
		nearby.peer_disconnected.connect(_on_peer_disconnected)
		nearby.payload_received.connect(_on_payload_received)
		nearby.connection_error.connect(_on_connection_error)

func host_game() -> void:
	is_host = true
	GameManager.is_host = true
	is_connected = false
	if nearby == null:
		emit_signal("connection_status_changed", "ERROR: NearbyBridge plugin not loaded in APK.", false)
		return
	OS.request_permissions()
	emit_signal("connection_status_changed", "Advertising room... Waiting for Player 2.", false)
	nearby.startAdvertising("HostPlayer")

func join_game() -> void:
	is_host = false
	GameManager.is_host = false
	is_connected = false
	if nearby == null:
		emit_signal("connection_status_changed", "ERROR: NearbyBridge plugin not loaded in APK.", false)
		return
	OS.request_permissions()
	emit_signal("connection_status_changed", "Searching for nearby Host...", false)
	nearby.startDiscovery()

func send_state(state_dict: Dictionary) -> void:
	if nearby and is_connected:
		nearby.sendJson(JSON.stringify(state_dict))

func send_action(action_dict: Dictionary) -> void:
	if nearby and is_connected:
		nearby.sendJson(JSON.stringify(action_dict))

func request_rematch() -> void:
	if is_host:
		GameManager.start_new_match(false)
	else:
		send_action({ "type": "REMATCH" })

func cancel_or_leave() -> void:
	is_connected = false
	match_in_progress = false
	if nearby:
		nearby.stopAll()
	emit_signal("connection_status_changed", "Disconnected.", false)

func _on_peer_connected(_endpoint_id: String, _status: String) -> void:
	is_connected = true
	emit_signal("connection_status_changed", "Connected!", true)

	if is_host:
		emit_signal("match_ready")
		await get_tree().create_timer(0.25).timeout
		if not match_in_progress:
			match_in_progress = true
			GameManager.start_new_match(false)
		else:
			GameManager._broadcast_state()
	else:
		match_in_progress = true
		GameManager.is_host = false
		emit_signal("match_ready")
		await get_tree().create_timer(0.3).timeout
		request_sync()

func _on_peer_disconnected(_endpoint_id: String) -> void:
	is_connected = false
	if match_in_progress:
		if is_host:
			emit_signal("connection_status_changed", "Player 2 disconnected. Waiting to reconnect...", false)
			if nearby:
				nearby.startAdvertising("HostPlayer")
		else:
			emit_signal("connection_status_changed", "Lost connection to Host. Reconnecting...", false)
			if nearby:
				nearby.startDiscovery()
	else:
		emit_signal("connection_status_changed", "Peer disconnected.", false)

func _on_connection_error(error_msg: String) -> void:
	is_connected = false
	emit_signal("connection_status_changed", "Error: " + error_msg, false)

func request_sync() -> void:
	if not is_host and is_connected:
		send_action({ "type": "REQUEST_SYNC" })

func _on_payload_received(json_text: String) -> void:
	var parsed = JSON.parse_string(json_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return

	var msg_type: String = parsed.get("type", "")

	if is_host:
		match msg_type:
			"ROLL":
				GameManager.execute_remote_roll(1)
			"PASS":
				GameManager.execute_remote_pass(1)
			"HOG_CALL":
				GameManager.submit_hog_call(1, int(parsed["pig1"]), int(parsed["pig2"]))
			"REMATCH":
				GameManager.start_new_match(false)
			"REQUEST_SYNC":
				GameManager._broadcast_state()
	else:
		if msg_type == "SYNC_STATE":
			GameManager.apply_remote_state(parsed)
