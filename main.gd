extends Node2D

# QAZAQ FOOTBALL MOBILE — Godot 4.3
# The game is intentionally kept in one main script so it is easy to open and edit.

const FIELD := Rect2(80, 64, 1120, 592)
const CENTER := Vector2(640, 360)
const GOAL_TOP := 292.0
const GOAL_BOTTOM := 428.0
const SERVER_PORT := 7777
const SLOT_IDS := ["GK", "LB", "CB-L", "CB-R", "RB", "CM-L", "CM-R", "CAM", "LW", "RW", "ST"]
const SLOT_LABELS := ["GK — Вратарь", "LB — Левый защитник", "CB-L — Центральный защитник 1", "CB-R — Центральный защитник 2", "RB — Правый защитник", "CM-L — Центральный полузащитник 1", "CM-R — Центральный полузащитник 2", "CAM — Атакующий полузащитник", "LW — Левый вингер", "RW — Правый вингер", "ST — Нападающий"]
const SLOT_LAYOUT := {
	"GK": Vector2(125, 360),
	"LB": Vector2(275, 175),
	"CB-L": Vector2(300, 285),
	"CB-R": Vector2(300, 435),
	"RB": Vector2(275, 545),
	"CM-L": Vector2(465, 270),
	"CM-R": Vector2(465, 450),
	"CAM": Vector2(610, 360),
	"LW": Vector2(690, 190),
	"RW": Vector2(690, 530),
	"ST": Vector2(765, 360)
}

var ui_root: Control
var current_screen_box: VBoxContainer
var screen_name := "menu"
var match_active := false
var match_mode := "quick"
var players: Array[Dictionary] = []
var ball_pos := CENTER
var ball_vel := Vector2.ZERO
var ball_curve := 0.0
var ball_curve_time := 0.0
var last_touch_team := 0
var red_score := 0
var blue_score := 0
var match_seconds := 180.0
var local_player_id := 1
var local_team := 0
var match_message := ""
var message_time := 0.0
var set_piece_type := ""
var set_piece_team := 0
var set_piece_auto_timer := 0.0
var saves := 0
var ai_kick_timer := 1.2
var goalkeeper_shot_timer := 2.3

var profile_name := "Player"
var profile_number := 10
var profile_position := "ST"
var profile_team := 0
var pre_match_profile_position := "ST"
var pre_match_profile_team := 0

var red_table := {"played": 0, "wins": 0, "draws": 0, "losses": 0, "gf": 0, "ga": 0, "points": 0}
var blue_table := {"played": 0, "wins": 0, "draws": 0, "losses": 0, "gf": 0, "ga": 0, "points": 0}

var direction_buttons := {"left": false, "right": false, "up": false, "down": false}
var sprint_held := false
var queued_action := ""
var remote_input_dir := Vector2.ZERO
var remote_action := ""
var remote_sprint_held := false
var unsent_net_action := ""
var net_peer: ENetMultiplayerPeer
var is_network_host := false
var remote_joined := false
var remote_profile := {"name": "Friend", "number": 7, "role": "ST"}
var room_code := ""
var net_sync_accum := 0.0
var net_send_accum := 0.0

var profile_name_edit: LineEdit
var profile_number_edit: LineEdit
var profile_position_select: OptionButton
var profile_team_select: OptionButton
var room_code_edit: LineEdit
var lobby_status_label: Label
var score_label: Label
var timer_label: Label
var message_label: Label
var stats_label: Label


func _ready() -> void:
	ui_root = Control.new()
	ui_root.name = "GameUI"
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$CanvasLayer.add_child(ui_root)
	_load_save()
	_show_main_menu()


func _process(delta: float) -> void:
	if not match_active:
		return
	var local_dir := _get_input_dir()
	var action := _consume_action()
	if match_mode == "online":
		if multiplayer.is_server():
			_simulate_match(delta, local_dir, action, remote_input_dir, remote_action)
			remote_action = ""
			net_sync_accum += delta
			if net_sync_accum >= 0.05:
				net_sync_accum = 0.0
				rpc("receive_snapshot", _make_snapshot())
		else:
			if action != "":
				unsent_net_action = action
			net_send_accum += delta
			if net_send_accum >= 0.05:
				net_send_accum = 0.0
				rpc_id(1, "receive_input", local_dir, unsent_net_action, sprint_held)
				unsent_net_action = ""
	else:
		_simulate_match(delta, local_dir, action, Vector2.ZERO, "")
	queue_redraw()
	_update_match_labels()


func _unhandled_input(event: InputEvent) -> void:
	if not match_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_J:
				_queue_action("shoot")
			KEY_K:
				_queue_action("pass")
			KEY_L:
				_queue_action("curve")
			KEY_E:
				_queue_action("tackle")
			KEY_ESCAPE:
				_exit_match()


func _draw() -> void:
	if not match_active:
		return
	_draw_pitch()
	_draw_players()
	_draw_ball()


