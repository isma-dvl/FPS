extends Node3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
const PORT := 2456
const MAX_PLAYERS := 10
const DAMAGE := 25
const MAX_HEALTH := 100
const ROUNDS_TO_WIN := 5
const ROUND_TIME := 120.0
const FREEZE_TIME := 4.0
const ROUND_END_TIME := 5.0
const MATCH_END_TIME := 10.0
const WARMUP_START_DELAY := 5.0
const WARMUP_RESPAWN_DELAY := 2.0
const TEAM_NAMES := ["BLEU", "ORANGE"]
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.55, 0.15)]

enum Phase { WARMUP, FREEZE, LIVE, ROUND_END, MATCH_END }

var players: Dictionary = {}
# peer_id -> { "name": String, "team": int, "kills": int, "deaths": int, "alive": bool }
var roster: Dictionary = {}
var game_started := false
var phase: int = Phase.WARMUP
var phase_time_left := -1.0
var team_scores: Array = [0, 0]
var round_number := 0
var last_result := -1
var state_sync_timer := 0.0
var scoreboard_refresh := 0.0
var last_shot_time: Dictionary = {}
var ready_peers: Array = []

var menu_layer: CanvasLayer
var hud_layer: CanvasLayer
var status_label: Label
var address_input: LineEdit
var name_input: LineEdit
var health_label: Label
var ammo_label: Label
var info_label: Label
var crosshair: Control
var damage_overlay: ColorRect
var team_labels: Array = []
var timer_label: Label
var center_label: Label
var dead_label: Label
var feed_box: VBoxContainer
var scoreboard_panel: PanelContainer
var scoreboard_content: HBoxContainer
var last_health := 100

func _ready() -> void:
	if _is_dedicated_server():
		_build_world()
		_start_render_server()
		return
	_build_world()
	_build_menu()
	_build_hud()
	_show_menu()

func _is_dedicated_server() -> bool:
	if OS.get_environment("RENDER").strip_edges() == "true":
		return true
	for argument in OS.get_cmdline_args():
		if argument == "--server" or argument == "--render-server":
			return true
	return false

func _get_server_port() -> int:
	var port_text := OS.get_environment("PORT").strip_edges()
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--port="):
			port_text = argument.split("=", true, 1)[1]
	if port_text.is_valid_int():
		return port_text.to_int()
	return PORT

func _start_render_server() -> void:
	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_server(_get_server_port(), "127.0.0.1")
	if error != OK:
		push_error("Erreur création serveur WebSocket : %s" % error)
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_match_state()
	game_started = true
	print("Serveur WebSocket Render en écoute sur le port %d" % _get_server_port())

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.10, 0.22, 0.42)
	sky_material.sky_horizon_color = Color(0.55, 0.68, 0.80)
	sky_material.ground_horizon_color = Color(0.45, 0.55, 0.65)
	sky_material.ground_bottom_color = Color(0.10, 0.12, 0.15)
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.72, 0.85)
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	add_child(sun)

	var floor_tex := _make_texture("floor")
	var wall_tex := _make_texture("wall")
	var cover_tex := _make_texture("cover")

	_make_box("ArenaFloor", Vector3(0, -0.5, 0), Vector3(42, 1, 42), Color(0.55, 0.62, 0.66), floor_tex, 0.25)
	# Walls around the arena
	var wall_color := Color(0.62, 0.72, 0.80)
	_make_box("NorthWall", Vector3(0, 2, -21), Vector3(42, 4, 1), wall_color, wall_tex, 0.25)
	_make_box("SouthWall", Vector3(0, 2, 21), Vector3(42, 4, 1), wall_color, wall_tex, 0.25)
	_make_box("EastWall", Vector3(21, 2, 0), Vector3(1, 4, 42), wall_color, wall_tex, 0.25)
	_make_box("WestWall", Vector3(-21, 2, 0), Vector3(1, 4, 42), wall_color, wall_tex, 0.25)

	# Low-poly cover blocks, arranged symmetrically.
	var cover_data := [
		[Vector3(-8, 0.8, -7), Vector3(4, 1.6, 2)],
		[Vector3(8, 0.8, -7), Vector3(4, 1.6, 2)],
		[Vector3(-8, 0.8, 7), Vector3(4, 1.6, 2)],
		[Vector3(8, 0.8, 7), Vector3(4, 1.6, 2)],
		[Vector3(0, 1.2, 0), Vector3(3, 2.4, 3)],
		[Vector3(-14, 0.6, 0), Vector3(2, 1.2, 5)],
		[Vector3(14, 0.6, 0), Vector3(2, 1.2, 5)],
		[Vector3(0, 0.7, -14), Vector3(5, 1.4, 2)],
		[Vector3(0, 0.7, 14), Vector3(5, 1.4, 2)]
	]
	for i in range(cover_data.size()):
		var d: Array = cover_data[i]
		var color := Color(0.30, 0.85, 0.92) if i % 2 == 0 else Color(1.0, 0.58, 0.32)
		_make_box("Cover_%02d" % i, d[0], d[1], color, cover_tex, 0.5)

	# Decorative pillars at the corners.
	for x in [-17.0, 17.0]:
		for z in [-17.0, 17.0]:
			_make_box("Pillar", Vector3(x, 1.5, z), Vector3(1.4, 3, 1.4), Color(0.75, 0.80, 0.86), wall_tex, 0.5)

