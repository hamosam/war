extends Node
## <잿빛 왕관> 공용 MQTT-over-WebSocket 방 코드 멀티플레이어 매니저 (Autoload: NetworkManager)
## - 별도 서버·IP·포트포워딩 없이 공용 WSS MQTT 브로커 4종 자동 폴백으로 2~40명 학급 접속 지원
## - 호스트(교사): 4자리 방 코드 발급, 학생 명단/하트비트/타임아웃 관리, 시뮬레이션 시작 및 스냅샷 중계
## - 클라이언트(학생): 4자리 방 코드 + 모둠명 입력으로 입장, 자동 재접속 & 중도 입장 지원

signal lobby_updated(players_info: Dictionary)
signal connection_status_changed(status_text: String, is_connected: bool)
signal room_code_ready(code: String)
signal simulation_started_from_host(nation_count: int, map_seed: int, assignments: Dictionary)
signal state_snapshot_received(snapshot: Dictionary)
signal action_feedback_received(ok: bool, message: String)
signal world_event_received(event_type: String, payload: Dictionary)
signal game_ended_from_host(receipt: Dictionary)

## Render 등에 배포한 전용 WebSocket 중계 서버 주소 (예: "wss://내서버이름.onrender.com")
## 비어 있으면 기존 공용 MQTT 브로커로 연결됩니다.
const DEDICATED_RELAY_URL: String = "wss://war-5syw.onrender.com"

const DEFAULT_RELAY_URL: String = "wss://broker.emqx.io:8084/mqtt"
const FALLBACK_BROKERS: Array[String] = [
	"wss://broker.emqx.io:8084/mqtt",
	"wss://mqtt.eclipseprojects.io:443/mqtt",
	"wss://test.mosquitto.org:443",
	"wss://broker.hivemq.com:8884/mqtt"
]
const TOPIC_PREFIX: String = "ashen_crown_2026"
const MAX_CLIENTS: int = 40
const TEACHER_AUTH_PASSWORD: String = "hamo123123"

var _teacher_authenticated: bool = false

## 모드 및 연결 상태
var play_mode: String = "solo_ai" ## "solo_ai" | "host" | "client"
var is_multiplayer_active: bool = false
var is_host: bool = false
var local_peer_id: int = 1
var local_uid: String = ""
var local_display_name: String = "교사(호스트)"

## MQTT-over-WebSocket & 전용 WebSocket 상태
var mqtt := MqttWsClient.new()
var _direct_ws := WebSocketPeer.new()
var _direct_ws_open: bool = false
var _use_direct_ws: bool = false
var _direct_ws_retries: int = 0
var ws_url: String = DEFAULT_RELAY_URL
var room_code: String = ""
var ws_connected: bool = false
var ws_connecting: bool = false
var client_joined: bool = false
var broker_try_idx: int = 0
var reconnect_timer: float = 0.0
var connect_timeout: float = 0.0
var register_retry_timer: float = 0.0
var host_keepalive_timer: float = 0.0
var last_student_hb_wall: float = 0.0
var roster_prune_timer: float = 0.0
var _snapshot_cooldown: float = 0.0
var _pending_snapshot: bool = false
var _client_needs_resync: bool = false
var _roster_sync_pending: bool = false
var _roster_sync_timer: float = 0.0
var _last_client_action_msec: int = 0

## 접속자 명단: uid (String) -> {"uid": String, "peer_id": int, "name": String, "nation_id": int, "archetype": int, "is_host": bool, "last_seen": float}
var connected_players: Dictionary = {}

## 호스트가 진행 중인 시뮬레이션 정보 (중도 입장/재접속 학생 즉시 동기화용)
var host_simulation_started: bool = false
var host_nation_count: int = 12
var host_map_seed: int = 20261124
var host_ai_fill_empty: bool = true
var host_assignments: Dictionary = {} ## uid (String) -> nation_id (int)


func _ready() -> void:
	mqtt.mqtt_connected.connect(_on_mqtt_connected)
	mqtt.mqtt_subscribed.connect(_on_mqtt_subscribed)
	mqtt.mqtt_disconnected.connect(_on_mqtt_disconnected)
	mqtt.mqtt_message.connect(_on_mqtt_message)
	if OS.has_feature("web"):
		JavaScriptBridge.eval("if(navigator.wakeLock){navigator.wakeLock.request('screen').catch(()=>{});}")
		if str(JavaScriptBridge.eval("sessionStorage.getItem('ashen_crown_teacher_auth') || ''")) == "1":
			_teacher_authenticated = true


func is_teacher_authenticated() -> bool:
	if _teacher_authenticated:
		return true
	if OS.has_feature("web"):
		if str(JavaScriptBridge.eval("sessionStorage.getItem('ashen_crown_teacher_auth') || ''")) == "1":
			_teacher_authenticated = true
			return true
	return false