func _draw_pitch() -> void:
	draw_rect(FIELD, Color("167447"), true)
	# Alternating grass stripes.
	for i in range(10):
		var x := FIELD.position.x + float(i) * FIELD.size.x / 10.0
		if i % 2 == 0:
			draw_rect(Rect2(x, FIELD.position.y, FIELD.size.x / 10.0, FIELD.size.y), Color(0.03, 0.13, 0.055, 0.10), true)
	draw_rect(FIELD, Color("e8f4ed"), false, 3.0)
	draw_line(Vector2(640, 64), Vector2(640, 656), Color("e8f4ed"), 3.0)
	draw_arc(CENTER, 78.0, 0.0, TAU, 72, Color("e8f4ed"), 3.0)
	draw_circle(CENTER, 4.5, Color("e8f4ed"))
	# Penalty areas and six-yard boxes.
	draw_rect(Rect2(80, 205, 170, 310), Color("e8f4ed"), false, 3.0)
	draw_rect(Rect2(80, 270, 65, 180), Color("e8f4ed"), false, 3.0)
	draw_rect(Rect2(1030, 205, 170, 310), Color("e8f4ed"), false, 3.0)
	draw_rect(Rect2(1135, 270, 65, 180), Color("e8f4ed"), false, 3.0)
	draw_arc(Vector2(250, 360), 70.0, -1.18, 1.18, 40, Color("e8f4ed"), 3.0)
	draw_arc(Vector2(1030, 360), 70.0, PI - 1.18, PI + 1.18, 40, Color("e8f4ed"), 3.0)
	# Goals and net lines.
	draw_rect(Rect2(49, GOAL_TOP, 31, GOAL_BOTTOM - GOAL_TOP), Color("ffffff"), false, 5.0)
	draw_rect(Rect2(1200, GOAL_TOP, 31, GOAL_BOTTOM - GOAL_TOP), Color("ffffff"), false, 5.0)
	for y in range(0, 5):
		var yy := GOAL_TOP + float(y) * (GOAL_BOTTOM - GOAL_TOP) / 4.0
		draw_line(Vector2(50, yy), Vector2(80, yy), Color(0.9, 0.95, 1.0, 0.5), 1.0)
		draw_line(Vector2(1200, yy), Vector2(1230, yy), Color(0.9, 0.95, 1.0, 0.5), 1.0)


func _draw_players() -> void:
	for p in players:
		var pos: Vector2 = p["pos"]
		var team: int = p["team"]
		var base_color := Color("e34c4c") if team == 0 else Color("3f8fe8")
		if p["role"] == "GK":
			base_color = Color("f0c849") if team == 0 else Color("b57cff")
		draw_circle(pos + Vector2(2, 3), 18.0, Color(0, 0, 0, 0.22))
		draw_circle(pos, 17.0, Color("f8f8f8"))
		draw_circle(pos, 14.0, base_color)
		draw_circle(pos + Vector2(-4, -4), 4.0, Color(1, 1, 1, 0.28))
		if int(p.get("control_id", 0)) == local_player_id:
			draw_arc(pos, 22.0, 0.0, TAU, 32, Color("ffe56a"), 3.0)
		draw_string(ThemeDB.fallback_font, pos + Vector2(-10, 5), str(p["number"]), HORIZONTAL_ALIGNMENT_CENTER, 20, 13, Color.WHITE)
		draw_string(ThemeDB.fallback_font, pos + Vector2(-30, -23), str(p["name"]).substr(0, 9), HORIZONTAL_ALIGNMENT_CENTER, 62, 10, Color.WHITE)


func _draw_ball() -> void:
	draw_circle(ball_pos + Vector2(2, 3), 9.0, Color(0, 0, 0, 0.24))
	draw_circle(ball_pos, 8.0, Color("ffffff"))
	draw_circle(ball_pos, 3.0, Color("222c35"))
	draw_line(ball_pos + Vector2(-5, -3), ball_pos + Vector2(5, 3), Color("333c45"), 1.5)


func _simulate_match(delta: float, local_dir: Vector2, local_action: String, friend_dir: Vector2, friend_action: String) -> void:
	if match_mode != "training" and match_mode != "goalkeeper":
		match_seconds = maxf(0.0, match_seconds - delta)
		if match_seconds <= 0.0:
			_finish_match()
			return
	_update_controlled_player(1, local_dir, local_action, delta)
	if match_mode == "online":
		_update_controlled_player(2, friend_dir, friend_action, delta)
	_update_ai_players(delta)
	_update_set_piece_ai(delta)
	_update_ball(delta)
	_check_goalkeeper_saves()
	if match_mode == "goalkeeper":
		_update_goalkeeper_challenge(delta)
	if message_time > 0.0:
		message_time -= delta
		if message_time <= 0.0 and set_piece_type == "":
			match_message = ""


func _update_controlled_player(control_id: int, move_dir: Vector2, action: String, delta: float) -> void:
	var index := _find_controlled_player_index(control_id)
	if index < 0:
		return
	var p: Dictionary = players[index]
	var pos: Vector2 = p["pos"]
	var running := sprint_held if control_id == 1 else remote_sprint_held
	var speed := 250.0 if running else 185.0
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	pos += move_dir * speed * delta
	if p["role"] == "GK":
		if int(p["team"]) == 0:
			pos.x = clampf(pos.x, 102.0, 185.0)
		else:
			pos.x = clampf(pos.x, 1095.0, 1178.0)
		pos.y = clampf(pos.y, 245.0, 475.0)
	else:
		pos.x = clampf(pos.x, 95.0, 1185.0)
		pos.y = clampf(pos.y, 80.0, 640.0)
	p["pos"] = pos
	players[index] = p
	if pos.distance_to(ball_pos) < 34.0 and (ball_vel.length() < 240.0 or ball_pos.distance_to(pos) < 23.0):
		var follow := move_dir.normalized() if move_dir.length() > 0.1 else Vector2(1.0 if int(p["team"]) == 0 else -1.0, 0.0)
		ball_pos = pos + follow * 23.0
		ball_vel = move_dir * 115.0
		last_touch_team = int(p["team"])
	if action != "":
		match action:
			"shoot":
				_shoot_for_player(p, false)
			"curve":
				_shoot_for_player(p, true)
			"pass":
				_pass_for_player(index, p)
			"tackle":
				_try_tackle(p)
			"clear":
				_shoot_for_player(p, false)