func _make_texture(kind: String) -> ImageTexture:
	# Textures générées par code (aucun fichier externe nécessaire).
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	for y in range(size):
		for x in range(size):
			var v := 0.85
			match kind:
				"floor":
					if x % 64 < 2 or y % 64 < 2:
						v = 0.55
					elif x % 32 < 1 or y % 32 < 1:
						v = 0.75
				"wall":
					if y % 32 < 2:
						v = 0.55
					elif x % 64 < 2 and (y / 32) % 2 == 0:
						v = 0.60
					elif x % 64 < 2 and (y / 32) % 2 == 1 and x >= 32:
						v = 0.60
				"cover":
					var edge := mini(mini(x, size - 1 - x), mini(y, size - 1 - y))
					if edge < 5:
						v = 0.55
					elif absi(x - y) < 3 or absi(x + y - (size - 1)) < 3:
						v = 0.70
			v += rng.randf_range(-0.05, 0.05)
			img.set_pixel(x, y, Color(v, v, v, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _make_box(object_name: String, pos: Vector3, size: Vector3, color: Color, tex: Texture2D = null, tex_scale: float = 0.25) -> void:
	var body := StaticBody3D.new()
	body.name = object_name
	body.position = pos
	var mesh := BoxMesh.new()
	mesh.size = size
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	if tex != null:
		material.albedo_texture = tex
		material.uv1_triplanar = true
		material.uv1_world_triplanar = true
		material.uv1_scale = Vector3(tex_scale, tex_scale, tex_scale)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	visual.material_override = material
	body.add_child(visual)
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	add_child(body)

func _build_menu() -> void:
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-220, -260)
	panel.size = Vector2(440, 520)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.08, 0.96)
	style.border_color = Color(0.15, 0.72, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	menu_layer.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)

	var title := Label.new()
	title.text = "LOW POLY  //  ARENA"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color(0.35, 0.9, 0.88))
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "FPS MULTIJOUEUR"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.72, 0.8, 0.86))
	column.add_child(subtitle)

	var name_title := Label.new()
	name_title.text = "Ton pseudo"
	column.add_child(name_title)

	name_input = LineEdit.new()
	name_input.text = "Joueur"
	name_input.max_length = 16
	column.add_child(name_input)

	var host_button := _make_button("CRÉER UNE PARTIE")
	host_button.pressed.connect(_host_game)
	column.add_child(host_button)

	var address_title := Label.new()
	address_title.text = "Adresse de l'hôte ou URL WebSocket"
	column.add_child(address_title)

	address_input = LineEdit.new()
	address_input.text = "127.0.0.1"
	address_input.placeholder_text = "IP, IP:port ou wss://serveur.onrender.com"
	column.add_child(address_input)

	var join_button := _make_button("REJOINDRE")
	join_button.pressed.connect(_join_game)
	column.add_child(join_button)

	var help := Label.new()
	help.text = "ZQSD : bouger   |   Souris : viser\nClic gauche : tirer   |   R : recharger\nEspace : sauter   |   Shift : courir\nTab : tableau des scores   |   Échap : souris"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_color_override("font_color", Color(0.68, 0.75, 0.82))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(help)

	status_label = Label.new()
	status_label.text = "En attente d'une partie"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	column.add_child(status_label)