func verify_teacher_password(password: String) -> bool:
	if password.strip_edges() == TEACHER_AUTH_PASSWORD:
		_teacher_authenticated = true
		if OS.has_feature("web"):
			JavaScriptBridge.eval("sessionStorage.setItem('ashen_crown_teacher_auth', '1');")
		return true
	return false


func _exit_tree() -> void:
	if play_mode == "client" and ws_connected and local_uid != "":
		_relay_to_host({"cmd": "student_leave", "uid": local_uid})
	mqtt.close()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		if play_mode in ["host", "client"] and is_multiplayer_active:
			_send_mqtt_ping()
			if play_mode == "client" and ws_connected and client_joined:
				last_student_hb_wall = Time.get_unix_time_from_system()
				_send_student_heartbeat_now()


func _process(delta: float) -> void:
	if play_mode in ["host", "client"] and is_multiplayer_active:
		_poll_websocket(delta)
	if is_host and _snapshot_cooldown > 0.0:
		_snapshot_cooldown = maxf(0.0, _snapshot_cooldown - delta)
		if _snapshot_cooldown <= 0.0 and _pending_snapshot:
			_pending_snapshot = false
			broadcast_world_snapshot()
	if is_host and _roster_sync_pending:
		_roster_sync_timer = maxf(0.0, _roster_sync_timer - delta)
		if _roster_sync_timer <= 0.0:
			_roster_sync_pending = false
			_roster_sync_timer = 1.0
			_relay_to_all({"cmd": "sync_roster", "roster": connected_players})


# =============================================================================
# 1. 호스트(교사) / 클라이언트(학생) / 오프라인 세션 제어
# =============================================================================

func host_classroom_game(
	teacher_name: String = "교사(호스트)",
	relay_url: String = DEFAULT_RELAY_URL,
	resume_code: String = ""
) -> Dictionary:
	leave_network()
	_use_direct_ws = (DEDICATED_RELAY_URL.strip_edges() != "")
	if _use_direct_ws:
		ws_url = DEDICATED_RELAY_URL.strip_edges()
	else:
		ws_url = relay_url.strip_edges() if relay_url.strip_edges() != "" else DEFAULT_RELAY_URL
	play_mode = "host"
	is_multiplayer_active = true
	is_host = true
	local_peer_id = 1
	local_uid = "host_teacher"
	local_display_name = teacher_name.strip_edges() if teacher_name.strip_edges() != "" else "교사(호스트)"

	var clean_resume := resume_code.strip_edges()
	if clean_resume != "":
		room_code = clean_resume
	else:
		room_code = str(randi_range(1000, 9999))

	connected_players.clear()
	connected_players[local_uid] = {
		"uid": local_uid,
		"peer_id": 1,
		"name": local_display_name,
		"nation_id": 0,
		"archetype": ThemeProfile.Archetype.AGRI_WELFARE,
		"is_host": true,
		"last_seen": Time.get_unix_time_from_system()
	}

	host_simulation_started = false
	host_assignments.clear()
	ws_connected = false
	ws_connecting = true
	client_joined = false
	broker_try_idx = 0
	_direct_ws_retries = 0
	connect_timeout = 0.0
	reconnect_timer = 0.0
	host_keepalive_timer = 0.0
	roster_prune_timer = 0.0

	var err := _connect_transport(ws_url)
	if err != OK:
		ws_connecting = false
		is_multiplayer_active = false
		play_mode = "solo_ai"
		is_host = false
		var fail_msg := "중계 채널 연결 실패 (%s, 코드 %d)" % [ws_url, err]
		connection_status_changed.emit(fail_msg, false)
		return {"ok": false, "reason": fail_msg}

	var opening_msg := "전용 서버 깨우는 중 · 방 [%s] 여는 중..." % room_code if _use_direct_ws else "교실 방 [%s] 여는 중..." % room_code
	connection_status_changed.emit(opening_msg, false)
	lobby_updated.emit(connected_players)
	return {"ok": true, "reason": opening_msg, "room_code": room_code}