func _update_ai_players(delta: float) -> void:
	ai_kick_timer -= delta
	for i in range(players.size()):
		var p: Dictionary = players[i]
		if int(p.get("control_id", 0)) != 0:
			continue
		var team: int = int(p["team"])
		var role: String = str(p["role"])
		var home: Vector2 = SLOT_LAYOUT[role]
		if team == 1:
			home.x = 1280.0 - home.x
		var target := home
		if role == "GK":
			target.y = clampf(ball_pos.y, 275.0, 445.0)
		else:
			var nearest := _nearest_player_index(team, ball_pos)
			if nearest == i:
				target = ball_pos + Vector2(-28.0 if team == 0 else 28.0, 0.0)
			elif home.distance_to(ball_pos) < 330.0:
				target = home.lerp(ball_pos, 0.17)
		var pos: Vector2 = p["pos"]
		var diff := target - pos
		if diff.length() > 4.0:
			pos += diff.normalized() * minf(diff.length(), 125.0 * delta)
		p["pos"] = pos
		players[i] = p
		if role != "GK" and _nearest_player_index(team, ball_pos) == i and pos.distance_to(ball_pos) < 36.0 and ai_kick_timer <= 0.0 and set_piece_type == "":
			var goal := Vector2(1205.0, 360.0) if team == 0 else Vector2(75.0, 360.0)
			var aim := (goal - ball_pos).normalized()
			ball_vel = aim * randf_range(420.0, 610.0) + Vector2(0, randf_range(-65.0, 65.0))
			last_touch_team = team
			ai_kick_timer = randf_range(1.6, 2.5)


func _update_set_piece_ai(delta: float) -> void:
	if set_piece_type == "":
		return
	set_piece_auto_timer -= delta
	if set_piece_auto_timer > 0.0:
		return
	var has_human := false
	for p in players:
		if int(p["team"]) == set_piece_team and int(p.get("control_id", 0)) != 0:
			has_human = true
			break
	if has_human:
		set_piece_auto_timer = 999.0
		return
	var goal := Vector2(1200.0, 360.0) if set_piece_team == 0 else Vector2(80.0, 360.0)
	ball_vel = (goal - ball_pos).normalized() * 620.0
	last_touch_team = set_piece_team
	set_piece_type = ""
	_set_message("Искусственный игрок ввёл мяч в игру", 1.2)


func _update_ball(delta: float) -> void:
	if set_piece_type != "":
		ball_vel = Vector2.ZERO
		return
	if ball_curve_time > 0.0 and ball_vel.length() > 1.0:
		var perpendicular := Vector2(-ball_vel.y, ball_vel.x).normalized()
		ball_vel += perpendicular * ball_curve * delta
		ball_curve_time -= delta
	ball_pos += ball_vel * delta
	ball_vel *= pow(0.985, delta * 60.0)
	if ball_vel.length() < 7.0:
		ball_vel = Vector2.ZERO
	# Goal checks.
	if ball_pos.x > 1202.0 and ball_pos.y >= GOAL_TOP and ball_pos.y <= GOAL_BOTTOM:
		red_score += 1
		_goal_scored("КРАСНЫЕ ЗАБИВАЮТ!")
		return
	if ball_pos.x < 78.0 and ball_pos.y >= GOAL_TOP and ball_pos.y <= GOAL_BOTTOM:
		blue_score += 1
		_goal_scored("СИНИЕ ЗАБИВАЮТ!")
		return
	# Touch line = throw-in.
	if ball_pos.y < FIELD.position.y or ball_pos.y > FIELD.end.y:
		var awarded := 1 - last_touch_team
		ball_pos.y = FIELD.position.y + 8.0 if ball_pos.y < FIELD.position.y else FIELD.end.y - 8.0
		ball_pos.x = clampf(ball_pos.x, 100.0, 1180.0)
		_start_set_piece("АУТ / THROW-IN", awarded)
		return
	# Goal line = corner or goal kick.
	if ball_pos.x < FIELD.position.x or ball_pos.x > FIELD.end.x:
		var defending_team := 0 if ball_pos.x < FIELD.position.x else 1
		var awarded_team := 1 - defending_team if last_touch_team == defending_team else defending_team
		if awarded_team != defending_team:
			ball_pos.x = 88.0 if defending_team == 0 else 1192.0
			ball_pos.y = 75.0 if ball_pos.y < CENTER.y else 645.0
			_start_set_piece("УГЛОВОЙ / CORNER", awarded_team)
		else:
			ball_pos.x = 155.0 if defending_team == 0 else 1125.0
			ball_pos.y = 360.0
			_start_set_piece("УДАР ОТ ВОРОТ / GOAL KICK", awarded_team)


func _check_goalkeeper_saves() -> void:
	for p in players:
		if str(p["role"]) != "GK":
			continue
		var pos: Vector2 = p["pos"]
		if pos.distance_to(ball_pos) < 28.0 and ball_vel.length() > 90.0:
			ball_vel = Vector2(260.0 if int(p["team"]) == 0 else -260.0, randf_range(-150.0, 150.0))
			ball_pos = pos + Vector2(25.0 if int(p["team"]) == 0 else -25.0, 0)
			last_touch_team = int(p["team"])
			if match_mode == "goalkeeper" and int(p.get("control_id", 0)) == local_player_id:
				saves += 1
				_set_message("СЕЙВ! Отражено ударов: %d" % saves, 1.4)


func _update_goalkeeper_challenge(delta: float) -> void:
	goalkeeper_shot_timer -= delta
	if goalkeeper_shot_timer <= 0.0 and ball_vel.length() < 80.0:
		ball_pos = Vector2(420.0, randf_range(255.0, 465.0))
		ball_vel = Vector2(-randf_range(530.0, 720.0), randf_range(-95.0, 95.0))
		last_touch_team = 1
		goalkeeper_shot_timer = randf_range(2.5, 3.8)


func _shoot_for_player(p: Dictionary, curved: bool) -> void:
	var team: int = int(p["team"])
	if set_piece_type != "" and set_piece_team != team:
		return
	if ball_pos.distance_to(p["pos"]) > 60.0 and set_piece_type == "":
		return
	var target := Vector2(1200.0, 360.0) if team == 0 else Vector2(80.0, 360.0)
	var direction := (target - ball_pos).normalized()
	if curved:
		var side := -1.0 if ball_pos.y < 360.0 else 1.0
		direction = direction.rotated(deg_to_rad(13.0 * side))
		ball_curve = 560.0 * side
		ball_curve_time = 0.8
	else:
		ball_curve = 0.0
		ball_curve_time = 0.0
	var power := 760.0
	if set_piece_type.find("PENALTY") >= 0:
		power = 900.0
	elif set_piece_type != "":
		power = 640.0
	ball_vel = direction * power
	last_touch_team = team
	if set_piece_type != "":
		set_piece_type = ""
		_set_message("Мяч в игре!", 1.0)


