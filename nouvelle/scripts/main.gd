extends Node3D

const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")
const WeaponDB = preload("res://scripts/weapons.gd")
const MapDB = preload("res://scripts/maps.gd")
const ScopeOverlay = preload("res://scripts/scope_overlay.gd")
const AssetsLib = preload("res://scripts/assets.gd")
const SfxScript = preload("res://scripts/sfx.gd")
const SaveData = preload("res://scripts/save_data.gd")
const QUALITY_NAMES := ["Bas", "Moyen", "Élevé"]
const FPS_LIMITS := [30, 60, 120, 144, 0]
const FPS_LIMIT_NAMES := ["30", "60", "120", "144", "Illimité"]
const PORT := 2456
const MAX_PLAYERS := 10
const MAX_HEALTH := 100
const ROUNDS_TO_WIN := 5
const ROUND_TIME := 120.0
const FREEZE_TIME := 4.0
const START_FREEZE_OTHER := 3.0
const ROUND_END_TIME := 5.0
const MATCH_END_TIME := 10.0
const WARMUP_START_DELAY := 5.0
const WARMUP_RESPAWN_DELAY := 2.0
const RESPAWN_DELAY := 3.0
const TDM_KILL_LIMIT := 30
const TDM_TIME := 600.0
const GG_TIME := 900.0
const TEAM_NAMES := ["BLEU", "ORANGE"]
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.55, 0.15)]
const MODE_NAMES := ["Élimination", "Match à mort", "Course aux armes"]
const MODE_DESCS := [
	"Par équipes, sans réapparition. Premier à 5 manches gagnées.",
	"Par équipes, réapparition libre. Première équipe à 30 éliminations.",
	"Chaque élimination te donne une nouvelle arme. Le premier à finir les 5 armes gagne."
]

enum Phase { WARMUP, FREEZE, LIVE, ROUND_END, MATCH_END }
enum Mode { ELIMINATION, TDM, GUNGAME }

var players: Dictionary = {}
# peer_id -> { name, team, kills, deaths, alive, weapon, accent, hat, level }
var roster: Dictionary = {}
var game_started := false
var phase: int = Phase.WARMUP
var phase_time_left := -1.0
var team_scores: Array = [0, 0]
var round_number := 0
var last_result := -1
var match_winner_id := -1
var mode: int = Mode.ELIMINATION
var map_id := 0
var map_root: Node3D
var tex_cache: Dictionary = {}
var state_sync_timer := 0.0
var scoreboard_refresh := 0.0
var last_shot_time: Dictionary = {}
var last_shot_seq: Dictionary = {}
var seq_hits_used: Dictionary = {}
var ready_peers: Array = []
var sfx: Node
var settings: Dictionary = {}
var profile: Dictionary = {}
var stats: Dictionary = {}
var sun_light: DirectionalLight3D
var pause_layer: CanvasLayer
var settings_layer: CanvasLayer
var pause_open := false
var settings_open := false
var fps_label: Label
var stats_label: Label
var ping_ms := -1
var ping_timer := 0.0
var last_tick_second := -1
var last_message_color := Color.WHITE

var menu_layer: CanvasLayer
var hud_layer: CanvasLayer
var status_label: Label
var address_input: LineEdit
var name_input: LineEdit
var map_select: OptionButton
var mode_select: OptionButton
var map_desc_label: Label
var mode_desc_label: Label
var weapon_select: OptionButton
var weapon_desc_label: Label
var accent_select: OptionButton
var hat_select: OptionButton
var hat_files: Array = [""]   # "" = aucun couvre-chef, puis les noms de fichiers de assets/hats
var health_label: Label
var ammo_label: Label
var weapon_label: Label
var level_label: Label
var info_label: Label
var crosshair: Control
var scope_overlay: Control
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
	var saved := SaveData.load_all()
	settings = saved["settings"]
	profile = saved["profile"]
	stats = saved["stats"]
	if _is_dedicated_server():
		_load_map(0)
		_start_render_server()
		return
	sfx = SfxScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	_build_menu()
	_build_hud()
	_build_settings()
	_build_pause()
	_restore_profile()
	_apply_settings()
	_show_menu()

func _is_dedicated_server() -> bool:
	if OS.get_environment("RENDER").strip_edges().to_lower() == "true":
		return true
	for argument in OS.get_cmdline_args():
		if argument == "--server" or argument == "--render-server":
			return true
	return false

func _get_server_port() -> int:
	var port_text := OS.get_environment("PORT").strip_edges()
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--port="):
			port_text = argument.trim_prefix("--port=")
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