func join_classroom_game(
	code: String,
	student_name: String,
	relay_url: String = DEFAULT_RELAY_URL
) -> Dictionary:
	var clean_code := code.strip_edges()
	if clean_code == "":
		var err_msg := "선생님이 알려준 4자리 방 코드를 입력해 주세요."
		connection_status_changed.emit(err_msg, false)
		return {"ok": false, "reason": err_msg}

	leave_network()
	_use_direct_ws = (DEDICATED_RELAY_URL.strip_edges() != "")
	if _use_direct_ws:
		ws_url = DEDICATED_RELAY_URL.strip_edges()
	else:
		ws_url = relay_url.strip_edges() if relay_url.strip_edges() != "" else DEFAULT_RELAY_URL
	play_mode = "client"
	is_multiplayer_active = true
	is_host = false
	room_code = clean_code
	local_peer_id = randi_range(100000, 999999)
	_get_or_create_student_uid()
	local_display_name = student_name.strip_edges() if student_name.strip_edges() != "" else "학생_%d" % (local_peer_id % 1000)

	connected_players.clear()
	ws_connected = false
	ws_connecting = true
	client_joined = false
	broker_try_idx = 0
	_direct_ws_retries = 0
	connect_timeout = 0.0
	reconnect_timer = 0.0
	register_retry_timer = 0.0
	last_student_hb_wall = Time.get_unix_time_from_system()

	var err := _connect_transport(ws_url)
	if err != OK:
		ws_connecting = false
		is_multiplayer_active = false
		play_mode = "solo_ai"
		var fail_msg := "중계 채널 연결 실패 (%s, 코드 %d)" % [ws_url, err]
		connection_status_changed.emit(fail_msg, false)
		return {"ok": false, "reason": fail_msg}

	var join_msg := "전용 서버 연결 중 · 방 [%s] 입장 중..." % room_code if _use_direct_ws else "방 [%s]에 입장 중..." % room_code
	connection_status_changed.emit(join_msg, false)
	return {"ok": true, "reason": join_msg}


func leave_network() -> void:
	if play_mode == "client" and ws_connected and local_uid != "":
		_relay_to_host({"cmd": "student_leave", "uid": local_uid})
	mqtt.close()
	if _direct_ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_direct_ws.close()
	_direct_ws_open = false
	_use_direct_ws = false
	play_mode = "solo_ai"
	is_multiplayer_active = false
	is_host = false
	ws_connected = false
	ws_connecting = false
	client_joined = false
	host_simulation_started = false
	room_code = ""
	connected_players.clear()
	host_assignments.clear()
	connection_status_changed.emit("오프라인(싱글/AI 시뮬레이션) 모드", false)
	lobby_updated.emit(connected_players)


func get_active_broker_label() -> String:
	if _use_direct_ws:
		return "전용 WebSocket 서버"
	var url := FALLBACK_BROKERS[mini(broker_try_idx, FALLBACK_BROKERS.size() - 1)] if ws_url == DEFAULT_RELAY_URL else ws_url
	if "emqx" in url:
		return "EMQX 공용 중계"
	elif "eclipseprojects" in url:
		return "Eclipse 공용 중계"
	elif "mosquitto" in url:
		return "Mosquitto 공용 중계"
	elif "hivemq" in url:
		return "HiveMQ 공용 중계"
	return url


func is_nation_human_controlled(nation_id: int) -> bool:
	if not is_multiplayer_active:
		return nation_id == GameManager.local_player_nation_id
	for uid_var: Variant in connected_players.keys():
		var p: Dictionary = connected_players[uid_var]
		if int(p.get("nation_id", -1)) == nation_id:
			return true
	return false


func get_human_assigned_nation_id(assignments: Dictionary) -> int:
	if assignments.has(local_uid):
		return int(assignments[local_uid])
	var pid_str := str(local_peer_id)
	if assignments.has(pid_str):
		return int(assignments[pid_str])
	if assignments.has(local_peer_id):
		return int(assignments[local_peer_id])
	return 0


# =============================================================================
# 2. MQTT 폴링, 폴백 브로커 전환, 자동 재연결, 하트비트 & 명단 정리
# =============================================================================

func _connect_transport(target_url: String) -> int:
	if _use_direct_ws:
		if _direct_ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
			_direct_ws.close()
		_direct_ws = WebSocketPeer.new()
		_direct_ws.inbound_buffer_size = 524288
		_direct_ws.outbound_buffer_size = 524288
		_direct_ws_open = false
		return _direct_ws.connect_to_url(target_url)
	return mqtt.connect_broker(target_url)