func _pass_for_player(index: int, p: Dictionary) -> void:
	var team: int = int(p["team"])
	if set_piece_type != "" and set_piece_team != team:
		return
	if ball_pos.distance_to(p["pos"]) > 60.0 and set_piece_type == "":
		return
	var best_index := -1
	var best_distance := 99999.0
	for i in range(players.size()):
		if i == index or int(players[i]["team"]) != team:
			continue
		var d: float = p["pos"].distance_to(players[i]["pos"])
		if d > 35.0 and d < best_distance:
			best_distance = d
			best_index = i
	if best_index >= 0:
		var target: Vector2 = players[best_index]["pos"]
		ball_vel = (target - ball_pos).normalized() * 490.0
		last_touch_team = team
		if set_piece_type != "":
			set_piece_type = ""
	else:
		_shoot_for_player(p, false)


func _try_tackle(p: Dictionary) -> void:
	if set_piece_type != "":
		return
	var team: int = int(p["team"])
	var nearest_opponent := -1
	var nearest_distance := 99999.0
	for i in range(players.size()):
		if int(players[i]["team"]) == team:
			continue
		var d: float = p["pos"].distance_to(players[i]["pos"])
		if d < nearest_distance:
			nearest_distance = d
			nearest_opponent = i
	if nearest_opponent >= 0 and nearest_distance < 47.0 and ball_pos.distance_to(p["pos"]) < 58.0:
		var opponent: Dictionary = players[nearest_opponent]
		var opponent_pos: Vector2 = opponent["pos"]
		if randf() < 0.20:
			_call_foul(team, opponent_pos)
		else:
			ball_vel = (Vector2(1.0 if team == 0 else -1.0, randf_range(-0.6, 0.6))).normalized() * 280.0
			last_touch_team = team
			_set_message("Отбор!", 0.8)


func _call_foul(offending_team: int, foul_pos: Vector2) -> void:
	var attacking_team := 1 - offending_team
	set_piece_team = attacking_team
	set_piece_auto_timer = 2.0
	if (offending_team == 0 and foul_pos.x < 240.0) or (offending_team == 1 and foul_pos.x > 1040.0):
		set_piece_type = "PENALTY / ПЕНАЛЬТИ"
		ball_pos = Vector2(150.0, 360.0) if attacking_team == 1 else Vector2(1130.0, 360.0)
	else:
		set_piece_type = "FREE KICK / ШТРАФНОЙ"
		ball_pos = Vector2(clampf(foul_pos.x, 150.0, 1130.0), clampf(foul_pos.y, 100.0, 620.0))
	ball_vel = Vector2.ZERO
	_set_message("ФОЛ! %s" % set_piece_type, 3.0)


func _start_set_piece(title: String, team: int) -> void:
	set_piece_type = title
	set_piece_team = team
	set_piece_auto_timer = 2.0
	ball_vel = Vector2.ZERO
	_set_message("%s — владение %s. Нажми УДАР или ПАС." % [title, "КРАСНЫХ" if team == 0 else "СИНИХ"], 4.0)


func _goal_scored(text: String) -> void:
	ball_vel = Vector2.ZERO
	ball_pos = CENTER
	set_piece_type = ""
	set_piece_auto_timer = 0.0
	_set_message(text, 2.0)
	if match_mode == "goalkeeper":
		goalkeeper_shot_timer = 1.2


func _find_controlled_player_index(control_id: int) -> int:
	for i in range(players.size()):
		if int(players[i].get("control_id", 0)) == control_id:
			return i
	return -1


func _nearest_player_index(team: int, target: Vector2) -> int:
	var best_index := -1
	var best_distance := 99999.0
	for i in range(players.size()):
		if int(players[i]["team"]) != team:
			continue
		var d: float = players[i]["pos"].distance_to(target)
		if d < best_distance:
			best_distance = d
			best_index = i
	return best_index


func _get_input_dir() -> Vector2:
	var x := float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
	var y := float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP))
	x += float(direction_buttons["right"]) - float(direction_buttons["left"])
	y += float(direction_buttons["down"]) - float(direction_buttons["up"])
	var result := Vector2(x, y)
	if result.length() > 1.0:
		result = result.normalized()
	return result


func _consume_action() -> String:
	var result := queued_action
	queued_action = ""
	return result


func _queue_action(action: String) -> void:
	queued_action = action


func _set_direction(direction: String, held: bool) -> void:
	direction_buttons[direction] = held


func _set_sprint(held: bool) -> void:
	sprint_held = held


func _set_message(text: String, duration: float) -> void:
	match_message = text
	message_time = duration
	if message_label != null:
		message_label.text = text


func _start_match(mode: String, from_network: bool = false) -> void:
	match_mode = mode
	match_active = true
	screen_name = "match"
	red_score = 0
	blue_score = 0
	match_seconds = 180.0
	if mode == "training":
		match_seconds = 9999.0
	elif mode == "goalkeeper":
		match_seconds = 9999.0
		profile_position = "GK"
		profile_team = 0
	if mode == "online":
		if not from_network:
			local_player_id = 1
		else:
			local_player_id = 2
		local_team = 0 if local_player_id == 1 else 1
	else:
		local_player_id = 1
		local_team = profile_team
	set_piece_type = ""
	set_piece_team = 0
	set_piece_auto_timer = 0.0
	ball_pos = CENTER
	ball_vel = Vector2.ZERO
	ball_curve = 0.0
	ball_curve_time = 0.0
	last_touch_team = 0
	saves = 0
	ai_kick_timer = 1.2
	goalkeeper_shot_timer = 2.0
	match_message = ""
	message_time = 0.0
	players.clear()
	_spawn_players()
	_build_match_ui()
	queue_redraw()