func _make_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 46)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 16)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.38, 0.42)
	normal.set_corner_radius_all(7)
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.10, 0.53, 0.55)
	button.add_theme_stylebox_override("hover", hover)
	return button

func _style_label(label: Label, font_size: int, color: Color) -> void:
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))

func _set_mouse_ignore(node: Node) -> void:
	if node is Control:
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_set_mouse_ignore(child)

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	add_child(hud_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Sans ça, ce Control plein écran avale tous les clics et mouvements de souris.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)

	damage_overlay = ColorRect.new()
	damage_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	damage_overlay.color = Color(0.9, 0.05, 0.05, 0.0)
	root.add_child(damage_overlay)

	crosshair = Control.new()
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	root.add_child(crosshair)
	for r in [Rect2(-13, -1.5, 8, 3), Rect2(5, -1.5, 8, 3), Rect2(-1.5, -13, 3, 8), Rect2(-1.5, 5, 3, 8)]:
		var bar := ColorRect.new()
		bar.position = r.position
		bar.size = r.size
		bar.color = Color(1, 1, 1, 0.9)
		crosshair.add_child(bar)

	health_label = Label.new()
	health_label.position = Vector2(24, -76)
	health_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_style_label(health_label, 22, Color(0.4, 0.95, 0.72))
	root.add_child(health_label)

	ammo_label = Label.new()
	ammo_label.position = Vector2(-210, -78)
	ammo_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_style_label(ammo_label, 24, Color.WHITE)
	root.add_child(ammo_label)

	info_label = Label.new()
	info_label.position = Vector2(20, 20)
	_style_label(info_label, 15, Color(0.9, 0.93, 1))
	root.add_child(info_label)

	# Haut de l'écran : score des équipes et chrono
	var top_box := VBoxContainer.new()
	top_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_box.offset_top = 12.0
	root.add_child(top_box)
	var score_row := HBoxContainer.new()
	score_row.alignment = BoxContainer.ALIGNMENT_CENTER
	score_row.add_theme_constant_override("separation", 22)
	top_box.add_child(score_row)
	team_labels = []
	for t in range(2):
		var team_label := Label.new()
		team_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		team_label.custom_minimum_size = Vector2(190, 0)
		_style_label(team_label, 28, TEAM_COLORS[t])
		team_labels.append(team_label)
	score_row.add_child(team_labels[0])
	score_row.add_child(team_labels[1])
	timer_label = Label.new()
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(timer_label, 22, Color.WHITE)
	top_box.add_child(timer_label)

	center_label = Label.new()
	center_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	center_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center_label.offset_top = -190.0
	center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(center_label, 38, Color.WHITE)
	root.add_child(center_label)

	dead_label = Label.new()
	dead_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	dead_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dead_label.offset_top = 130.0
	dead_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_label(dead_label, 26, Color(1.0, 0.45, 0.4))
	dead_label.visible = false
	root.add_child(dead_label)

	feed_box = VBoxContainer.new()
	feed_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	feed_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	feed_box.offset_left = -20.0
	feed_box.offset_right = -20.0
	feed_box.offset_top = 20.0
	root.add_child(feed_box)

	scoreboard_panel = PanelContainer.new()
	scoreboard_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	scoreboard_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	scoreboard_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var board_style := StyleBoxFlat.new()
	board_style.bg_color = Color(0.03, 0.05, 0.08, 0.88)
	board_style.border_color = Color(0.15, 0.72, 0.72)
	board_style.set_border_width_all(2)
	board_style.set_corner_radius_all(12)
	board_style.set_content_margin_all(20)
	scoreboard_panel.add_theme_stylebox_override("panel", board_style)
	scoreboard_content = HBoxContainer.new()
	scoreboard_content.add_theme_constant_override("separation", 36)
	scoreboard_panel.add_child(scoreboard_content)
	scoreboard_panel.visible = false
	root.add_child(scoreboard_panel)

	_set_mouse_ignore(root)
	hud_layer.visible = false