func _load_map(id: int) -> void:
	map_id = clampi(id, 0, MapDB.MAPS.size() - 1)
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	map_root = Node3D.new()
	map_root.name = "Map"
	add_child(map_root)
	var m: Dictionary = MapDB.MAPS[map_id]

	var env := WorldEnvironment.new()
	var environment := Environment.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = m["sky_top"]
	sky_material.sky_horizon_color = m["sky_horizon"]
	sky_material.ground_horizon_color = m["sky_horizon"]
	sky_material.ground_bottom_color = m["ground"]
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = m["ambient"]
	environment.ambient_light_energy = m["ambient_energy"]
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	map_root.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = m["sun_rot"]
	sun.light_energy = m["sun_energy"]
	sun.shadow_enabled = int(settings.get("quality", 2)) > 0
	sun_light = sun
	map_root.add_child(sun)

	var size: Vector2 = m["size"]
	var wall_h: float = m["wall_h"]
	var floor_tex := _get_texture("floor")
	var wall_tex := _get_texture("wall")
	var cover_tex := _get_texture("cover")
	_make_box("ArenaFloor", Vector3(0, -0.5, 0), Vector3(size.x, 1, size.y), m["floor"], floor_tex, 0.25)
	var wall_color: Color = m["wall"]
	_make_box("NorthWall", Vector3(0, wall_h / 2.0, -size.y / 2.0), Vector3(size.x, wall_h, 1), wall_color, wall_tex, 0.25)
	_make_box("SouthWall", Vector3(0, wall_h / 2.0, size.y / 2.0), Vector3(size.x, wall_h, 1), wall_color, wall_tex, 0.25)
	_make_box("EastWall", Vector3(size.x / 2.0, wall_h / 2.0, 0), Vector3(1, wall_h, size.y), wall_color, wall_tex, 0.25)
	_make_box("WestWall", Vector3(-size.x / 2.0, wall_h / 2.0, 0), Vector3(1, wall_h, size.y), wall_color, wall_tex, 0.25)

	var covers: Array = m["covers"]
	for i in range(covers.size()):
		var color: Color = m["cover_a"] if i % 2 == 0 else m["cover_b"]
		_make_box("Cover_%02d" % i, covers[i][0], covers[i][1], color, cover_tex, 0.5)
	var pillars: Array = m["pillars"]
	for i in range(pillars.size()):
		_make_box("Pillar_%d" % i, pillars[i][0], pillars[i][1], wall_color.lightened(0.15), wall_tex, 0.5)
	var platforms: Array = m["platforms"]
	for i in range(platforms.size()):
		_make_box("Platform_%d" % i, platforms[i][0], platforms[i][1], wall_color.darkened(0.1), wall_tex, 0.25)
	var ramps: Array = m["ramps"]
	for i in range(ramps.size()):
		_make_ramp("Ramp_%d" % i, ramps[i][0], ramps[i][1], float(ramps[i][2]), wall_color.darkened(0.05), wall_tex)
	var lights: Array = m["lights"]
	for pos in lights:
		var lamp := OmniLight3D.new()
		lamp.position = pos
		lamp.light_color = Color(1.0, 0.78, 0.5)
		lamp.light_energy = 2.2
		lamp.omni_range = 18.0
		lamp.shadow_enabled = false
		map_root.add_child(lamp)
		# petit luminaire visible
		var fixture := MeshInstance3D.new()
		var fixture_mesh := BoxMesh.new()
		fixture_mesh.size = Vector3(1.2, 0.15, 0.4)
		fixture.mesh = fixture_mesh
		var fixture_mat := StandardMaterial3D.new()
		fixture_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fixture_mat.albedo_color = Color(1.0, 0.9, 0.7)
		fixture.material_override = fixture_mat
		fixture.position = pos + Vector3(0, 0.4, 0)
		map_root.add_child(fixture)

func _get_texture(kind: String) -> ImageTexture:
	if not tex_cache.has(kind):
		tex_cache[kind] = _make_texture(kind)
	return tex_cache[kind]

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

func _make_box(object_name: String, pos: Vector3, size: Vector3, color: Color, tex: Texture2D = null, tex_scale: float = 0.25, orientation: Basis = Basis.IDENTITY) -> void:
	var body := StaticBody3D.new()
	body.name = object_name
	body.transform = Transform3D(orientation, pos)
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
	map_root.add_child(body)

func _make_ramp(object_name: String, bottom: Vector3, top: Vector3, width: float, color: Color, tex: Texture2D) -> void:
	# Rampe : une dalle inclinée dont la face supérieure relie `bottom` à `top`.
	var thickness := 0.4
	var along := top - bottom
	var length := along.length()
	var forward := along.normalized()
	var side := Vector3(-forward.z, 0.0, forward.x).normalized()
	var normal := side.cross(forward).normalized()
	var orientation := Basis(forward, normal, forward.cross(normal))
	var center := (bottom + top) * 0.5 - normal * (thickness / 2.0)
	_make_box(object_name, center, Vector3(length, thickness, width), color, tex, 0.25, orientation)