func _spawn_players() -> void:
	var red_data := {"name": profile_name, "number": profile_number, "role": profile_position}
	var blue_data := {"name": "Blue AI", "number": 9, "role": "ST"}
	if match_mode == "online":
		red_data = {"name": str(remote_profile.get("host_name", profile_name)), "number": int(remote_profile.get("host_number", profile_number)), "role": str(remote_profile.get("host_role", profile_position))}
		blue_data = {"name": str(remote_profile.get("client_name", "Friend")), "number": int(remote_profile.get("client_number", 7)), "role": str(remote_profile.get("client_role", "ST"))}
	elif profile_team == 1:
		blue_data = red_data
		red_data = {"name": "Red AI", "number": 10, "role": "ST"}
	for team in range(2):
		for slot in SLOT_IDS:
			var pos: Vector2 = SLOT_LAYOUT[slot]
			if team == 1:
				pos.x = 1280.0 - pos.x
			var player_name := ("Red " if team == 0 else "Blue ") + slot
			var number := SLOT_IDS.find(slot) + 1
			var control_id := 0
			if team == 0 and slot == str(red_data["role"]):
				player_name = str(red_data["name"])
				number = int(red_data["number"])
				control_id = 1 if match_mode == "online" or profile_team == 0 else 0
			if team == 1 and slot == str(blue_data["role"]):
				player_name = str(blue_data["name"])
				number = int(blue_data["number"])
				if match_mode == "online":
					control_id = 2
				elif profile_team == 1:
					control_id = 1
			players.append({"team": team, "role": slot, "pos": pos, "name": player_name, "number": number, "control_id": control_id})


func _finish_match() -> void:
	match_active = false
	if match_mode == "goalkeeper":
		profile_position = pre_match_profile_position
		profile_team = pre_match_profile_team
	if match_mode != "training" and match_mode != "goalkeeper":
		_record_result()
	_save_data()
	if match_mode == "online" and multiplayer.is_server():
		rpc("receive_snapshot", _make_snapshot())
	_show_result_screen()


func _record_result() -> void:
	red_table["played"] = int(red_table["played"]) + 1
	blue_table["played"] = int(blue_table["played"]) + 1
	red_table["gf"] = int(red_table["gf"]) + red_score
	red_table["ga"] = int(red_table["ga"]) + blue_score
	blue_table["gf"] = int(blue_table["gf"]) + blue_score
	blue_table["ga"] = int(blue_table["ga"]) + red_score
	if red_score > blue_score:
		red_table["wins"] = int(red_table["wins"]) + 1
		red_table["points"] = int(red_table["points"]) + 3
		blue_table["losses"] = int(blue_table["losses"]) + 1
	elif blue_score > red_score:
		blue_table["wins"] = int(blue_table["wins"]) + 1
		blue_table["points"] = int(blue_table["points"]) + 3
		red_table["losses"] = int(red_table["losses"]) + 1
	else:
		red_table["draws"] = int(red_table["draws"]) + 1
		blue_table["draws"] = int(blue_table["draws"]) + 1
		red_table["points"] = int(red_table["points"]) + 1
		blue_table["points"] = int(blue_table["points"]) + 1


func _show_result_screen() -> void:
	var box := _make_screen("МАТЧ ОКОНЧЕН", "Итоговый счёт")
	var result := Label.new()
	result.text = "🔴  %d : %d  🔵" % [red_score, blue_score]
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.add_theme_font_size_override("font_size", 48)
	box.add_child(result)
	var info := Label.new()
	info.text = "Сейвы в режиме вратаря: %d" % saves
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.add_theme_font_size_override("font_size", 21)
	box.add_child(info)
	_add_button(box, "СНОВА ИГРАТЬ", func(): _start_match("quick"))
	_add_button(box, "ГЛАВНОЕ МЕНЮ", _show_main_menu)


func _build_match_ui() -> void:
	_clear_ui()
	# Scoreboard.
	var top := Panel.new()
	top.position = Vector2(420, 8)
	top.size = Vector2(440, 58)
	top.add_theme_stylebox_override("panel", _panel_style(Color(0.025, 0.05, 0.075, 0.92)))
	ui_root.add_child(top)
	score_label = Label.new()
	score_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	score_label.add_theme_font_size_override("font_size", 25)
	top.add_child(score_label)
	timer_label = Label.new()
	timer_label.position = Vector2(590, 70)
	timer_label.size = Vector2(100, 32)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 20)
	ui_root.add_child(timer_label)
	message_label = Label.new()
	message_label.position = Vector2(250, 105)
	message_label.size = Vector2(780, 46)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.add_theme_font_size_override("font_size", 19)
	message_label.add_theme_color_override("font_color", Color("fff0a5"))
	ui_root.add_child(message_label)
	stats_label = Label.new()
	stats_label.position = Vector2(15, 8)
	stats_label.size = Vector2(290, 45)
	stats_label.add_theme_font_size_override("font_size", 16)
	ui_root.add_child(stats_label)
	# Leave field view unobstructed in the middle; touch controls sit near edges.
	_add_touch_button("◀", Vector2(18, 552), Vector2(62, 62), "left")
	_add_touch_button("▶", Vector2(150, 552), Vector2(62, 62), "right")
	_add_touch_button("▲", Vector2(84, 486), Vector2(62, 62), "up")
	_add_touch_button("▼", Vector2(84, 618), Vector2(62, 62), "down")
	_add_touch_action("ПАС", Vector2(945, 565), Vector2(82, 58), "pass")
	_add_touch_action("УДАР", Vector2(1032, 495), Vector2(92, 66), "shoot")
	_add_touch_action("КРУЧЕНЫЙ", Vector2(1127, 565), Vector2(136, 58), "curve")
	_add_touch_action("ОТБОР", Vector2(1032, 635), Vector2(92, 54), "tackle")
	var sprint := _control_button("РЫВОК", Vector2(945, 635), Vector2(82, 54))
	sprint.button_down.connect(_set_sprint.bind(true))
	sprint.button_up.connect(_set_sprint.bind(false))
	var menu_button := _control_button("МЕНЮ", Vector2(1110, 8), Vector2(145, 48))
	menu_button.pressed.connect(_exit_match)
	if set_piece_type != "":
		_add_touch_action("ВВЕСТИ МЯЧ", Vector2(545, 635), Vector2(190, 54), "shoot")
	_update_match_labels()