# ---------------------------------------------------------------- Connexion

func _local_name() -> String:
	return name_input.text.strip_edges() if name_input != null else ""

func _host_game() -> void:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, MAX_PLAYERS)
	if error != OK:
		status_label.text = "Erreur création serveur : %s" % error
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_match_state()
	_server_add_player(1, _local_name())
	_start_game()
	status_label.text = "Partie créée sur le port %d" % PORT

func _join_game() -> void:
	var address := address_input.text.strip_edges()
	if address.is_empty():
		status_label.text = "Entre une adresse ou une URL."
		return

	if address.begins_with("ws://") or address.begins_with("wss://"):
		var websocket_peer := WebSocketMultiplayerPeer.new()
		var websocket_error := websocket_peer.create_client(address)
		if websocket_error != OK:
			status_label.text = "Impossible de se connecter : %s" % websocket_error
			return
		multiplayer.multiplayer_peer = websocket_peer
		_connect_join_signals()
		status_label.text = "Connexion au serveur WebSocket..."
		return

	var ip := address
	var port := PORT
	if address.contains(":"):
		var parts := address.rsplit(":", true, 1)
		ip = parts[0]
		if parts[1].is_valid_int():
			port = parts[1].to_int()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(ip, port)
	if error != OK:
		status_label.text = "Impossible de se connecter : %s" % error
		return
	multiplayer.multiplayer_peer = peer
	_connect_join_signals()
	status_label.text = "Connexion à %s..." % ip

func _connect_join_signals() -> void:
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func _on_connected_to_server() -> void:
	status_label.text = "Connecté au serveur !"
	_reset_match_state()
	_start_game()
	rpc_id(1, "register_player", _local_name())

func _on_connection_failed() -> void:
	status_label.text = "Connexion échouée. Vérifie l'adresse, le port ou le réseau."

func _on_server_disconnected() -> void:
	_return_to_menu("Connexion au serveur perdue.")

func _on_peer_disconnected(peer_id: int) -> void:
	if multiplayer.is_server():
		roster.erase(peer_id)
		last_shot_time.erase(peer_id)
		ready_peers.erase(peer_id)
		rpc("remove_player", peer_id)
		_broadcast_roster()
		_server_check_round()
	else:
		_remove_player_local(peer_id)

func _return_to_menu(message: String) -> void:
	for id in players.keys():
		if is_instance_valid(players[id]):
			players[id].queue_free()
	players.clear()
	roster.clear()
	ready_peers.clear()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	game_started = false
	_reset_match_state()
	_show_menu()
	status_label.text = message

func _reset_match_state() -> void:
	phase = Phase.WARMUP
	phase_time_left = -1.0
	team_scores = [0, 0]
	round_number = 0
	last_result = -1
	last_health = 100

# ------------------------------------------------------- Joueurs (serveur)

func _team_counts() -> Array:
	var counts := [0, 0]
	for id in roster:
		counts[int(roster[id]["team"])] += 1
	return counts

func _sanitize_name(raw: String, id: int) -> String:
	var cleaned := raw.strip_edges().replace("\n", " ").left(16)
	return cleaned if cleaned != "" else "Joueur %d" % id

func _server_add_player(id: int, raw_name: String) -> void:
	if not multiplayer.is_server() or roster.has(id):
		return
	var counts := _team_counts()
	var team := 0 if counts[0] <= counts[1] else 1
	roster[id] = {"name": _sanitize_name(raw_name, id), "team": team, "kills": 0, "deaths": 0, "alive": true}
	# Le nouveau joueur reçoit d'abord les joueurs déjà présents.
	for existing in players.keys():
		var info := _spawn_for(int(existing))
		if id != 1:
			rpc_id(id, "spawn_player", int(existing), int(roster[existing]["team"]), info["pos"], info["yaw"])
	var spawn := _spawn_for(id)
	rpc("spawn_player", id, team, spawn["pos"], spawn["yaw"])
	_broadcast_roster()
	if id != 1:
		rpc_id(id, "sync_game_state", phase, phase_time_left, team_scores, round_number, last_result)
	# Arrivée en pleine manche : le joueur attend la manche suivante.
	if phase == Phase.LIVE:
		_server_mark_dead(id)
	_server_check_round()