func _build_menu() -> void:
	menu_layer = CanvasLayer.new()
	add_child(menu_layer)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.05, 1.0)
	menu_layer.add_child(backdrop)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.08, 0.96)
	style.border_color = Color(0.15, 0.72, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 22
	style.content_margin_bottom = 22
	panel.add_theme_stylebox_override("panel", style)
	menu_layer.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	column.custom_minimum_size = Vector2(480, 0)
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

	var tabs := TabContainer.new()
	column.add_child(tabs)

	# ----- Onglet JOUER
	var play_tab := VBoxContainer.new()
	play_tab.name = "JOUER"
	play_tab.add_theme_constant_override("separation", 8)
	tabs.add_child(play_tab)

	play_tab.add_child(_small_title("Ton pseudo"))
	name_input = LineEdit.new()
	name_input.text = "Joueur"
	name_input.max_length = 16
	play_tab.add_child(name_input)

	play_tab.add_child(_small_title("Carte (créateur de la partie)"))
	map_select = OptionButton.new()
	for m in MapDB.MAPS:
		map_select.add_item(m["name"])
	play_tab.add_child(map_select)
	map_desc_label = _hint_label(MapDB.MAPS[0]["desc"])
	play_tab.add_child(map_desc_label)
	map_select.item_selected.connect(func(i: int): map_desc_label.text = MapDB.MAPS[i]["desc"])

	play_tab.add_child(_small_title("Mode de jeu (créateur de la partie)"))
	mode_select = OptionButton.new()
	for n in MODE_NAMES:
		mode_select.add_item(n)
	play_tab.add_child(mode_select)
	mode_desc_label = _hint_label(MODE_DESCS[0])
	play_tab.add_child(mode_desc_label)
	mode_select.item_selected.connect(func(i: int): mode_desc_label.text = MODE_DESCS[i])

	var host_button := _make_button("CRÉER UNE PARTIE")
	host_button.pressed.connect(_host_game)
	play_tab.add_child(host_button)

	play_tab.add_child(_small_title("Adresse IP ou URL du serveur (pour rejoindre)"))
	address_input = LineEdit.new()
	address_input.text = "127.0.0.1"
	address_input.placeholder_text = "IP:port ou wss://ton-service.onrender.com"
	play_tab.add_child(address_input)
	var join_button := _make_button("REJOINDRE")
	join_button.pressed.connect(_join_game)
	play_tab.add_child(join_button)
	var settings_button := _make_button("PARAMÈTRES")
	settings_button.pressed.connect(_open_settings)
	play_tab.add_child(settings_button)

	# ----- Onglet PERSONNALISATION
	var custom_tab := VBoxContainer.new()
	custom_tab.name = "PERSONNALISATION"
	custom_tab.add_theme_constant_override("separation", 8)
	tabs.add_child(custom_tab)

	custom_tab.add_child(_small_title("Arme principale"))
	weapon_select = OptionButton.new()
	for id in WeaponDB.PRIMARY_IDS:
		weapon_select.add_item(WeaponDB.DATA[id]["name"])
	custom_tab.add_child(weapon_select)
	weapon_desc_label = _hint_label(_weapon_stats_text(0))
	custom_tab.add_child(weapon_desc_label)
	weapon_select.item_selected.connect(func(i: int): weapon_desc_label.text = _weapon_stats_text(WeaponDB.PRIMARY_IDS[i]))

	custom_tab.add_child(_small_title("Couleur d'arme et de casque"))
	accent_select = OptionButton.new()
	for n in WeaponDB.ACCENT_NAMES:
		accent_select.add_item(n)
	custom_tab.add_child(accent_select)

	custom_tab.add_child(_small_title("Couvre-chef (modèles 3D du dossier assets/hats et mods)"))
	hat_select = OptionButton.new()
	hat_select.add_item("Aucun")
	hat_files = [""]
	for file_name in AssetsLib.list_models("hats"):
		hat_files.append(file_name)
		hat_select.add_item(WeaponDB.hat_label(file_name))
	custom_tab.add_child(hat_select)

	custom_tab.add_child(_hint_label("Pris en compte à la prochaine connexion. Le pistolet reste toujours disponible (touche 2). En Course aux armes, l'arme dépend de ton niveau."))

	# ----- Onglet PROFIL
	var profile_tab := VBoxContainer.new()
	profile_tab.name = "PROFIL"
	profile_tab.add_theme_constant_override("separation", 10)
	tabs.add_child(profile_tab)
	stats_label = Label.new()
	stats_label.add_theme_font_size_override("font_size", 16)
	profile_tab.add_child(stats_label)
	profile_tab.add_child(_hint_label("Statistiques enregistrées sur cet ordinateur (parties avec manches ou limite de score uniquement, pas l'échauffement)."))
	var reset_button := _make_button("RÉINITIALISER LES STATISTIQUES")
	reset_button.pressed.connect(func():
		stats = SaveData.DEFAULT_STATS.duplicate()
		_save_all()
		_refresh_stats())
	profile_tab.add_child(reset_button)
	tabs.tab_changed.connect(func(_i: int): _refresh_stats())

	var help := Label.new()
	help.text = "ZQSD : bouger  |  Souris : viser  |  Clic gauche : tirer (maintenir si automatique)\nClic droit : lunette  |  R : recharger  |  1 / 2 / molette : changer d'arme\nEspace : sauter  |  Shift : courir  |  Tab : scores  |  Échap : pause"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.add_theme_font_size_override("font_size", 12)
	help.add_theme_color_override("font_color", Color(0.68, 0.75, 0.82))
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(help)

	status_label = Label.new()
	status_label.text = "En attente d'une partie"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	column.add_child(status_label)

func _small_title(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label

func _hint_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(440, 0)
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.62, 0.72, 0.8))
	return label

func _weapon_stats_text(id: int) -> String:
	var w: Dictionary = WeaponDB.DATA[id]
	var dmg := "%d" % int(w["damage"])
	if int(w["pellets"]) > 1:
		dmg += " x%d" % int(w["pellets"])
	return "%s\nDégâts %s  |  %.1f tirs/s  |  Chargeur %d" % [w["desc"], dmg, 1.0 / float(w["delay"]), int(w["mag"])]

func _custom_weapon() -> int:
	return WeaponDB.PRIMARY_IDS[weapon_select.selected] if weapon_select != null and weapon_select.selected >= 0 else 0

func _custom_accent() -> int:
	return maxi(0, accent_select.selected) if accent_select != null else 0

func _custom_hat() -> String:
	if hat_select == null or hat_select.selected < 0 or hat_select.selected >= hat_files.size():
		return ""
	return String(hat_files[hat_select.selected])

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
	button.pressed.connect(func(): sfx.play("click", -6.0))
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

	weapon_label = Label.new()
	weapon_label.position = Vector2(-310, -108)
	weapon_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_style_label(weapon_label, 16, Color(0.8, 0.9, 0.95))
	root.add_child(weapon_label)

	level_label = Label.new()
	level_label.position = Vector2(24, -108)
	level_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_style_label(level_label, 16, Color(1.0, 0.9, 0.5))
	root.add_child(level_label)

	fps_label = Label.new()
	fps_label.position = Vector2(20, 72)
	_style_label(fps_label, 14, Color(0.7, 0.95, 0.7))
	fps_label.visible = false
	root.add_child(fps_label)

	scope_overlay = ScopeOverlay.new()
	scope_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scope_overlay.visible = false
	root.add_child(scope_overlay)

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


# ---------------------------------------------------- Profil, paramètres, sauvegarde