func _update_match_labels() -> void:
	if score_label == null or not is_instance_valid(score_label):
		return
	score_label.text = "🔴 %d     QAZAQ FIELD     %d 🔵" % [red_score, blue_score]
	if match_mode == "training" or match_mode == "goalkeeper":
		timer_label.text = "ТРЕНИРОВКА"
	else:
		var seconds := int(match_seconds)
		timer_label.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	message_label.text = match_message
	stats_label.text = "СЕЙВЫ: %d   |   WASD / кнопки" % saves


func _exit_match() -> void:
	match_active = false
	if match_mode == "goalkeeper":
		profile_position = pre_match_profile_position
		profile_team = pre_match_profile_team
		_save_data()
	if match_mode == "online":
		multiplayer.multiplayer_peer = null
		is_network_host = false
		remote_joined = false
	_show_main_menu()


func _show_main_menu() -> void:
	match_active = false
	screen_name = "menu"
	var box := _make_screen("QAZAQ FOOTBALL", "МОБИЛЬНЫЙ 2D ФУТБОЛ • СЕЗОН 2026")
	var status := Label.new()
	status.text = "%s  |  №%d  |  %s" % [profile_name, profile_number, profile_position]
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 20)
	box.add_child(status)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	_add_button(grid, "БЫСТРЫЙ МАТЧ  11×11", func(): _start_match("quick"))
	_add_button(grid, "ТРЕНИРОВКА", func(): _start_match("training"))
	_add_button(grid, "РЕЖИМ ВРАТАРЯ", func(): _start_match("goalkeeper"))
	_add_button(grid, "КУБОК / ТУРНИР", func(): _start_match("tournament"))
	_add_button(grid, "МОЙ ИГРОК", _show_profile)
	_add_button(grid, "ТАБЛИЦА ЛИГИ", _show_tables)
	_add_button(grid, "ИГРАТЬ С ДРУГОМ", _show_multiplayer)
	_add_button(grid, "НАСТРОЙКИ", _show_settings)
	var hint := Label.new()
	hint.text = "Аут • угловой • пенальти • штрафной • удар от ворот • фолы • крученый удар"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 16)
	box.add_child(hint)


func _show_profile() -> void:
	screen_name = "profile"
	var box := _make_screen("МОЙ ФУТБОЛИСТ", "Создай своего игрока и выбери позицию")
	var name_label := _new_label("Имя игрока")
	box.add_child(name_label)
	profile_name_edit = LineEdit.new()
	profile_name_edit.text = profile_name
	profile_name_edit.placeholder_text = "Например: Baha"
	profile_name_edit.custom_minimum_size = Vector2(0, 46)
	box.add_child(profile_name_edit)
	box.add_child(_new_label("Номер на футболке (1–99)"))
	profile_number_edit = LineEdit.new()
	profile_number_edit.text = str(profile_number)
	profile_number_edit.placeholder_text = "10"
	profile_number_edit.custom_minimum_size = Vector2(0, 46)
	profile_number_edit.max_length = 2
	profile_number_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	box.add_child(profile_number_edit)
	box.add_child(_new_label("Команда"))
	profile_team_select = OptionButton.new()
	profile_team_select.add_item("Красная команда", 0)
	profile_team_select.add_item("Синяя команда", 1)
	profile_team_select.select(profile_team)
	profile_team_select.custom_minimum_size = Vector2(0, 44)
	box.add_child(profile_team_select)
	box.add_child(_new_label("Позиция (каждый слот — отдельное место)"))
	profile_position_select = OptionButton.new()
	profile_position_select.custom_minimum_size = Vector2(0, 44)
	for i in range(SLOT_IDS.size()):
		profile_position_select.add_item(SLOT_LABELS[i], i)
	profile_position_select.select(maxi(0, SLOT_IDS.find(profile_position)))
	box.add_child(profile_position_select)
	var slot_hint := _new_label("Каждая позиция — отдельный слот в составе. Твой футболист заменяет AI на выбранной позиции, поэтому дубликатов в стартовом составе нет.")
	slot_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(slot_hint)
	_add_button(box, "СОХРАНИТЬ ИГРОКА", _save_profile)
	_add_button(box, "НАЗАД", _show_main_menu)


func _save_profile() -> void:
	var new_name := profile_name_edit.text.strip_edges()
	if new_name.is_empty():
		new_name = "Player"
	var num_text := profile_number_edit.text.strip_edges()
	var num := int(num_text) if num_text.is_valid_int() else 10
	if num < 1 or num > 99:
		_show_notice("Номер должен быть от 1 до 99")
		return
	profile_name = new_name.substr(0, 16)
	profile_number = num
	profile_team = profile_team_select.get_selected_id()
	profile_position = SLOT_IDS[profile_position_select.get_selected_id()]
	_save_data()
	_show_notice("Игрок сохранён: %s  №%d  %s" % [profile_name, profile_number, profile_position])