func _poll_direct_ws() -> void:
	if not ws_connecting and not _direct_ws_open:
		return
	_direct_ws.poll()
	var state := _direct_ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _direct_ws_open:
			_direct_ws_open = true
			_direct_ws.send_text(JSON.stringify({
				"type": "join",
				"room": room_code,
				"role": play_mode,
				"uid": local_uid,
				"peer_id": local_peer_id
			}))
		while _direct_ws.get_available_packet_count() > 0:
			var raw_str := _direct_ws.get_packet().get_string_from_utf8()
			var parsed: Variant = JSON.parse_string(raw_str)
			if not (parsed is Dictionary):
				continue
			var msg: Dictionary = parsed
			var mtype := str(msg.get("type", ""))
			if mtype == "joined":
				ws_connected = true
				ws_connecting = false
				_direct_ws_retries = 0
				connect_timeout = 0.0
				if play_mode == "host":
					room_code_ready.emit(room_code)
					_relay_to_all({"cmd": "sync_roster", "roster": connected_players})
					if host_simulation_started:
						_relay_to_all({"cmd": "world_snapshot", "snapshot": GameManager.build_world_snapshot(true)})
					connection_status_changed.emit(
						"방 코드: %s 열림 (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
						true
					)
					lobby_updated.emit(connected_players)
				elif play_mode == "client":
					last_student_hb_wall = Time.get_unix_time_from_system()
					_on_mqtt_subscribed()
			elif mtype == "relay":
				var data: Variant = msg.get("data", {})
				if data is Dictionary:
					_dispatch_relay_envelope(data)
				elif data is String:
					var d_parsed: Variant = JSON.parse_string(data)
					if d_parsed is Dictionary:
						_dispatch_relay_envelope(d_parsed)
	elif state == WebSocketPeer.STATE_CLOSED:
		if _direct_ws_open or ws_connecting:
			_direct_ws_open = false
			_on_mqtt_disconnected()


func _poll_websocket(delta: float) -> void:
	if _use_direct_ws:
		_poll_direct_ws()
	else:
		mqtt.poll(delta)

	if ws_connecting or (play_mode == "client" and ws_connected and not client_joined):
		if play_mode == "client" and ws_connected and not client_joined:
			register_retry_timer += delta
			if register_retry_timer >= 1.2:
				register_retry_timer = 0.0
				_send_register_student()
		connect_timeout += delta
		# 전용 서버(Render Free)는 첫 기동 시 절전 해제로 최대 45초 소요 가능
		var max_timeout := 45.0 if (_use_direct_ws and ws_connecting) else 8.0
		if connect_timeout >= max_timeout:
			connect_timeout = 0.0
			if play_mode == "client" and ws_connected and not client_joined:
				if _use_direct_ws:
					_direct_ws.close()
					_direct_ws_open = false
				else:
					mqtt.close()
				ws_connected = false
				ws_connecting = false
				is_multiplayer_active = false
				play_mode = "solo_ai"
				connection_status_changed.emit(
					"방 코드 '%s'를 찾을 수 없습니다! 선생님이 방을 열었는지 확인하세요." % room_code,
					false
				)
			elif ws_connecting:
				if _use_direct_ws or not _try_next_fallback_broker():
					ws_connecting = false
					if play_mode == "client" and client_joined:
						_client_needs_resync = true
						reconnect_timer = 0.0
						connection_status_changed.emit("연결 끊김 — 방 [%s] 재연결 대기 중..." % room_code, false)
					else:
						is_multiplayer_active = false
						play_mode = "solo_ai"
						connection_status_changed.emit(
							"중계 서버 응답 시간 초과! 인터넷 연결 또는 서버 상태를 확인하세요.",
							false
						)
			return

	# 연결이 끊긴 뒤 자동 재연결 (호스트, 이미 입장한 학생, 또는 전용 서버 깨우는 중)
	if not ws_connected and not ws_connecting and room_code != "" and is_multiplayer_active:
		if play_mode == "host" or client_joined or (_use_direct_ws and _direct_ws_retries > 0):
			reconnect_timer += delta
			if reconnect_timer >= 2.0:
				reconnect_timer = 0.0
				ws_connecting = true
				connect_timeout = 0.0
				var target_url := ws_url if _use_direct_ws else (FALLBACK_BROKERS[mini(broker_try_idx, FALLBACK_BROKERS.size() - 1)] if ws_url == DEFAULT_RELAY_URL else ws_url)
				_connect_transport(target_url)

	if ws_connected and play_mode == "host":
		host_keepalive_timer += delta
		if host_keepalive_timer >= 12.0:
			host_keepalive_timer = 0.0
			_relay_to_all({"cmd": "keepalive"})
		roster_prune_timer += delta
		if roster_prune_timer >= 10.0:
			roster_prune_timer = 0.0
			_prune_inactive_students()
	elif ws_connected and play_mode == "client" and client_joined:
		var now_hb := Time.get_unix_time_from_system()
		if now_hb - last_student_hb_wall >= 8.0:
			last_student_hb_wall = now_hb
			_send_student_heartbeat_now()


func _try_next_fallback_broker() -> bool:
	mqtt.close()
	broker_try_idx += 1
	if ws_url == DEFAULT_RELAY_URL and broker_try_idx < FALLBACK_BROKERS.size():
		var next_url := FALLBACK_BROKERS[broker_try_idx]
		ws_connecting = true
		connect_timeout = 0.0
		connection_status_changed.emit(
			"예비 중계 채널(%d/%d)로 연결 시도 중..." % [broker_try_idx + 1, FALLBACK_BROKERS.size()],
			false
		)
		if mqtt.connect_broker(next_url) == OK:
			return true
		ws_connecting = false
	return false