func _restore_profile() -> void:
	name_input.text = String(profile["name"])
	address_input.text = String(profile["ip"])
	weapon_select.select(clampi(int(profile["weapon"]), 0, weapon_select.item_count - 1))
	accent_select.select(clampi(int(profile["accent"]), 0, accent_select.item_count - 1))
	hat_select.select(maxi(0, hat_files.find(String(profile["hat"]))))
	map_select.select(clampi(int(profile["map"]), 0, map_select.item_count - 1))
	mode_select.select(clampi(int(profile["mode"]), 0, mode_select.item_count - 1))
	map_desc_label.text = MapDB.MAPS[map_select.selected]["desc"]
	mode_desc_label.text = MODE_DESCS[mode_select.selected]
	weapon_desc_label.text = _weapon_stats_text(WeaponDB.PRIMARY_IDS[weapon_select.selected])
	_refresh_stats()

func _save_profile() -> void:
	profile = {
		"name": _local_name(), "ip": address_input.text.strip_edges(),
		"weapon": maxi(0, weapon_select.selected), "accent": _custom_accent(), "hat": _custom_hat(),
		"map": maxi(0, map_select.selected), "mode": maxi(0, mode_select.selected)
	}
	_save_all()

func _save_all() -> void:
	SaveData.save_all({"settings": settings, "profile": profile, "stats": stats})

func _refresh_stats() -> void:
	if not is_instance_valid(stats_label):
		return
	var kills := int(stats["kills"])
	var deaths := int(stats["deaths"])
	var minutes := int(float(stats["play_time"]) / 60.0)
	stats_label.text = "Éliminations : %d\nMorts : %d\nRatio K/D : %.2f\nParties jouées : %d\nVictoires : %d\nTemps de jeu : %d h %02d min" % [
		kills, deaths, float(kills) / maxf(1.0, float(deaths)), int(stats["matches"]), int(stats["wins"]), minutes / 60, minutes % 60]

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_instance_valid(address_input):
		_save_profile()

func _apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(float(settings["master"]), 0.0001)))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if bool(settings["fullscreen"]) else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(settings["vsync"]) else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(FPS_LIMITS[clampi(int(settings["max_fps"]), 0, FPS_LIMITS.size() - 1)])
	var quality := clampi(int(settings["quality"]), 0, 2)
	var viewport := get_viewport()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = [0.7, 0.85, 1.0][quality]
	viewport.msaa_3d = Viewport.MSAA_2X if quality == 2 else Viewport.MSAA_DISABLED
	if is_instance_valid(sun_light):
		sun_light.shadow_enabled = quality > 0
	if is_instance_valid(fps_label):
		fps_label.visible = bool(settings["show_fps"])
	_apply_settings_to_local_player()

func _apply_settings_to_local_player() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var id := multiplayer.get_unique_id()
	if players.has(id) and is_instance_valid(players[id]):
		var player = players[id]
		player.mouse_sensitivity = player.MOUSE_SENSITIVITY * float(settings["sensitivity"])
		player.base_fov = float(settings["fov"])

func _add_slider(parent: Control, caption: String, key: String, min_v: float, max_v: float, step: float, suffix: String, scale: float = 1.0) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = float(settings[key])
	slider.custom_minimum_size = Vector2(230, 0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(80, 0)
	value_label.text = "%s%s" % [str(snappedf(float(settings[key]) * scale, 0.01)), suffix]
	row.add_child(value_label)
	slider.value_changed.connect(func(v: float):
		settings[key] = v
		value_label.text = "%s%s" % [str(snappedf(v * scale, 0.01)), suffix]
		_apply_settings())
	slider.drag_ended.connect(func(_changed: bool): sfx.play("shot_pistol", -8.0))
	parent.add_child(row)

func _add_check(parent: Control, caption: String, key: String) -> void:
	var check := CheckButton.new()
	check.text = caption
	check.button_pressed = bool(settings[key])
	check.focus_mode = Control.FOCUS_NONE
	check.toggled.connect(func(pressed: bool):
		settings[key] = pressed
		_apply_settings())
	parent.add_child(check)

func _add_option(parent: Control, caption: String, key: String, items: Array) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = caption
	label.custom_minimum_size = Vector2(190, 0)
	row.add_child(label)
	var option := OptionButton.new()
	for item in items:
		option.add_item(String(item))
	option.select(clampi(int(settings[key]), 0, items.size() - 1))
	option.custom_minimum_size = Vector2(230, 0)
	option.item_selected.connect(func(i: int):
		settings[key] = i
		_apply_settings())
	row.add_child(option)
	parent.add_child(row)

func _modal_panel(layer: CanvasLayer) -> VBoxContainer:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.6)
	layer.add_child(dim)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.08, 0.98)
	style.border_color = Color(0.15, 0.72, 0.72)
	style.set_border_width_all(2)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.custom_minimum_size = Vector2(500, 0)
	panel.add_child(column)
	return column

func _build_settings() -> void:
	settings_layer = CanvasLayer.new()
	settings_layer.layer = 20
	settings_layer.visible = false
	add_child(settings_layer)
	var column := _modal_panel(settings_layer)
	var title := Label.new()
	title.text = "PARAMÈTRES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.35, 0.9, 0.88))
	column.add_child(title)
	_add_slider(column, "Volume général", "master", 0.0, 1.0, 0.05, " %", 100.0)
	_add_slider(column, "Sensibilité souris", "sensitivity", 0.3, 3.0, 0.05, " x")
	_add_slider(column, "Champ de vision", "fov", 70.0, 110.0, 1.0, "°")
	_add_option(column, "Qualité graphique", "quality", QUALITY_NAMES)
	_add_option(column, "Limite d'images/s", "max_fps", FPS_LIMIT_NAMES)
	_add_check(column, "Plein écran (F11)", "fullscreen")
	_add_check(column, "Synchronisation verticale", "vsync")
	_add_check(column, "Afficher FPS et ping", "show_fps")
	var back := _make_button("RETOUR")
	back.pressed.connect(_close_settings)
	column.add_child(back)