func is_peer_ready(id: int) -> bool:
	return ready_peers.has(id)

# Un client se déclare prêt une fois son propre joueur créé : à partir de là
# le serveur peut lui envoyer les positions des autres joueurs.
@rpc("any_peer", "call_remote", "reliable")
func client_ready() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id != 0 and not ready_peers.has(id):
		ready_peers.append(id)

@rpc("any_peer", "call_remote", "reliable")
func register_player(raw_name: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		return
	_server_add_player(id, raw_name)

func _spawn_for(id: int) -> Dictionary:
	# Équipe 0 à l'ouest (regarde vers l'est), équipe 1 à l'est.
	var team := int(roster[id]["team"]) if roster.has(id) else 0
	var members: Array = []
	for other in roster:
		if int(roster[other]["team"]) == team:
			members.append(int(other))
	members.sort()
	var index := maxi(0, members.find(id))
	var z := (float(index) - (members.size() - 1) / 2.0) * 4.0
	if team == 0:
		return {"pos": Vector3(-17.5, 0.15, z), "yaw": -PI / 2.0}
	return {"pos": Vector3(17.5, 0.15, z), "yaw": PI / 2.0}

func _broadcast_roster() -> void:
	rpc("sync_roster", roster)

@rpc("authority", "call_local", "reliable")
func sync_roster(data: Dictionary) -> void:
	roster = data
	_apply_roster_to_players()
	_refresh_info()

func _apply_roster_to_players() -> void:
	for id in players:
		if roster.has(id) and is_instance_valid(players[id]):
			players[id].set_display_name(String(roster[id]["name"]))

@rpc("authority", "call_local", "reliable")
func remove_player(peer_id: int) -> void:
	_remove_player_local(peer_id)

func _remove_player_local(peer_id: int) -> void:
	if players.has(peer_id):
		if is_instance_valid(players[peer_id]):
			players[peer_id].queue_free()
		players.erase(peer_id)
	_refresh_info()

@rpc("authority", "call_local", "reliable")
func spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float) -> void:
	_spawn_player(peer_id, team, pos, yaw)

func _spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float) -> void:
	if players.has(peer_id):
		return
	var player := PLAYER_SCENE.instantiate()
	player.name = "Player_%d" % peer_id
	player.set_multiplayer_authority(peer_id)
	player.team = team
	player.position = pos
	player.rotation.y = yaw
	add_child(player)
	players[peer_id] = player
	player.health_changed.connect(_on_health_changed.bind(peer_id))
	player.ammo_changed.connect(_on_ammo_changed.bind(peer_id))
	player.hit_confirmed.connect(_on_hit_confirmed)
	if peer_id == multiplayer.get_unique_id():
		if not multiplayer.is_server():
			rpc_id(1, "client_ready")
		health_label.text = "VIE  %d" % player.health
		ammo_label.text = "%02d  /  %02d" % [player.ammo, player.reserve_ammo]
		player.set_input_enabled(true)
	else:
		player.set_input_enabled(false)
	_apply_roster_to_players()
	_apply_phase_to_local_player()
	_refresh_info()

func _start_game() -> void:
	game_started = true
	menu_layer.visible = false
	hud_layer.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if players.has(multiplayer.get_unique_id()):
		players[multiplayer.get_unique_id()].set_input_enabled(true)

func _show_menu() -> void:
	menu_layer.visible = true
	hud_layer.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ------------------------------------------- Dégâts et validation (serveur)