func _on_mqtt_connected() -> void:
	ws_connected = true
	ws_connecting = false
	connect_timeout = 0.0
	if play_mode == "host":
		mqtt.subscribe("%s/%s/to_host" % [TOPIC_PREFIX, room_code])
		room_code_ready.emit(room_code)
		_relay_to_all({"cmd": "sync_roster", "roster": connected_players})
		if host_simulation_started:
			_relay_to_all({"cmd": "world_snapshot", "snapshot": GameManager.build_world_snapshot(true)})
		connection_status_changed.emit(
			"방 코드: %s 열림 (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
			true
		)
		lobby_updated.emit(connected_players)
	elif play_mode == "client":
		register_retry_timer = 0.0
		mqtt.subscribe("%s/%s/to_clients" % [TOPIC_PREFIX, room_code])
		last_student_hb_wall = Time.get_unix_time_from_system()


func _on_mqtt_subscribed() -> void:
	if play_mode == "client" and ws_connected:
		if not client_joined:
			register_retry_timer = 0.0
			_send_register_student()
		else:
			# 재연결 후 즉시 하트비트 송신 (밀린 스냅샷 재동기화 요청 포함)
			last_student_hb_wall = Time.get_unix_time_from_system()
			_send_student_heartbeat_now(_client_needs_resync)
			_client_needs_resync = false


func _on_mqtt_disconnected() -> void:
	if ws_connected:
		ws_connected = false
		ws_connecting = false
		if play_mode == "client" and client_joined:
			_client_needs_resync = true
		connection_status_changed.emit("연결 끊김 — 자동 재연결 시도 중...", false)
	elif ws_connecting:
		if _use_direct_ws and _direct_ws_retries < 6:
			_direct_ws_retries += 1
			ws_connecting = false
			reconnect_timer = 0.0
			connection_status_changed.emit("전용 서버 깨우는 중... (재시도 %d/6)" % _direct_ws_retries, false)
		elif _use_direct_ws or not _try_next_fallback_broker():
			ws_connecting = false
			if play_mode == "client" and client_joined:
				# 이미 입장한 수업 방이면 solo_ai로 이탈하지 않고 계속 재연결 유지
				_client_needs_resync = true
				reconnect_timer = 0.0
				connection_status_changed.emit("연결 끊김 — 방 [%s] 재연결 대기 중..." % room_code, false)
			else:
				is_multiplayer_active = false
				play_mode = "solo_ai"
				connection_status_changed.emit("중계 네트워크에 연결할 수 없습니다.", false)


func _send_mqtt_ping() -> void:
	if ws_connected:
		mqtt._send_ping()


func _send_register_student() -> void:
	if play_mode == "client" and ws_connected:
		_relay_to_host({
			"cmd": "register_student",
			"uid": _get_or_create_student_uid(),
			"name": local_display_name
		})


func _send_student_heartbeat_now(needs_sync: bool = false) -> void:
	if play_mode == "client" and ws_connected:
		_relay_to_host({
			"cmd": "student_heartbeat",
			"uid": _get_or_create_student_uid(),
			"name": local_display_name,
			"needs_sync": needs_sync
		})


func _prune_inactive_students() -> void:
	var now := Time.get_unix_time_from_system()
	var removed := false
	for k: Variant in connected_players.keys():
		var uid := str(k)
		if uid == local_uid:
			continue
		var info: Dictionary = connected_players[k]
		if now - float(info.get("last_seen", now)) > 120.0:
			connected_players.erase(k)
			removed = true
	if removed:
		_relay_to_all({"cmd": "sync_roster", "roster": connected_players})
		connection_status_changed.emit(
			"방 코드: %s (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
			true
		)
		lobby_updated.emit(connected_players)


func _get_or_create_student_uid() -> String:
	if local_uid != "" and local_uid != "host_teacher":
		return local_uid
	var saved := ""
	if OS.has_feature("web"):
		saved = str(JavaScriptBridge.eval("localStorage.getItem('ashen_crown_student_uid') || ''"))
	elif FileAccess.file_exists("user://ashen_student_uid.txt"):
		var f := FileAccess.open("user://ashen_student_uid.txt", FileAccess.READ)
		if f:
			saved = f.get_as_text().strip_edges()
	if saved == "":
		saved = "stu_%d_%d" % [randi_range(100000, 999999), Time.get_ticks_msec() % 1000000]
		if OS.has_feature("web"):
			JavaScriptBridge.eval("localStorage.setItem('ashen_crown_student_uid', '%s');" % saved)
		else:
			var f := FileAccess.open("user://ashen_student_uid.txt", FileAccess.WRITE)
			if f:
				f.store_string(saved)
	local_uid = saved
	return local_uid