func _build_pause() -> void:
	pause_layer = CanvasLayer.new()
	pause_layer.layer = 10
	pause_layer.visible = false
	add_child(pause_layer)
	var column := _modal_panel(pause_layer)
	column.custom_minimum_size = Vector2(340, 0)
	var title := Label.new()
	title.text = "PAUSE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.35, 0.9, 0.88))
	column.add_child(title)
	column.add_child(_hint_label("La partie continue pendant la pause."))
	var resume := _make_button("REPRENDRE")
	resume.pressed.connect(func(): _set_pause(false))
	column.add_child(resume)
	var options := _make_button("PARAMÈTRES")
	options.pressed.connect(_open_settings)
	column.add_child(options)
	var to_menu := _make_button("RETOUR AU MENU")
	to_menu.pressed.connect(func():
		_set_pause(false)
		_return_to_menu("Partie quittée."))
	column.add_child(to_menu)
	var quit_button := _make_button("QUITTER LE JEU")
	quit_button.pressed.connect(func():
		_save_profile()
		get_tree().quit())
	column.add_child(quit_button)

func _set_pause(open: bool) -> void:
	pause_open = open
	pause_layer.visible = open
	_refresh_mouse_and_block()

func _open_settings() -> void:
	settings_open = true
	settings_layer.visible = true
	_refresh_mouse_and_block()

func _close_settings() -> void:
	settings_open = false
	settings_layer.visible = false
	_save_all()
	_refresh_mouse_and_block()

func _refresh_mouse_and_block() -> void:
	if game_started:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if (pause_open or settings_open) else Input.MOUSE_MODE_CAPTURED
	_update_ui_block()

func _update_ui_block() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	var id := multiplayer.get_unique_id()
	if players.has(id) and is_instance_valid(players[id]):
		players[id].ui_blocking = pause_open or settings_open

# ---------------------------------------------------------------- Ping

@rpc("any_peer", "call_remote", "unreliable")
func ping_request(sent_ms: int) -> void:
	if multiplayer.is_server():
		rpc_id(multiplayer.get_remote_sender_id(), "ping_reply", sent_ms)

@rpc("authority", "call_remote", "unreliable")
func ping_reply(sent_ms: int) -> void:
	ping_ms = int(Time.get_ticks_msec() - sent_ms)

func _local_name() -> String:
	return name_input.text.strip_edges() if name_input != null else ""

func _host_game() -> void:
	_save_profile()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, MAX_PLAYERS)
	if error != OK:
		status_label.text = "Erreur création serveur : %s" % error
		return
	multiplayer.multiplayer_peer = peer
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	_reset_match_state()
	mode = maxi(0, mode_select.selected) if mode_select != null else 0
	_load_map(maxi(0, map_select.selected) if map_select != null else 0)
	_server_add_player(1, _local_name(), _custom_weapon(), _custom_accent(), _custom_hat())
	_start_game()
	status_label.text = "Partie créée sur le port %d" % PORT

func _join_game() -> void:
	_save_profile()
	var address := address_input.text.strip_edges()
	if address.is_empty():
		status_label.text = "Entre une adresse IP ou une URL WebSocket."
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
	rpc_id(1, "register_player", _local_name(), _custom_weapon(), _custom_accent(), _custom_hat())

func _on_connection_failed() -> void:
	status_label.text = "Connexion échouée. Vérifie l'adresse, le port ou le réseau."

func _on_server_disconnected() -> void:
	_return_to_menu("Connexion au serveur perdue.")

func _on_peer_disconnected(peer_id: int) -> void:
	if multiplayer.is_server():
		roster.erase(peer_id)
		last_shot_time.erase(peer_id)
		last_shot_seq.erase(peer_id)
		seq_hits_used.erase(peer_id)
		ready_peers.erase(peer_id)
		rpc("remove_player", peer_id)
		_broadcast_roster()
		_server_check_round()
	else:
		_remove_player_local(peer_id)

func _return_to_menu(message: String) -> void:
	pause_open = false
	pause_layer.visible = false
	settings_open = false
	settings_layer.visible = false
	_save_all()
	_refresh_stats()
	for id in players.keys():
		if is_instance_valid(players[id]):
			players[id].queue_free()
	players.clear()
	roster.clear()
	ready_peers.clear()
	if is_instance_valid(map_root):
		remove_child(map_root)
		map_root.queue_free()
	scope_overlay.visible = false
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
	match_winner_id = -1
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

func _server_add_player(id: int, raw_name: String, weapon: int, accent: int, hat: String) -> void:
	if not multiplayer.is_server() or roster.has(id):
		return
	var counts := _team_counts()
	var team := 0 if counts[0] <= counts[1] else 1
	roster[id] = {
		"name": _sanitize_name(raw_name, id), "team": team, "kills": 0, "deaths": 0, "alive": true,
		"weapon": weapon if WeaponDB.PRIMARY_IDS.has(weapon) else 0,
		"accent": clampi(accent, 0, WeaponDB.ACCENTS.size() - 1),
		"hat": _sanitize_hat(hat),
		"level": 0
	}
	if id != 1:
		# Le nouveau joueur apprend d'abord la carte et le mode, puis les joueurs présents.
		rpc_id(id, "sync_match_config", map_id, mode)
		for existing in players.keys():
			var info := _spawn_for(int(existing))
			rpc_id(id, "spawn_player", int(existing), int(roster[existing]["team"]), info["pos"], info["yaw"], _primary_for(int(existing)))
	var spawn := _spawn_for(id)
	rpc("spawn_player", id, team, spawn["pos"], spawn["yaw"], _primary_for(id))
	_broadcast_roster()
	if id != 1:
		rpc_id(id, "sync_game_state", phase, phase_time_left, team_scores, round_number, last_result, match_winner_id)
	# Arrivée en pleine manche d'élimination : le joueur attend la manche suivante.
	if phase == Phase.LIVE and mode == Mode.ELIMINATION:
		_server_mark_dead(id)
	_server_check_round()