func _show_tables() -> void:
	screen_name = "tables"
	var box := _make_screen("ТАБЛИЦА ЛИГИ", "Локальная таблица результатов твоих матчей")
	var header := HBoxContainer.new()
	box.add_child(header)
	for text in ["КОМАНДА", "И", "В", "Н", "П", "МЯЧИ", "ОЧКИ"]:
		var h := _new_label(text)
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_theme_font_size_override("font_size", 15)
		header.add_child(h)
	_add_table_row(box, "QAZAQ RED", red_table)
	_add_table_row(box, "QAZAQ BLUE", blue_table)
	_add_table_row(box, "AKTAU UNITED", {"played": 0, "wins": 0, "draws": 0, "losses": 0, "gf": 0, "ga": 0, "points": 0})
	_add_table_row(box, "ALMATY CITY", {"played": 0, "wins": 0, "draws": 0, "losses": 0, "gf": 0, "ga": 0, "points": 0})
	_add_button(box, "НАЗАД", _show_main_menu)


func _add_table_row(parent: VBoxContainer, name: String, data: Dictionary) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var vals := [name, str(data["played"]), str(data["wins"]), str(data["draws"]), str(data["losses"]), "%d:%d" % [data["gf"], data["ga"]], str(data["points"])]
	for i in range(vals.size()):
		var label := _new_label(vals[i])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_font_size_override("font_size", 16)
		row.add_child(label)


func _show_multiplayer() -> void:
	screen_name = "multiplayer"
	var box := _make_screen("ИГРА С ДРУГОМ", "Создай комнату или подключись по коду в одной Wi-Fi сети")
	_add_button(box, "СОЗДАТЬ КОМНАТУ", _host_room)
	box.add_child(_new_label("Код комнаты — это адрес хоста в локальной сети без точек"))
	room_code_edit = LineEdit.new()
	room_code_edit.placeholder_text = "Например: 192168001042"
	room_code_edit.custom_minimum_size = Vector2(0, 48)
	room_code_edit.max_length = 15
	room_code_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	box.add_child(room_code_edit)
	_add_button(box, "ПРИСОЕДИНИТЬСЯ", _join_room)
	lobby_status_label = _new_label("Статус: не подключено")
	lobby_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(lobby_status_label)
	_add_button(box, "НАЗАД", _show_main_menu)


func _host_room() -> void:
	net_peer = ENetMultiplayerPeer.new()
	var error := net_peer.create_server(SERVER_PORT, 1)
	if error != OK:
		lobby_status_label.text = "Не удалось создать комнату. Код ошибки: %d" % error
		return
	multiplayer.multiplayer_peer = net_peer
	is_network_host = true
	remote_joined = false
	room_code = _get_local_ip_code()
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
	if lobby_status_label != null:
		lobby_status_label.text = "Комната создана!\nКОД: %s\nДруг должен быть в той же Wi-Fi сети. После подключения нажми СТАРТ." % room_code
	if current_screen_box != null:
		_add_button(current_screen_box, "СТАРТ МАТЧА С ДРУГОМ", _start_online_match)


func _join_room() -> void:
	var digits := room_code_edit.text.strip_edges().replace(" ", "").replace("-", "").replace(".", "")
	if digits.length() != 12 or not digits.is_valid_int():
		lobby_status_label.text = "Нужен 12-значный код IPv4, например 192168001042."
		return
	var ip := "%s.%s.%s.%s" % [digits.substr(0, 3), digits.substr(3, 3), digits.substr(6, 3), digits.substr(9, 3)]
	var octets := ip.split(".")
	for octet in octets:
		if int(octet) > 255:
			lobby_status_label.text = "Неверный код комнаты."
			return
	net_peer = ENetMultiplayerPeer.new()
	var error := net_peer.create_client(ip, SERVER_PORT)
	if error != OK:
		lobby_status_label.text = "Не удалось подключиться: %d" % error
		return
	multiplayer.multiplayer_peer = net_peer
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	lobby_status_label.text = "Подключение к %s ..." % ip


func _get_local_ip_code() -> String:
	for address in IP.get_local_addresses():
		if address.contains(".") and not address.begins_with("127.") and not address.begins_with("169.254."):
			var parts := address.split(".")
			if parts.size() == 4:
				return "%03d%03d%03d%03d" % [int(parts[0]), int(parts[1]), int(parts[2]), int(parts[3])]
	return "127000000001"


func _on_peer_connected(id: int) -> void:
	if lobby_status_label != null and is_instance_valid(lobby_status_label):
		lobby_status_label.text = "Друг подключился (ID %d). Получаем его профиль..." % id


func _on_connected_to_server() -> void:
	rpc_id(1, "request_join", profile_name, profile_number, profile_position)
	if lobby_status_label != null:
		lobby_status_label.text = "Подключено! Ожидаем, пока хозяин начнёт матч."


func _on_connection_failed() -> void:
	if lobby_status_label != null:
		lobby_status_label.text = "Подключение не удалось. Проверьте Wi-Fi и код."
	multiplayer.multiplayer_peer = null


@rpc("any_peer", "call_remote", "reliable")
func request_join(friend_name: String, friend_number: int, friend_role: String) -> void:
	if not multiplayer.is_server():
		return
	remote_profile = {"name": friend_name, "number": friend_number, "role": friend_role}
	remote_joined = true
	if lobby_status_label != null and is_instance_valid(lobby_status_label):
		lobby_status_label.text = "Друг: %s  №%d  %s — готов." % [friend_name, friend_number, friend_role]


func _start_online_match() -> void:
	if not is_network_host:
		return
	if not remote_joined:
		if lobby_status_label != null:
			lobby_status_label.text = "Сначала дождись подключения друга."
		return
	var host_data := {"host_name": profile_name, "host_number": profile_number, "host_role": profile_position}
	var client_data := {"client_name": str(remote_profile["name"]), "client_number": int(remote_profile["number"]), "client_role": str(remote_profile["role"])}
	remote_profile = host_data.merged(client_data, true)
	_start_match("online")
	rpc("client_start_match", host_data, client_data)


@rpc("authority", "call_remote", "reliable")
func client_start_match(host_data: Dictionary, client_data: Dictionary) -> void:
	remote_profile = host_data.merged(client_data, true)
	_start_match("online", true)