# =============================================================================
# 3. MQTT 메시지 송수신 래퍼
# =============================================================================

func _relay_to_all(payload: Dictionary) -> void:
	if play_mode == "host" and ws_connected:
		var env := {"from": 1, "target": "all", "payload": payload}
		if _use_direct_ws:
			_direct_ws.send_text(JSON.stringify({"type": "to_clients", "data": env}))
		else:
			mqtt.publish("%s/%s/to_clients" % [TOPIC_PREFIX, room_code], JSON.stringify(env))


func _relay_to_peer(peer_id: int, payload: Dictionary) -> void:
	if play_mode == "host" and ws_connected:
		var env := {"from": 1, "target": peer_id, "payload": payload}
		if _use_direct_ws:
			_direct_ws.send_text(JSON.stringify({"type": "to_clients", "target_peer": peer_id, "data": env}))
		else:
			mqtt.publish("%s/%s/to_clients" % [TOPIC_PREFIX, room_code], JSON.stringify(env))


func _relay_to_host(payload: Dictionary) -> void:
	if play_mode == "client" and ws_connected:
		var env := {"from": local_peer_id, "uid": local_uid, "payload": payload}
		if _use_direct_ws:
			_direct_ws.send_text(JSON.stringify({"type": "to_host", "data": env}))
		else:
			mqtt.publish("%s/%s/to_host" % [TOPIC_PREFIX, room_code], JSON.stringify(env))


func _on_mqtt_message(_topic: String, msg_str: String) -> void:
	var parsed: Variant = JSON.parse_string(msg_str)
	if parsed is Dictionary:
		_dispatch_relay_envelope(parsed)


func _dispatch_relay_envelope(msg: Dictionary) -> void:
	var from_pid := int(msg.get("from", 0))
	var from_uid := str(msg.get("uid", ""))
	var target: Variant = msg.get("target", "all")
	if play_mode == "client":
		if not (target is String):
			if int(target) != local_peer_id:
				return
		elif target != "all" and target != local_uid:
			return
	var payload: Variant = msg.get("payload", {})
	if payload is Dictionary:
		_handle_relay_payload(from_pid, from_uid, payload)


# =============================================================================
# 4. 게임 프로토콜 핸들러 (로비 / 게임 시작 / 스냅샷 / 학생 액션)
# =============================================================================

func _allocate_nation_slot(uid: String) -> int:
	if not host_simulation_started:
		return -1
	if connected_players.has(uid) and int(connected_players[uid].get("nation_id", -1)) >= 0:
		return int(connected_players[uid].get("nation_id", -1))
	if host_assignments.has(uid):
		return int(host_assignments[uid])
	var used: Dictionary = {}
	for k: Variant in connected_players.keys():
		var nid := int(connected_players[k].get("nation_id", -1))
		if nid >= 0:
			used[nid] = true
	var max_slots := maxi(host_nation_count, MAX_CLIENTS)
	for i in range(max_slots):
		if not used.has(i):
			return i
	return connected_players.size() % max_slots


func _schedule_roster_sync() -> void:
	_roster_sync_pending = true