# Nom de fichier de chapeau : lettres minuscules, chiffres et _ uniquement (pas de chemin).
func _sanitize_hat(raw: String) -> String:
	var regex := RegEx.new()
	regex.compile("^[a-z0-9_]{1,32}$")
	return raw if regex.search(raw) != null else ""

func _primary_for(id: int) -> int:
	if not roster.has(id):
		return 0
	if mode == Mode.GUNGAME:
		var order: Array = WeaponDB.GUN_GAME_ORDER
		return int(order[mini(int(roster[id]["level"]), order.size() - 1)])
	return int(roster[id]["weapon"])

@rpc("authority", "call_remote", "reliable")
func sync_match_config(new_map: int, new_mode: int) -> void:
	mode = new_mode
	_load_map(new_map)
	_refresh_info()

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
func register_player(raw_name: String, weapon: int, accent: int, hat: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if id == 0:
		return
	_server_add_player(id, raw_name, weapon, accent, hat)

func _spawn_for(id: int) -> Dictionary:
	var team := int(roster[id]["team"]) if roster.has(id) else 0
	var members: Array = []
	for other in roster:
		if int(roster[other]["team"]) == team:
			members.append(int(other))
	members.sort()
	return MapDB.spawn(map_id, team, maxi(0, members.find(id)), members.size())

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
			players[id].apply_customization(int(roster[id]["accent"]), String(roster[id]["hat"]))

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
func spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float, primary: int) -> void:
	_spawn_player(peer_id, team, pos, yaw, primary)

func _spawn_player(peer_id: int, team: int, pos: Vector3, yaw: float, primary: int) -> void:
	if players.has(peer_id):
		return
	var player := PLAYER_SCENE.instantiate()
	player.name = "Player_%d" % peer_id
	player.set_multiplayer_authority(peer_id)
	player.team = team
	player.primary = primary
	player.position = pos
	player.rotation.y = yaw
	add_child(player)
	players[peer_id] = player
	player.health_changed.connect(_on_health_changed.bind(peer_id))
	player.ammo_changed.connect(_on_ammo_changed.bind(peer_id))
	player.hit_confirmed.connect(_on_hit_confirmed)
	player.weapon_changed.connect(_on_weapon_changed.bind(peer_id))
	player.zoom_changed.connect(_on_zoom_changed.bind(peer_id))
	if peer_id == multiplayer.get_unique_id():
		if not multiplayer.is_server():
			rpc_id(1, "client_ready")
		health_label.text = "VIE  %d" % player.health
		ammo_label.text = "%02d  /  %02d" % [player.ammo, player.reserve_ammo]
		weapon_label.text = String(player.wd()["name"])
		player.set_input_enabled(true)
		_apply_settings_to_local_player()
		_update_ui_block()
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

func server_process_hit(attacker_id: int, target_id: int, hit_point: Vector3, weapon_id: int, hits: int, seq: int) -> void:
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
	# L'arme annoncée doit être celle que le joueur peut réellement avoir.
	if weapon_id < 0 or weapon_id >= WeaponDB.DATA.size():
		return
	if weapon_id != _primary_for(attacker_id) and weapon_id != WeaponDB.PISTOL:
		return
	var weapon: Dictionary = WeaponDB.DATA[weapon_id]
	hits = clampi(hits, 1, int(weapon["pellets"]))
	# Cadence maximale (un même tir peut toucher plusieurs cibles, dans la limite des plombs).
	var now := Time.get_ticks_msec() / 1000.0
	if int(last_shot_seq.get(attacker_id, -1)) != seq:
		if now - float(last_shot_time.get(attacker_id, -10.0)) < float(weapon["delay"]) * 0.7:
			return
		last_shot_time[attacker_id] = now
		last_shot_seq[attacker_id] = seq
		seq_hits_used[attacker_id] = 0
	if int(seq_hits_used.get(attacker_id, 0)) + hits > int(weapon["pellets"]):
		return
	# Le point d'impact annoncé doit être proche de la cible et à portée.
	var eye: Vector3 = attacker.global_position + Vector3(0.0, attacker.current_eye_height(), 0.0)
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
	seq_hits_used[attacker_id] = int(seq_hits_used.get(attacker_id, 0)) + hits
	# Zone touchée : calculée par le serveur (tête x2, torse x1, jambes x0,75).
	var zone := _server_hit_zone(attacker, target, eye, hit_point)
	var amount := int(round(float(weapon["damage"]) * hits * float(WeaponDB.ZONE_MULT[zone])))
	_server_apply_damage(attacker_id, target_id, amount, weapon_id, zone)

func _server_hit_zone(attacker: Node, target: Node, eye: Vector3, hit_point: Vector3) -> int:
	# 1) Le serveur retire lui-même un rayon vers la cible : s'il touche une de ses boîtes de zone, elle fait foi.
	var direction := (hit_point - eye).normalized()
	var query := PhysicsRayQueryParameters3D.create(eye, hit_point + direction * 1.5)
	query.collision_mask = attacker.LAYER_HITBOX
	query.exclude = attacker.hitbox_rids()
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty() and result["collider"].has_meta("player") and result["collider"].get_meta("player") == target:
		return int(result["collider"].get_meta("zone"))
	# 2) Sinon (retard réseau), on prend la zone la plus proche du point annoncé, s'il reste proche de la cible.
	return target.zone_near(hit_point)