func server_process_hit(attacker_id: int, target_id: int, hit_point: Vector3) -> void:
	if not multiplayer.is_server():
		return
	if phase != Phase.WARMUP and phase != Phase.LIVE:
		return
	if attacker_id == target_id or not players.has(attacker_id) or not players.has(target_id):
		return
	if not roster.has(attacker_id) or not roster.has(target_id):
		return
	var attacker: Node = players[attacker_id]
	var target: Node = players[target_id]
	if not is_instance_valid(attacker) or not is_instance_valid(target):
		return
	if attacker.health <= 0 or target.health <= 0:
		return
	# Pas de tir ami.
	if int(roster[attacker_id]["team"]) == int(roster[target_id]["team"]):
		return
	# Cadence maximale.
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(last_shot_time.get(attacker_id, -10.0)) < attacker.FIRE_DELAY * 0.7:
		return
	last_shot_time[attacker_id] = now
	# Le point d'impact annoncé doit être proche de la cible et à portée.
	var eye: Vector3 = attacker.global_position + Vector3(0.0, attacker.EYE_HEIGHT, 0.0)
	var target_center: Vector3 = target.global_position + Vector3(0.0, 0.9, 0.0)
	if hit_point.distance_to(target_center) > 2.5 or eye.distance_to(hit_point) > 155.0:
		return
	# Ligne de vue : aucun décor entre le tireur et le point d'impact.
	var query := PhysicsRayQueryParameters3D.create(eye, hit_point)
	query.collision_mask = attacker.LAYER_WORLD
	var blocker: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not blocker.is_empty():
		var blocked_at: Vector3 = blocker["position"]
		if blocked_at.distance_to(eye) > 0.5 and blocked_at.distance_to(hit_point) > 0.5:
			return
	_server_apply_damage(attacker_id, target_id)

func _server_apply_damage(attacker_id: int, target_id: int) -> void:
	var target: Node = players[target_id]
	target.health = maxi(0, target.health - DAMAGE)
	target.rpc("receive_health", target.health, attacker_id)
	if target.health > 0:
		return
	roster[target_id]["alive"] = false
	roster[target_id]["deaths"] = int(roster[target_id]["deaths"]) + 1
	roster[attacker_id]["kills"] = int(roster[attacker_id]["kills"]) + 1
	target.rpc("receive_death", attacker_id)
	rpc("announce_kill", attacker_id, target_id)
	_broadcast_roster()
	if phase == Phase.WARMUP:
		get_tree().create_timer(WARMUP_RESPAWN_DELAY).timeout.connect(_server_warmup_respawn.bind(target_id))
	_server_check_round()

func _server_warmup_respawn(id: int) -> void:
	if phase == Phase.WARMUP and roster.has(id) and not bool(roster[id]["alive"]):
		_server_respawn_player(id)
		_broadcast_roster()

func _server_respawn_player(id: int) -> void:
	if not players.has(id) or not roster.has(id):
		return
	var spawn := _spawn_for(id)
	roster[id]["alive"] = true
	players[id].rpc("receive_respawn", MAX_HEALTH, spawn["pos"], spawn["yaw"])

func _server_mark_dead(id: int) -> void:
	if not players.has(id) or not roster.has(id):
		return
	roster[id]["alive"] = false
	var node: Node = players[id]
	node.health = 0
	node.rpc("receive_health", 0, 0)
	node.rpc("receive_death", 0)
	_broadcast_roster()

@rpc("authority", "call_local", "reliable")
func announce_kill(killer_id: int, victim_id: int) -> void:
	if not roster.has(killer_id) or not roster.has(victim_id):
		return
	var line := Label.new()
	line.text = "%s  ►  %s" % [roster[killer_id]["name"], roster[victim_id]["name"]]
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_style_label(line, 17, TEAM_COLORS[int(roster[killer_id]["team"])])
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed_box.add_child(line)
	while feed_box.get_child_count() > 5:
		var oldest := feed_box.get_child(0)
		feed_box.remove_child(oldest)
		oldest.queue_free()
	var tween := line.create_tween()
	tween.tween_interval(5.0)
	tween.tween_property(line, "modulate:a", 0.0, 0.6)
	tween.tween_callback(line.queue_free)

# ------------------------------------------------- Manches (serveur)

func _process(delta: float) -> void:
	if not game_started or not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		_server_update(delta)
	elif phase_time_left > 0.0:
		phase_time_left = maxf(0.0, phase_time_left - delta)
	if not _is_dedicated_server() and is_instance_valid(hud_layer):
		_update_hud(delta)