func _handle_relay_payload(from_pid: int, from_uid: String, p: Dictionary) -> void:
	var cmd := str(p.get("cmd", ""))
	if play_mode == "host":
		match cmd:
			"register_student":
				var s_uid := str(p.get("uid", from_uid))
				if s_uid == "":
					s_uid = "peer_%d" % from_pid
				var s_name := str(p.get("name", "학생"))
				var assigned_nid := _allocate_nation_slot(s_uid)
				connected_players[s_uid] = {
					"uid": s_uid,
					"peer_id": from_pid,
					"name": s_name,
					"nation_id": assigned_nid,
					"archetype": assigned_nid % 4,
					"is_host": false,
					"last_seen": Time.get_unix_time_from_system()
				}
				if host_simulation_started:
					host_assignments[s_uid] = assigned_nid % host_nation_count
					connected_players[s_uid]["nation_id"] = host_assignments[s_uid]
				# 학생에게 입장 승인 + 현재 명단 회신
				_relay_to_peer(from_pid, {
					"cmd": "join_accepted",
					"uid": s_uid,
					"roster": connected_players,
					"sim_started": host_simulation_started,
					"nation_count": host_nation_count,
					"map_seed": host_map_seed,
					"assignments": host_assignments,
					"snapshot": GameManager.build_world_snapshot(true) if host_simulation_started else {}
				})
				_schedule_roster_sync()
				connection_status_changed.emit(
					"방 코드: %s (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
					true
				)
				lobby_updated.emit(connected_players)

			"student_heartbeat":
				var s_uid := str(p.get("uid", from_uid))
				if s_uid == "":
					s_uid = "peer_%d" % from_pid
				var s_name := str(p.get("name", "학생"))
				var is_new := not connected_players.has(s_uid)
				var assigned_nid := _allocate_nation_slot(s_uid)
				connected_players[s_uid] = {
					"uid": s_uid,
					"peer_id": from_pid,
					"name": s_name,
					"nation_id": assigned_nid,
					"archetype": assigned_nid % 4,
					"is_host": false,
					"last_seen": Time.get_unix_time_from_system()
				}
				if host_simulation_started and bool(p.get("needs_sync", false)):
					_relay_to_peer(from_pid, {
						"cmd": "world_snapshot",
						"snapshot": GameManager.build_world_snapshot(true)
					})
				if is_new:
					_schedule_roster_sync()
					connection_status_changed.emit(
						"방 코드: %s (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
						true
					)
					lobby_updated.emit(connected_players)

			"student_leave":
				var s_uid := str(p.get("uid", from_uid))
				if s_uid != "" and connected_players.has(s_uid):
					connected_players.erase(s_uid)
					_schedule_roster_sync()
					connection_status_changed.emit(
						"방 코드: %s (%s · 접속 %d명)" % [room_code, get_active_broker_label(), connected_players.size()],
						true
					)
					lobby_updated.emit(connected_players)

			"request_action":
				var s_uid := str(p.get("uid", from_uid))
				var nation_id := -1
				if connected_players.has(s_uid):
					nation_id = int(connected_players[s_uid].get("nation_id", -1))
					connected_players[s_uid]["last_seen"] = Time.get_unix_time_from_system()
				if nation_id < 0 and host_assignments.has(s_uid):
					nation_id = int(host_assignments[s_uid])
				if nation_id < 0:
					nation_id = 0
				var action_type := str(p.get("action_type", ""))
				var action_payload: Dictionary = p.get("data", {}) if p.get("data", {}) is Dictionary else {}
				var res := GameManager.handle_network_action(nation_id, action_type, action_payload)
				if not res.is_empty():
					var ok_val := bool(res.get("ok", true))
					var fb_payload: Dictionary = {
						"cmd": "action_feedback",
						"ok": ok_val,
						"reason": str(res.get("reason", ""))
					}
					if ok_val:
						# 스로틀 대기 없이 요청한 학생에게 본인 국가 최신 전체 상태를 즉시 회신 (전역 Delta 캐시 보호)
						fb_payload["snapshot"] = GameManager.build_nation_snapshot_for_feedback(nation_id)
					_relay_to_peer(from_pid, fb_payload)

	elif play_mode == "client":
		match cmd:
			"join_accepted":
				var roster: Variant = p.get("roster", {})
				if roster is Dictionary:
					connected_players = roster
				if not client_joined:
					client_joined = true
					connection_status_changed.emit(
						"방 [%s] 입장 완료! (접속 %d명 — 교사 시작 대기 중)" % [room_code, connected_players.size()],
						true
					)
				lobby_updated.emit(connected_players)
				if bool(p.get("sim_started", false)):
					var cnt := int(p.get("nation_count", 12))
					var mseed := int(p.get("map_seed", 20261124))
					var assigns: Dictionary = p.get("assignments", {}) if p.get("assignments", {}) is Dictionary else {}
					simulation_started_from_host.emit(cnt, mseed, assigns)
					var snap: Variant = p.get("snapshot", {})
					if snap is Dictionary and not (snap as Dictionary).is_empty():
						state_snapshot_received.emit(snap)
					connection_status_changed.emit(
						"방 [%s] 실시간 수업 참여 중! (접속 %d명)" % [room_code, connected_players.size()],
						true
					)

			"sync_roster":
				var roster: Variant = p.get("roster", {})
				if roster is Dictionary:
					connected_players = roster
					lobby_updated.emit(connected_players)

			"start_simulation":
				var cnt := int(p.get("nation_count", 12))
				var mseed := int(p.get("map_seed", 20261124))
				var assigns: Dictionary = p.get("assignments", {}) if p.get("assignments", {}) is Dictionary else {}
				var roster: Variant = p.get("roster", {})
				if roster is Dictionary and not (roster as Dictionary).is_empty():
					connected_players = roster
				simulation_started_from_host.emit(cnt, mseed, assigns)
				var start_snap: Variant = p.get("snapshot", {})
				if start_snap is Dictionary and not (start_snap as Dictionary).is_empty():
					state_snapshot_received.emit(start_snap)
				connection_status_changed.emit(
					"방 [%s] 실시간 수업 진행 중! (접속 %d명)" % [room_code, connected_players.size()],
					true
				)
				lobby_updated.emit(connected_players)

			"world_snapshot":
				var snap: Variant = p.get("snapshot", {})
				if snap is Dictionary:
					state_snapshot_received.emit(snap)

			"action_feedback":
				var fb_snap: Variant = p.get("snapshot", null)
				if fb_snap is Dictionary and not (fb_snap as Dictionary).is_empty():
					state_snapshot_received.emit(fb_snap)
				action_feedback_received.emit(bool(p.get("ok", true)), str(p.get("reason", "")))

			"world_event":
				var ev_type := str(p.get("event_type", ""))
				var ev_data: Dictionary = p.get("data", {}) if p.get("data", {}) is Dictionary else {}
				world_event_received.emit(ev_type, ev_data)

			"game_ended":
				var receipt: Variant = p.get("receipt", {})
				if receipt is Dictionary:
					game_ended_from_host.emit(receipt)

			"keepalive":
				pass