func _server_apply_damage(attacker_id: int, target_id: int, amount: int, weapon_id: int, zone: int) -> void:
	var target: Node = players[target_id]
	target.health = maxi(0, target.health - amount)
	target.rpc("receive_health", target.health, attacker_id)
	if target.health > 0:
		return
	var attacker_team := int(roster[attacker_id]["team"])
	roster[target_id]["alive"] = false
	roster[target_id]["deaths"] = int(roster[target_id]["deaths"]) + 1
	roster[attacker_id]["kills"] = int(roster[attacker_id]["kills"]) + 1
	target.rpc("receive_death", attacker_id)
	rpc("announce_kill", attacker_id, target_id, weapon_id, zone == WeaponDB.ZONE_HEAD)
	var match_over := false
	if phase == Phase.LIVE:
		if mode == Mode.TDM:
			team_scores[attacker_team] = int(team_scores[attacker_team]) + 1
		elif mode == Mode.GUNGAME:
			team_scores[attacker_team] = int(team_scores[attacker_team]) + 1
			roster[attacker_id]["level"] = int(roster[attacker_id]["level"]) + 1
			if int(roster[attacker_id]["level"]) >= WeaponDB.GUN_GAME_ORDER.size():
				match_over = true
			elif players.has(attacker_id):
				players[attacker_id].rpc("receive_loadout", _primary_for(attacker_id))
	_broadcast_roster()
	if match_over:
		_server_end_match(attacker_team, attacker_id)
		return
	if phase == Phase.WARMUP:
		_server_schedule_respawn(target_id, WARMUP_RESPAWN_DELAY)
	elif phase == Phase.LIVE and mode != Mode.ELIMINATION:
		_server_schedule_respawn(target_id, RESPAWN_DELAY)
	_server_check_round()

func _server_schedule_respawn(id: int, delay: float) -> void:
	get_tree().create_timer(delay).timeout.connect(_server_delayed_respawn.bind(id))

func _server_delayed_respawn(id: int) -> void:
	if not roster.has(id) or bool(roster[id]["alive"]):
		return
	var allowed := phase == Phase.WARMUP or (phase == Phase.LIVE and mode != Mode.ELIMINATION)
	if allowed:
		_server_respawn_player(id)
		_broadcast_roster()

func _server_respawn_player(id: int) -> void:
	if not players.has(id) or not roster.has(id):
		return
	var spawn := _spawn_for(id)
	roster[id]["alive"] = true
	players[id].rpc("receive_respawn", MAX_HEALTH, spawn["pos"], spawn["yaw"], _primary_for(id))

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
func announce_kill(killer_id: int, victim_id: int, weapon_id: int, headshot: bool) -> void:
	if not roster.has(killer_id) or not roster.has(victim_id):
		return
	if phase == Phase.LIVE:
		if killer_id == multiplayer.get_unique_id():
			stats["kills"] = int(stats["kills"]) + 1
		if victim_id == multiplayer.get_unique_id():
			stats["deaths"] = int(stats["deaths"]) + 1
	var weapon_name := String(WeaponDB.DATA[weapon_id]["name"]) if weapon_id >= 0 and weapon_id < WeaponDB.DATA.size() else "?"
	var line := Label.new()
	line.text = "%s  [%s]  ►%s  %s" % [roster[killer_id]["name"], weapon_name, " ★" if headshot else "", roster[victim_id]["name"]]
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
	if not _is_dedicated_server():
		stats["play_time"] = float(stats["play_time"]) + delta
	if not multiplayer.is_server() and not _is_dedicated_server():
		ping_timer -= delta
		if ping_timer <= 0.0:
			ping_timer = 2.0
			rpc_id(1, "ping_request", Time.get_ticks_msec())
	elif ping_ms != 0:
		ping_ms = 0
	if multiplayer.is_server():
		_server_update(delta)
	elif phase_time_left > 0.0:
		phase_time_left = maxf(0.0, phase_time_left - delta)
	if not _is_dedicated_server():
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
				_server_set_phase(Phase.LIVE, _live_duration())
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
	rpc("sync_game_state", phase, phase_time_left, team_scores, round_number, last_result, match_winner_id)

@rpc("authority", "call_remote", "reliable")
func sync_game_state(new_phase: int, time_left: float, scores: Array, round_no: int, result: int, winner_id: int) -> void:
	var changed := new_phase != phase
	phase = new_phase
	phase_time_left = time_left
	team_scores = scores
	round_number = round_no
	last_result = result
	match_winner_id = winner_id
	if changed:
		_phase_changed_local()

func _phase_changed_local() -> void:
	_apply_phase_to_local_player()
	_refresh_info()
	var local_id := multiplayer.get_unique_id()
	if phase == Phase.LIVE and sfx != null:
		sfx.play("go", -4.0)
	elif phase == Phase.MATCH_END and roster.has(local_id):
		var my_team := int(roster[local_id]["team"])
		var won := (mode == Mode.GUNGAME and match_winner_id == local_id) or (mode != Mode.GUNGAME and last_result == my_team)
		if last_result >= 0 and last_result < 2:
			sfx.play("win" if won else "lose", -3.0)
		stats["matches"] = int(stats["matches"]) + 1
		if won:
			stats["wins"] = int(stats["wins"]) + 1
		_save_all()
		_refresh_stats()

func _apply_phase_to_local_player() -> void:
	var id := multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 0
	if players.has(id) and is_instance_valid(players[id]):
		players[id].frozen = phase == Phase.FREEZE
		players[id].fire_allowed = phase == Phase.WARMUP or phase == Phase.LIVE

func _server_start_match() -> void:
	team_scores = [0, 0]
	round_number = 0
	match_winner_id = -1
	for id in roster:
		roster[id]["kills"] = 0
		roster[id]["deaths"] = 0
		roster[id]["level"] = 0
	_server_start_round()

func _live_duration() -> float:
	match mode:
		Mode.TDM:
			return TDM_TIME
		Mode.GUNGAME:
			return GG_TIME
	return ROUND_TIME

func _server_end_match(winner_team: int, winner_id: int) -> void:
	last_result = winner_team
	match_winner_id = winner_id
	_server_set_phase(Phase.MATCH_END, MATCH_END_TIME)