func _server_update(delta: float) -> void:
	match phase:
		Phase.WARMUP:
			var counts := _team_counts()
			if counts[0] > 0 and counts[1] > 0:
				if phase_time_left < 0.0:
					phase_time_left = WARMUP_START_DELAY
					_broadcast_state()
				else:
					phase_time_left -= delta
					if phase_time_left <= 0.0:
						_server_start_match()
			elif phase_time_left >= 0.0:
				phase_time_left = -1.0
				_broadcast_state()
		Phase.FREEZE:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_set_phase(Phase.LIVE, ROUND_TIME)
		Phase.LIVE:
			phase_time_left -= delta
			_server_check_round()
		Phase.ROUND_END:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_start_round()
		Phase.MATCH_END:
			phase_time_left -= delta
			if phase_time_left <= 0.0:
				_server_enter_warmup()
	state_sync_timer += delta
	if state_sync_timer >= 1.0:
		state_sync_timer = 0.0
		_broadcast_state()

func _server_set_phase(new_phase: int, duration: float) -> void:
	phase = new_phase
	phase_time_left = duration
	_phase_changed_local()
	_broadcast_state()

func _broadcast_state() -> void:
	rpc("sync_game_state", phase, phase_time_left, team_scores, round_number, last_result)

@rpc("authority", "call_remote", "reliable")
func sync_game_state(new_phase: int, time_left: float, scores: Array, round_no: int, result: int) -> void:
	var changed := new_phase != phase
	phase = new_phase
	phase_time_left = time_left
	team_scores = scores
	round_number = round_no
	last_result = result
	if changed:
		_phase_changed_local()

func _phase_changed_local() -> void:
	_apply_phase_to_local_player()
	_refresh_info()

func _apply_phase_to_local_player() -> void:
	var id := multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0
	if players.has(id) and is_instance_valid(players[id]):
		players[id].frozen = phase == Phase.FREEZE
		players[id].fire_allowed = phase == Phase.WARMUP or phase == Phase.LIVE

func _server_start_match() -> void:
	team_scores = [0, 0]
	round_number = 0
	for id in roster:
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
	_server_start_round()

func _server_start_round() -> void:
	round_number += 1
	last_result = -1
	for id in roster.keys():
		_server_respawn_player(int(id))
	_broadcast_roster()
	_server_set_phase(Phase.FREEZE, FREEZE_TIME)

func _server_enter_warmup() -> void:
	team_scores = [0, 0]
	round_number = 0
	last_result = -1
	for id in roster.keys():
		_server_respawn_player(int(id))
	_broadcast_roster()
	_server_set_phase(Phase.WARMUP, -1.0)

func _server_check_round() -> void:
	if not multiplayer.is_server():
		return
	if phase != Phase.LIVE and phase != Phase.FREEZE and phase != Phase.ROUND_END and phase != Phase.MATCH_END:
		return
	var total := [0, 0]
	var alive := [0, 0]
	for id in roster:
		var t := int(roster[id]["team"])
		total[t] += 1
		if bool(roster[id]["alive"]):
			alive[t] += 1
	# Une équipe est vide : retour à l'échauffement.
	if total[0] == 0 or total[1] == 0:
		_server_enter_warmup()
		return
	if phase != Phase.LIVE:
		return
	if alive[0] == 0 or alive[1] == 0 or phase_time_left <= 0.0:
		var winner := 2
		if alive[0] > alive[1]:
			winner = 0
		elif alive[1] > alive[0]:
			winner = 1
		_server_end_round(winner)

func _server_end_round(winner: int) -> void:
	last_result = winner
	if winner < 2:
		team_scores[winner] = int(team_scores[winner]) + 1
		if int(team_scores[winner]) >= ROUNDS_TO_WIN:
			_server_set_phase(Phase.MATCH_END, MATCH_END_TIME)
			return
	_server_set_phase(Phase.ROUND_END, ROUND_END_TIME)

# ------------------------------------------------------------------ HUD

func _team_text(team: int) -> String:
	return TEAM_NAMES[team] if team >= 0 and team < 2 else ""