@rpc("any_peer", "call_remote", "unreliable")
func receive_input(direction: Vector2, action: String, is_sprinting: bool) -> void:
	if not multiplayer.is_server():
		return
	remote_input_dir = direction
	remote_sprint_held = is_sprinting
	if action != "":
		remote_action = action


@rpc("authority", "call_remote", "unreliable")
func receive_snapshot(snapshot: Dictionary) -> void:
	if multiplayer.is_server() or not match_active:
		return
	if bool(snapshot.get("finished", false)):
		red_score = int(snapshot.get("red_score", red_score))
		blue_score = int(snapshot.get("blue_score", blue_score))
		match_active = false
		_record_result()
		_save_data()
		_show_result_screen()
		return
	var incoming_players: Array = snapshot.get("players", [])
	players.clear()
	for incoming_player in incoming_players:
		players.append(incoming_player)
	ball_pos = snapshot.get("ball_pos", ball_pos)
	ball_vel = snapshot.get("ball_vel", ball_vel)
	red_score = int(snapshot.get("red_score", red_score))
	blue_score = int(snapshot.get("blue_score", blue_score))
	match_seconds = float(snapshot.get("match_seconds", match_seconds))
	match_message = str(snapshot.get("match_message", match_message))
	set_piece_type = str(snapshot.get("set_piece_type", set_piece_type))
	saves = int(snapshot.get("saves", saves))


func _make_snapshot() -> Dictionary:
	return {
		"players": players,
		"ball_pos": ball_pos,
		"ball_vel": ball_vel,
		"red_score": red_score,
		"blue_score": blue_score,
		"match_seconds": match_seconds,
		"match_message": match_message,
		"set_piece_type": set_piece_type,
		"saves": saves,
		"finished": not match_active
	}


func _show_settings() -> void:
	screen_name = "settings"
	var box := _make_screen("НАСТРОЙКИ", "Управление и экран")
	var controls := _new_label("ПК: WASD — движение, J — удар, K — пас, L — крученый удар, E — отбор.\nТелефон: экранные кнопки движения и действий.\nОриентация: горизонтальная.\nСкорость матча и правила находятся в игровой логике main.gd.")
	controls.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(controls)
	_add_button(box, "НАЗАД", _show_main_menu)


func _show_notice(text: String) -> void:
	var box := _make_screen("ГОТОВО", text)
	_add_button(box, "ПРОДОЛЖИТЬ", _show_main_menu)


func _make_screen(title_text: String, subtitle_text: String) -> VBoxContainer:
	_clear_ui()
	var bg := ColorRect.new()
	bg.color = Color(0.015, 0.035, 0.055, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.add_child(bg)
	var panel := PanelContainer.new()
	panel.position = Vector2(170, 35)
	panel.size = Vector2(940, 650)
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.085, 0.12, 0.97)))
	ui_root.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 11)
	margin.add_child(box)
	current_screen_box = box
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color("eaf5ff"))
	box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = subtitle_text
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 17)
	subtitle.add_theme_color_override("font_color", Color("9cc4d8"))
	box.add_child(subtitle)
	return box


func _clear_ui() -> void:
	if ui_root == null:
		return
	for child in ui_root.get_children():
		child.free()
	score_label = null
	timer_label = null
	message_label = null
	stats_label = null


func _new_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("edf5fb"))
	label.add_theme_font_size_override("font_size", 18)
	return label


func _add_button(parent: Control, text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 52)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_color_override("font_color", Color("f3f9ff"))
	button.add_theme_stylebox_override("normal", _button_style(Color("17496a")))
	button.add_theme_stylebox_override("hover", _button_style(Color("1d6289")))
	button.add_theme_stylebox_override("pressed", _button_style(Color("0d3148")))
	parent.add_child(button)
	button.pressed.connect(callback)
	return button


func _control_button(text: String, pos: Vector2, size: Vector2) -> Button:
	var button := Button.new()
	button.text = text
	button.position = pos
	button.size = size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 16)
	button.add_theme_color_override("font_color", Color("ffffff"))
	button.add_theme_stylebox_override("normal", _button_style(Color(0.02, 0.10, 0.16, 0.86)))
	button.add_theme_stylebox_override("hover", _button_style(Color(0.04, 0.22, 0.31, 0.95)))
	button.add_theme_stylebox_override("pressed", _button_style(Color(0.08, 0.35, 0.25, 0.95)))
	ui_root.add_child(button)
	return button


func _add_touch_button(text: String, pos: Vector2, size: Vector2, direction: String) -> void:
	var button := _control_button(text, pos, size)
	button.button_down.connect(_set_direction.bind(direction, true))
	button.button_up.connect(_set_direction.bind(direction, false))


func _add_touch_action(text: String, pos: Vector2, size: Vector2, action: String) -> void:
	var button := _control_button(text, pos, size)
	button.pressed.connect(_queue_action.bind(action))


func _button_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.32, 0.72, 0.86, 0.65)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 7
	style.content_margin_bottom = 7
	return style


func _panel_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.25, 0.65, 0.78, 0.7)
	style.set_border_width_all(2)
	style.set_corner_radius_all(18)
	return style


func _load_save() -> void:
	var config := ConfigFile.new()
	if config.load("user://qazaq_football.cfg") != OK:
		return
	profile_name = str(config.get_value("player", "name", profile_name))
	profile_number = int(config.get_value("player", "number", profile_number))
	profile_position = str(config.get_value("player", "position", profile_position))
	profile_team = int(config.get_value("player", "team", profile_team))
	red_table = config.get_value("table", "red", red_table)
	blue_table = config.get_value("table", "blue", blue_table)


func _save_data() -> void:
	var config := ConfigFile.new()
	config.set_value("player", "name", profile_name)
	config.set_value("player", "number", profile_number)
	config.set_value("player", "position", profile_position)
	config.set_value("player", "team", profile_team)
	config.set_value("table", "red", red_table)
	config.set_value("table", "blue", blue_table)
	config.save("user://qazaq_football.cfg")