func _server_start_round() -> void:
	round_number += 1
	last_result = -1
	for id in roster.keys():
		_server_respawn_player(int(id))
	_broadcast_roster()
	_server_set_phase(Phase.FREEZE, FREEZE_TIME if mode == Mode.ELIMINATION else START_FREEZE_OTHER)

func _server_enter_warmup() -> void:
	team_scores = [0, 0]
	round_number = 0
	last_result = -1
	match_winner_id = -1
	for id in roster.keys():
		roster[id]["level"] = 0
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
	if mode == Mode.TDM:
		if int(team_scores[0]) >= TDM_KILL_LIMIT or int(team_scores[1]) >= TDM_KILL_LIMIT or phase_time_left <= 0.0:
			var tdm_winner := 2
			if int(team_scores[0]) > int(team_scores[1]):
				tdm_winner = 0
			elif int(team_scores[1]) > int(team_scores[0]):
				tdm_winner = 1
			_server_end_match(tdm_winner, -1)
		return
	if mode == Mode.GUNGAME:
		if phase_time_left <= 0.0:
			var best_id := -1
			for id in roster:
				if best_id == -1 or int(roster[id]["level"]) > int(roster[best_id]["level"]) \
						or (int(roster[id]["level"]) == int(roster[best_id]["level"]) and int(roster[id]["kills"]) > int(roster[best_id]["kills"])):
					best_id = int(id)
			_server_end_match(int(roster[best_id]["team"]) if best_id != -1 else 2, best_id)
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
	var elimination := mode == Mode.ELIMINATION
	timer_label.text = ""
	match phase:
		Phase.WARMUP:
			timer_label.text = "ÉCHAUFFEMENT"
			if phase_time_left >= 0.0:
				message = "La partie commence dans %d" % seconds
			else:
				message = "En attente d'adversaires…"
		Phase.FREEZE:
			timer_label.text = "MANCHE %d" % round_number if elimination else "PRÉPAREZ-VOUS"
			message = "Prépare-toi… %d" % seconds
		Phase.LIVE:
			timer_label.text = "%d:%02d" % [seconds / 60, seconds % 60]
			if mode == Mode.TDM:
				timer_label.text += "   •   Objectif %d" % TDM_KILL_LIMIT
		Phase.ROUND_END:
			timer_label.text = "MANCHE %d" % round_number
			if last_result >= 0 and last_result < 2:
				message = "Manche remportée par %s" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
			else:
				message = "Égalité"
		Phase.MATCH_END:
			if mode == Mode.GUNGAME and roster.has(match_winner_id):
				message = "%s GAGNE !" % String(roster[match_winner_id]["name"])
				message_color = TEAM_COLORS[int(roster[match_winner_id]["team"])]
			elif last_result >= 0 and last_result < 2:
				message = "VICTOIRE %s !" % _team_text(last_result)
				message_color = TEAM_COLORS[last_result]
			else:
				message = "ÉGALITÉ"
	center_label.text = message
	if message_color != last_message_color:
		last_message_color = message_color
		center_label.add_theme_color_override("font_color", message_color)

	var count_second := seconds if (phase == Phase.FREEZE or (phase == Phase.WARMUP and phase_time_left >= 0.0)) else -1
	if count_second != last_tick_second:
		last_tick_second = count_second
		if count_second >= 1 and count_second <= 3:
			sfx.play("tick", -6.0)
	if fps_label.visible:
		fps_label.text = "%d FPS" % Engine.get_frames_per_second() + ("" if ping_ms < 0 else "   |   Ping %d ms" % ping_ms)

	var local_id := multiplayer.get_unique_id()
	var is_dead: bool = players.has(local_id) and is_instance_valid(players[local_id]) and players[local_id].health <= 0
	dead_label.visible = is_dead and (phase == Phase.LIVE or phase == Phase.FREEZE)
	dead_label.text = "ÉLIMINÉ — prochaine manche bientôt" if elimination else "Réapparition…"

	if mode == Mode.GUNGAME and roster.has(local_id):
		var total: int = WeaponDB.GUN_GAME_ORDER.size()
		level_label.text = "NIVEAU %d / %d" % [mini(int(roster[local_id]["level"]) + 1, total), total]
	else:
		level_label.text = ""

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
		info_label.text = "JOUEURS %d/%d     TAB : scores\n%s  •  %s" % [roster.size(), MAX_PLAYERS, String(MapDB.MAPS[map_id]["name"]), MODE_NAMES[mode]]

func _on_health_changed(value: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		health_label.text = "VIE  %d" % value
		if value < last_health:
			sfx.play("die" if value <= 0 else "hurt", -2.0)
			damage_overlay.color.a = 0.35
			create_tween().tween_property(damage_overlay, "color:a", 0.0, 0.45)
		last_health = value

func _on_weapon_changed(id: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id() and is_instance_valid(weapon_label):
		weapon_label.text = String(WeaponDB.DATA[id]["name"])

func _on_zoom_changed(active: bool, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		scope_overlay.visible = active
		crosshair.visible = not active

func _on_hit_confirmed(zone: int) -> void:
	var head := zone == WeaponDB.ZONE_HEAD
	sfx.play("hit", -2.0 if head else -4.0, 1.6 if head else 1.0)
	crosshair.modulate = Color(1.0, 0.85, 0.15) if head else Color(1.0, 0.25, 0.25)
	crosshair.scale = Vector2(2.1, 2.1) if head else Vector2(1.6, 1.6)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(crosshair, "modulate", Color.WHITE, 0.18)
	tween.tween_property(crosshair, "scale", Vector2.ONE, 0.18)

func _on_ammo_changed(current: int, reserve: int, peer_id: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		ammo_label.text = "%02d  /  %02d" % [current, reserve]

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		settings["fullscreen"] = not bool(settings["fullscreen"])
		_apply_settings()
		_save_all()
		return
	if event.is_action_pressed("ui_cancel"):
		if settings_open:
			_close_settings()
		elif game_started:
			_set_pause(not pause_open)