func _update_hud(delta: float) -> void:
	team_labels[0].text = "%s   %d" % [TEAM_NAMES[0], int(team_scores[0])]
	team_labels[1].text = "%d   %s" % [int(team_scores[1]), TEAM_NAMES[1]]
	var seconds := int(ceil(phase_time_left))
	var message := ""
	var message_color := Color.WHITE
	timer_label.text = ""
	match phase:
		Phase.WARMUP:
			timer_label.text = "ÉCHAUFFEMENT"
			if phase_time_left >= 0.0:
				message = "La partie commence dans %d" % seconds
			else:
				message = "En attente d'adversaires…"
		Phase.FREEZE:
			timer_label.text = "MANCHE %d" % round_number
			message = "Prépare-toi… %d" % seconds
		Phase.LIVE:
			timer_label.text = "%d:%02d" % [seconds / 60, seconds % 60]
		Phase.ROUND_END:
			timer_label.text = "MANCHE %d" % round_number
			if last_result < 2:
				message = "Manche remportée par %s" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
			else:
				message = "Égalité"
		Phase.MATCH_END:
			if last_result >= 0 and last_result < 2:
				message = "VICTOIRE %s !" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
	center_label.text = message
	center_label.add_theme_color_override("font_color", message_color)

	var local_id := multiplayer.get_unique_id()
	var is_dead: bool = players.has(local_id) and is_instance_valid(players[local_id]) and players[local_id].health <= 0
	dead_label.visible = is_dead and (phase == Phase.LIVE or phase == Phase.FREEZE)
	dead_label.text = "ÉLIMINÉ — prochaine manche bientôt"

	var show_board := Input.is_key_pressed(KEY_TAB) or phase == Phase.MATCH_END
	scoreboard_refresh -= delta
	if show_board != scoreboard_panel.visible or (show_board and scoreboard_refresh <= 0.0):
		scoreboard_panel.visible = show_board
		scoreboard_refresh = 0.5
		if show_board:
			_rebuild_scoreboard()

func _rebuild_scoreboard() -> void:
	for child in scoreboard_content.get_children():
		scoreboard_content.remove_child(child)
		child.queue_free()
	var local_id := multiplayer.get_unique_id()
	for t in range(2):
		var column := VBoxContainer.new()
		column.custom_minimum_size = Vector2(300, 0)
		var header := Label.new()
		header.text = "%s   —   %d" % [TEAM_NAMES[t], int(team_scores[t])]
		_style_label(header, 24, TEAM_COLORS[t])
		column.add_child(header)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.add_theme_constant_override("h_separation", 22)
		for title in ["Joueur", "K", "D"]:
			var head := Label.new()
			head.text = title
			head.add_theme_color_override("font_color", Color(0.6, 0.7, 0.78))
			if title == "Joueur":
				head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(head)
		var ids: Array = []
		for id in roster:
			if int(roster[id]["team"]) == t:
				ids.append(int(id))
		ids.sort_custom(func(a, b): return int(roster[a]["kills"]) > int(roster[b]["kills"]))
		for id in ids:
			var info: Dictionary = roster[id]
			var color := Color.WHITE
			if not bool(info["alive"]):
				color = Color(0.55, 0.58, 0.62)
			elif id == local_id:
				color = Color(1.0, 0.95, 0.5)
			for value in [String(info["name"]), str(int(info["kills"])), str(int(info["deaths"]))]:
				var cell := Label.new()
				cell.text = value
				cell.add_theme_color_override("font_color", color)
				if value == String(info["name"]):
					cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				grid.add_child(cell)
		column.add_child(grid)
		scoreboard_content.add_child(column)
	_set_mouse_ignore(scoreboard_content)

func _refresh_info() -> void:
	if is_instance_valid(info_label):
		info_label.text = "JOUEURS %d/%d     TAB : scores" % [roster.size(), MAX_PLAYERS]

func _on_health_changed(value: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		health_label.text = "VIE  %d" % value
		if value < last_health:
			damage_overlay.color.a = 0.35
			create_tween().tween_property(damage_overlay, "color:a", 0.0, 0.45)
		last_health = value

func _on_hit_confirmed() -> void:
	crosshair.modulate = Color(1.0, 0.25, 0.25)
	crosshair.scale = Vector2(1.6, 1.6)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(crosshair, "modulate", Color.WHITE, 0.18)
	tween.tween_property(crosshair, "scale", Vector2.ONE, 0.18)

func _on_ammo_changed(current: int, reserve: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		ammo_label.text = "%02d  /  %02d" % [current, reserve]

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and game_started:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