# =============================================================================
# 5. 외부(GameManager / MainGame / LobbyModal) 호출용 브로드캐스트 API
# =============================================================================

## 호스트가 모든 접속자에게 새 대륙 시뮬레이션 시작을 브로드캐스트
func broadcast_start_simulation(nation_count: int, map_seed: int, ai_fill_empty: bool = true) -> void:
	if not is_multiplayer_active or not is_host:
		return
	host_simulation_started = true
	host_nation_count = clampi(nation_count, 2, 40)
	host_map_seed = map_seed
	host_ai_fill_empty = ai_fill_empty

	var assignments: Dictionary = {}
	var idx := 0
	# 교사 호스트를 0번 국가, 이후 접속한 학생 순서대로 1..N-1 배정
	if connected_players.has(local_uid):
		assignments[local_uid] = 0
		connected_players[local_uid]["nation_id"] = 0
		idx = 1
	for uid_var: Variant in connected_players.keys():
		var uid := str(uid_var)
		if uid == local_uid:
			continue
		var nid := idx % host_nation_count
		assignments[uid] = nid
		connected_players[uid]["nation_id"] = nid
		idx += 1
	host_assignments = assignments

	# 호스트 로컬 먼저 시뮬레이션 시작
	simulation_started_from_host.emit(host_nation_count, host_map_seed, host_assignments)
	# 전 학생 클라이언트에게 브로드캐스트 (초기 전체 스냅샷 동봉)
	_relay_to_all({
		"cmd": "start_simulation",
		"nation_count": host_nation_count,
		"map_seed": host_map_seed,
		"assignments": host_assignments,
		"roster": connected_players,
		"snapshot": GameManager.build_world_snapshot(true)
	})
	lobby_updated.emit(connected_players)


## 호스트가 게임 상태 스냅샷을 전 클라이언트에 동기화 (실제 송신 시점에만 Delta 캐시 커밋!)
func broadcast_world_snapshot(_ignored_snapshot: Dictionary = {}) -> void:
	if not is_multiplayer_active or not is_host or not ws_connected:
		return
	if _snapshot_cooldown > 0.0:
		_pending_snapshot = true
		return
	_snapshot_cooldown = 0.45
	_pending_snapshot = false
	var fresh_snap := GameManager.build_world_snapshot(false, true)
	_relay_to_all({
		"cmd": "world_snapshot",
		"snapshot": fresh_snap
	})


## 호스트가 전투/평화/멸망 연출 이벤트를 전 클라이언트에 알림
func broadcast_world_event(event_type: String, data: Dictionary) -> void:
	if not is_multiplayer_active or not is_host or not ws_connected:
		return
	_relay_to_all({
		"cmd": "world_event",
		"event_type": event_type,
		"data": data
	})


## 호스트가 21년 엔딩 영수증을 전 클라이언트에 동기화
func broadcast_game_ended(receipt: Dictionary) -> void:
	if not is_multiplayer_active or not is_host or not ws_connected:
		return
	_relay_to_all({
		"cmd": "game_ended",
		"receipt": receipt
	})


## 클라이언트가 호스트에게 액션 실행 요청 (스킬 해금 / 평화 / 군사 / 점령 / 선동)
func request_action_on_host(action_type: String, payload: Dictionary) -> void:
	if not is_multiplayer_active:
		return
	if is_host:
		GameManager.handle_network_action(GameManager.local_player_nation_id, action_type, payload)
		return
	if not ws_connected:
		action_feedback_received.emit(false, "중계 서버에 재연결 중입니다. 잠시 후 다시 시도하세요.")
		return
	var now_msec := Time.get_ticks_msec()
	if now_msec - _last_client_action_msec < 350:
		return
	_last_client_action_msec = now_msec
	action_feedback_received.emit(true, "⏳ 호스트에 요청 전송 중...")
	_relay_to_host({
		"cmd": "request_action",
		"uid": local_uid,
		"action_type": action_type,
		"data": payload
	})
