extends CharacterBody3D

signal health_changed(value: int)
signal ammo_changed(current: int, reserve: int)
signal player_killed(killer_id: int, victim_id: int)
signal hit_confirmed

const WALK_SPEED := 7.0
const SPRINT_SPEED := 10.5
const JUMP_VELOCITY := 5.2
const MOUSE_SENSITIVITY := 0.0022
const MAX_HEALTH := 100
const MAGAZINE_SIZE := 30
const MAX_RESERVE := 120
const DAMAGE := 25
const FIRE_DELAY := 0.13
const RELOAD_TIME := 1.45
const WEAPON_BASE_POS := Vector3(0.26, -0.26, -0.45)
const MAG_BASE_POS := Vector3(0.0, -0.07, -0.06)
const EYE_HEIGHT := 1.58
const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const TEAM_COLORS := [Color(0.25, 0.55, 1.0), Color(1.0, 0.55, 0.15)]

static var _flash_tex: Texture2D
static var _hole_tex: Texture2D

var input_enabled := false
var health := MAX_HEALTH
var ammo := MAGAZINE_SIZE
var reserve_ammo := MAX_RESERVE
var fire_cooldown := 0.0
var shot_pending := false
var reload_timer := 0.0
var is_reloading := false
var pitch := 0.0
var remote_target_position := Vector3.ZERO
var remote_target_yaw := 0.0
var remote_target_pitch := 0.0
var team := 0
var display_name := ""
var frozen := false
var fire_allowed := true
var sync_tick := 0
var born_time := 0.0
var last_accepted_pos := Vector3.ZERO
var last_accepted_time := 0.0
var last_force_time := 0.0
var body_mesh: MeshInstance3D
var camera: Camera3D
var weapon_root: Node3D
var weapon_flash: Node3D
var muzzle: Marker3D
var muzzle_light: OmniLight3D
var mag_node: Node3D
var flash_timer := 0.0
var bob_time := 0.0
var bob_amount := 0.0
var sprint_blend := 0.0
var recoil := 0.0
var camera_kick := 0.0
var land_kick := 0.0
var was_on_floor := true
var sway := Vector2.ZERO
var sway_target := Vector2.ZERO
var label_3d: Label3D

func _ready() -> void:
	collision_layer = LAYER_PLAYER
	collision_mask = LAYER_WORLD | LAYER_PLAYER
	_build_player()
	remote_target_position = global_position
	last_accepted_pos = global_position
	last_accepted_time = Time.get_ticks_msec() / 1000.0
	born_time = last_accepted_time
	health_changed.emit(health)
	ammo_changed.emit(ammo, reserve_ammo)
	if is_multiplayer_authority():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _build_player() -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.8
	var collision := CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.9
	add_child(collision)

	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.42
	capsule_mesh.height = 1.8
	body_mesh = MeshInstance3D.new()
	body_mesh.mesh = capsule_mesh
	body_mesh.position.y = 0.9
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = team_color()
	body_material.roughness = 0.85
	body_mesh.material_override = body_material
	body_mesh.visible = not is_multiplayer_authority()
	add_child(body_mesh)

	label_3d = Label3D.new()
	label_3d.position.y = 2.05
	label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label_3d.text = display_name if display_name != "" else "P%d" % get_multiplayer_authority()
	label_3d.modulate = team_color().lightened(0.35)
	label_3d.visible = not is_multiplayer_authority()
	label_3d.font_size = 48
	add_child(label_3d)

	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.position = Vector3(0, 1.58, 0)
	camera.current = false
	camera.fov = 85
	camera.near = 0.02
	add_child(camera)

	_build_weapon()

	# La caméra doit être activée après son entrée dans l'arbre de scène.
	if is_multiplayer_authority():
		call_deferred("_activate_local_camera")

func _activate_local_camera() -> void:
	if not is_instance_valid(camera) or not is_multiplayer_authority():
		return
	camera.make_current()

func team_color() -> Color:
	return TEAM_COLORS[clampi(team, 0, TEAM_COLORS.size() - 1)]

func set_display_name(value: String) -> void:
	display_name = value
	if is_instance_valid(label_3d):
		label_3d.text = value

func _build_weapon() -> void:
	weapon_root = Node3D.new()
	weapon_root.position = WEAPON_BASE_POS
	camera.add_child(weapon_root)

	var metal := Color(0.17, 0.19, 0.22)
	var dark := Color(0.09, 0.10, 0.12)
	var black := Color(0.04, 0.045, 0.05)
	var polymer := Color(0.22, 0.21, 0.19)
	var accent := Color(0.10, 0.62, 0.66)
	var glove := Color(0.12, 0.13, 0.15)
	var sleeve := Color(0.16, 0.30, 0.33)

	# Arme (low poly, assemblée à partir de boîtes)
	_weapon_part(Vector3(0, 0, 0), Vector3(0.085, 0.10, 0.34), metal)
	_weapon_part(Vector3(0, 0.062, 0.02), Vector3(0.06, 0.03, 0.30), dark)
	_weapon_part(Vector3(0, 0.025, -0.30), Vector3(0.07, 0.07, 0.28), polymer)
	_weapon_part(Vector3(0, 0.03, -0.50), Vector3(0.028, 0.028, 0.16), black)
	_weapon_part(Vector3(0, 0.03, -0.60), Vector3(0.05, 0.05, 0.05), black)
	_weapon_part(Vector3(0, 0.095, 0.08), Vector3(0.03, 0.04, 0.05), black)
	_weapon_part(Vector3(0, 0.09, -0.34), Vector3(0.012, 0.05, 0.012), black)
	_weapon_part(Vector3(0, -0.01, 0.30), Vector3(0.06, 0.12, 0.22), polymer)
	_weapon_part(Vector3(0, -0.13, 0.10), Vector3(0.05, 0.15, 0.07), dark)
	_weapon_part(Vector3(0.0445, 0.0, 0.0), Vector3(0.004, 0.025, 0.30), accent)
	_weapon_part(Vector3(-0.0445, 0.0, 0.0), Vector3(0.004, 0.025, 0.30), accent)

	# Chargeur (animé pendant le rechargement)
	mag_node = Node3D.new()
	mag_node.position = MAG_BASE_POS
	weapon_root.add_child(mag_node)
	_weapon_part(Vector3(0, -0.07, 0), Vector3(0.048, 0.17, 0.07), black, mag_node)
	_weapon_part(Vector3(0, -0.16, 0), Vector3(0.052, 0.02, 0.075), accent, mag_node)

	# Mains gantées et manches
	_weapon_part(Vector3(0.0, -0.115, 0.115), Vector3(0.075, 0.09, 0.085), glove)
	_weapon_limb(Vector3(0.0, -0.14, 0.14), Vector3(0.10, -0.32, 0.40), 0.08, sleeve)
	_weapon_part(Vector3(0.0, -0.045, -0.30), Vector3(0.085, 0.075, 0.12), glove)
	_weapon_part(Vector3(0.05, 0.0, -0.30), Vector3(0.025, 0.04, 0.07), glove)
	_weapon_limb(Vector3(-0.01, -0.07, -0.27), Vector3(-0.17, -0.26, 0.12), 0.08, sleeve)

	# Bouche du canon : point d'origine des effets de tir
	muzzle = Marker3D.new()
	muzzle.position = Vector3(0, 0.03, -0.66)
	weapon_root.add_child(muzzle)

	muzzle_light = OmniLight3D.new()
	muzzle_light.light_color = Color(1.0, 0.7, 0.3)
	muzzle_light.light_energy = 3.0
	muzzle_light.omni_range = 5.0
	muzzle_light.shadow_enabled = false
	muzzle_light.visible = false
	muzzle.add_child(muzzle_light)

	weapon_flash = Node3D.new()
	weapon_flash.position = muzzle.position
	weapon_flash.visible = false
	weapon_root.add_child(weapon_flash)
	var flash_material := StandardMaterial3D.new()
	flash_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	flash_material.albedo_texture = _flash_texture()
	for i in range(2):
		var quad := QuadMesh.new()
		quad.size = Vector2(0.30, 0.30) if i == 0 else Vector2(0.45, 0.14)
		var flash_instance := MeshInstance3D.new()
		flash_instance.mesh = quad
		flash_instance.material_override = flash_material
		flash_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if i == 1:
			flash_instance.rotation_degrees.y = 90.0
		weapon_flash.add_child(flash_instance)

func _weapon_part(pos: Vector3, size: Vector3, color: Color, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.3
	material.roughness = 0.6
	instance.material_override = material
	(parent if parent != null else weapon_root).add_child(instance)
	return instance

func _weapon_limb(from: Vector3, to: Vector3, thickness: float, color: Color) -> void:
	var length := from.distance_to(to)
	var limb := _weapon_part(Vector3.ZERO, Vector3(thickness, thickness, length), color)
	limb.transform = Transform3D(Basis.looking_at((to - from).normalized(), Vector3.UP), (from + to) * 0.5)

static func _flash_texture() -> Texture2D:
	if _flash_tex == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
		gradient.colors = PackedColorArray([Color(1.0, 0.95, 0.7, 1.0), Color(1.0, 0.6, 0.2, 0.7), Color(1.0, 0.3, 0.0, 0.0)])
		var tex := GradientTexture2D.new()
		tex.gradient = gradient
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 128
		tex.height = 128
		_flash_tex = tex
	return _flash_tex

static func _bullet_hole_texture() -> Texture2D:
	if _hole_tex == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		gradient.colors = PackedColorArray([Color(0, 0, 0, 0.95), Color(0.02, 0.02, 0.02, 0.6), Color(0, 0, 0, 0.0)])
		var tex := GradientTexture2D.new()
		tex.gradient = gradient
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_hole_tex = tex
	return _hole_tex

func set_input_enabled(value: bool) -> void:
	input_enabled = value
	if is_instance_valid(camera) and value:
		camera.make_current()
	if value:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or not input_enabled:
		return

	# Si la souris a été libérée avec Échap, un clic dans le jeu la reprend.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if is_instance_valid(camera):
				camera.make_current()
			return
		_try_shoot()
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		pitch = clamp(pitch - event.relative.y * MOUSE_SENSITIVITY, deg_to_rad(-88), deg_to_rad(88))
		camera.rotation.x = pitch
		sway_target.x = clampf(sway_target.x - event.relative.x * 0.0008, -0.06, 0.06)
		sway_target.y = clampf(sway_target.y - event.relative.y * 0.0008, -0.06, 0.06)

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_start_reload()

func _process(delta: float) -> void:
	if flash_timer > 0.0:
		flash_timer -= delta
		if flash_timer <= 0.0:
			if is_instance_valid(weapon_flash):
				weapon_flash.visible = false
			if is_instance_valid(muzzle_light):
				muzzle_light.visible = false
	if is_multiplayer_authority() and is_instance_valid(weapon_root):
		_update_viewmodel(delta)

func _update_viewmodel(delta: float) -> void:
	var blend := minf(1.0, delta * 8.0)
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var alive := input_enabled and health > 0
	var moving := alive and is_on_floor() and horizontal_speed > 0.5
	var sprinting := moving and Input.is_key_pressed(KEY_SHIFT) and not is_reloading

	bob_amount = lerpf(bob_amount, clampf(horizontal_speed / WALK_SPEED, 0.0, 1.5) if moving else 0.0, blend)
	bob_time += delta * horizontal_speed * 1.25
	sprint_blend = lerpf(sprint_blend, 1.0 if sprinting else 0.0, minf(1.0, delta * 9.0))
	recoil = lerpf(recoil, 0.0, minf(1.0, delta * 14.0))
	camera_kick = lerpf(camera_kick, 0.0, minf(1.0, delta * 10.0))
	land_kick = lerpf(land_kick, 0.0, minf(1.0, delta * 9.0))
	sway = sway.lerp(sway_target, minf(1.0, delta * 12.0))
	sway_target = sway_target.lerp(Vector2.ZERO, minf(1.0, delta * 8.0))

	var reload_progress := 0.0
	if is_reloading:
		reload_progress = 1.0 - clampf(reload_timer / RELOAD_TIME, 0.0, 1.0)
	var tilt := sin(reload_progress * PI) if is_reloading else 0.0

	var pos := WEAPON_BASE_POS
	pos.x += sin(bob_time) * 0.010 * bob_amount + sway.x * 0.5
	pos.y += sin(bob_time * 2.0) * 0.008 * bob_amount - tilt * 0.10 - land_kick - sprint_blend * 0.04
	pos.y -= clampf(velocity.y * 0.006, -0.04, 0.04)
	pos.z += recoil * 0.06
	weapon_root.position = pos
	weapon_root.rotation = Vector3(
		recoil * 0.07 - tilt * 0.35 - sprint_blend * 0.20 + sway.y,
		sprint_blend * 0.50 + sway.x,
		tilt * 0.45 - sprint_blend * 0.20 + sin(bob_time) * 0.01 * bob_amount
	)
	if is_instance_valid(mag_node):
		mag_node.position = MAG_BASE_POS + Vector3(0.0, _mag_offset(reload_progress), 0.0)

	camera.rotation.x = pitch + camera_kick * 0.012
	camera.fov = lerpf(camera.fov, 85.0 + 6.0 * sprint_blend, blend)

func _mag_offset(p: float) -> float:
	if p < 0.25:
		return 0.0
	if p < 0.45:
		return -0.22 * (p - 0.25) / 0.20
	if p < 0.65:
		return -0.22
	if p < 0.85:
		return -0.22 * (1.0 - (p - 0.65) / 0.20)
	return 0.0

func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		if global_position.distance_to(remote_target_position) > 5.0:
			global_position = remote_target_position
		global_position = global_position.lerp(remote_target_position, min(1.0, delta * 14.0))
		rotation.y = lerp_angle(rotation.y, remote_target_yaw, min(1.0, delta * 14.0))
		if is_instance_valid(camera):
			camera.rotation.x = lerp_angle(camera.rotation.x, remote_target_pitch, min(1.0, delta * 14.0))
		return

	if fire_cooldown > 0.0:
		fire_cooldown -= delta
	if is_reloading:
		reload_timer -= delta
		if reload_timer <= 0.0:
			_finish_reload()

	# Les requêtes physiques sont exécutées pendant le tick physique,
	# pas directement depuis l'événement de souris.
	if shot_pending:
		shot_pending = false
		_perform_shot_raycast()

	if not input_enabled or health <= 0:
		velocity = Vector3.ZERO
		return

	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_Z):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_Q):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_dir.x += 1.0
	if frozen:
		input_dir = Vector2.ZERO
	input_dir = input_dir.normalized()
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var speed := SPRINT_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, WALK_SPEED * 7.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, WALK_SPEED * 7.0 * delta)

	if not is_on_floor():
		velocity.y -= 18.0 * delta
	else:
		if Input.is_key_pressed(KEY_SPACE) and not frozen:
			velocity.y = JUMP_VELOCITY

	var pre_vy := velocity.y
	move_and_slide()
	var now_on_floor := is_on_floor()
	if now_on_floor and not was_on_floor:
		land_kick = clampf(-pre_vy * 0.012, 0.0, 0.12)
	was_on_floor = now_on_floor
	# Position envoyée à 30 Hz (un tick physique sur deux).
	sync_tick += 1
	if sync_tick % 2 == 0:
		_sync_transform()

func _sync_transform() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		_relay_transform(global_position, rotation.y, pitch)
	else:
		rpc_id(1, "sync_transform", global_position, rotation.y, pitch)

func _relay_transform(pos: Vector3, yaw: float, camera_pitch: float) -> void:
	# On n'envoie qu'aux clients qui ont déjà créé leurs joueurs, et pas dans la
	# toute première fraction de seconde de ce joueur (le temps que son apparition
	# arrive chez tout le monde).
	if Time.get_ticks_msec() / 1000.0 - born_time < 0.6:
		return
	var main := get_parent()
	var owner_id := get_multiplayer_authority()
	for id in multiplayer.get_peers():
		if id != owner_id and main.has_method("is_peer_ready") and main.is_peer_ready(id):
			rpc_id(id, "relay_transform", pos, yaw, camera_pitch, owner_id)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func sync_transform(pos: Vector3, yaw: float, camera_pitch: float) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	if health <= 0:
		return
	# Validation serveur : un client ne peut pas se téléporter ni dépasser
	# largement la vitesse maximale. Sinon on le replace à sa dernière position valide.
	var now := Time.get_ticks_msec() / 1000.0
	var elapsed := clampf(now - last_accepted_time, 0.016, 0.5)
	var moved := pos - last_accepted_pos
	var horizontal := Vector2(moved.x, moved.z).length()
	if horizontal > elapsed * SPRINT_SPEED * 1.6 + 1.0 or absf(moved.y) > elapsed * 30.0 + 1.5:
		if now - last_force_time > 0.25:
			last_force_time = now
			rpc_id(get_multiplayer_authority(), "force_position", last_accepted_pos)
		return
	last_accepted_pos = pos
	last_accepted_time = now
	# Le serveur met aussi à jour sa copie locale du joueur distant.
	remote_target_position = pos
	remote_target_yaw = yaw
	remote_target_pitch = camera_pitch
	_relay_transform(pos, yaw, camera_pitch)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func relay_transform(pos: Vector3, yaw: float, camera_pitch: float, owner_id: int) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	if owner_id == get_multiplayer_authority():
		remote_target_position = pos
		remote_target_yaw = yaw
		remote_target_pitch = camera_pitch

@rpc("any_peer", "call_remote", "reliable")
func force_position(pos: Vector3) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	global_position = pos
	velocity = Vector3.ZERO

func _try_shoot() -> void:
	if is_reloading or fire_cooldown > 0.0 or health <= 0 or frozen or not fire_allowed:
		return
	if ammo <= 0:
		_start_reload()
		return

	ammo -= 1
	ammo_changed.emit(ammo, reserve_ammo)
	fire_cooldown = FIRE_DELAY
	shot_pending = true

	recoil = 1.0
	camera_kick = minf(camera_kick + 1.0, 2.5)
	_show_muzzle_flash()

func _show_muzzle_flash() -> void:
	if not is_instance_valid(weapon_flash):
		return
	weapon_flash.rotation.z = randf() * TAU
	var flash_scale := randf_range(0.8, 1.3)
	weapon_flash.scale = Vector3(flash_scale, flash_scale, flash_scale)
	weapon_flash.visible = true
	if is_instance_valid(muzzle_light):
		muzzle_light.visible = true
	flash_timer = 0.05

func _perform_shot_raycast() -> void:
	if not is_instance_valid(camera):
		push_warning("Tir annulé : caméra du joueur introuvable.")
		return

	# Le rayon est calculé dans _physics_process pour éviter l'accès
	# à l'espace physique depuis un événement d'entrée.
	var ray_origin: Vector3 = camera.global_position
	var ray_direction: Vector3 = -camera.global_transform.basis.z
	var ray_end: Vector3 = ray_origin + ray_direction * 150.0
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	query.exclude = [get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.collision_mask = LAYER_WORLD | LAYER_PLAYER

	var muzzle_pos: Vector3 = muzzle.global_position if is_instance_valid(muzzle) else ray_origin
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		_spawn_tracer(muzzle_pos, ray_end)
		_broadcast_shot_fx(ray_end, Vector3.UP, -1)
		return

	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	var collider: Object = hit.get("collider")
	var is_player_hit: bool = collider is CharacterBody3D and collider != self
	var kind := 1 if is_player_hit else 0
	_spawn_tracer(muzzle_pos, point)
	_spawn_impact(point, normal, kind)
	_broadcast_shot_fx(point, normal, kind)

	if is_player_hit:
		var target_id: int = collider.get_multiplayer_authority()
		if target_id == get_multiplayer_authority() or collider.team == team:
			return
		hit_confirmed.emit()
		# Le serveur valide le tir (équipe, cadence, distance, ligne de vue) avant les dégâts.
		if multiplayer.is_server():
			get_parent().server_process_hit(get_multiplayer_authority(), target_id, point)
		else:
			rpc_id(1, "request_damage", target_id, point)

# ---------- Effets de tir ----------

func _broadcast_shot_fx(end_point: Vector3, normal: Vector3, kind: int) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		rpc("remote_shot_fx", end_point, normal, kind)
	else:
		rpc_id(1, "relay_shot_fx", end_point, normal, kind)

@rpc("any_peer", "call_remote", "unreliable")
func relay_shot_fx(end_point: Vector3, normal: Vector3, kind: int) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	_play_remote_fx(end_point, normal, kind)
	rpc("remote_shot_fx", end_point, normal, kind)

@rpc("any_peer", "call_remote", "unreliable")
func remote_shot_fx(end_point: Vector3, normal: Vector3, kind: int) -> void:
	if multiplayer.get_remote_sender_id() != 1:
		return
	_play_remote_fx(end_point, normal, kind)

func _play_remote_fx(end_point: Vector3, normal: Vector3, kind: int) -> void:
	if is_multiplayer_authority():
		return
	_show_muzzle_flash()
	var from: Vector3 = muzzle.global_position if is_instance_valid(muzzle) else global_position
	_spawn_tracer(from, end_point)
	if kind >= 0:
		_spawn_impact(end_point, normal, kind)

func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var parent := get_parent()
	var length := from.distance_to(to)
	if parent == null or length < 0.5:
		return
	var box := BoxMesh.new()
	box.size = Vector3(0.012, 0.012, length)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.85, 0.45, 0.9)
	var tracer := MeshInstance3D.new()
	tracer.mesh = box
	tracer.material_override = material
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(tracer)
	var dir := (to - from).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	tracer.global_transform = Transform3D(Basis.looking_at(dir, up), (from + to) * 0.5)
	var tween := tracer.create_tween()
	tween.tween_property(material, "albedo_color:a", 0.0, 0.09)
	tween.tween_callback(tracer.queue_free)

func _spawn_impact(point: Vector3, normal: Vector3, kind: int) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var burst := CPUParticles3D.new()
	burst.one_shot = true
	burst.emitting = false
	burst.amount = 14 if kind == 1 else 10
	burst.lifetime = 0.45
	burst.explosiveness = 1.0
	burst.direction = normal
	burst.spread = 55.0
	burst.initial_velocity_min = 2.0
	burst.initial_velocity_max = 5.0
	burst.gravity = Vector3(0, -9.0, 0)
	var chip := BoxMesh.new()
	chip.size = Vector3(0.05, 0.05, 0.05)
	var chip_material := StandardMaterial3D.new()
	chip_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chip_material.albedo_color = Color(0.85, 0.12, 0.10) if kind == 1 else Color(1.0, 0.78, 0.35)
	chip.material = chip_material
	burst.mesh = chip
	parent.add_child(burst)
	burst.global_position = point + normal * 0.02
	burst.restart()
	burst.emitting = true
	get_tree().create_timer(1.2).timeout.connect(func():
		if is_instance_valid(burst):
			burst.queue_free()
	)

	if kind == 0:
		var quad := QuadMesh.new()
		quad.size = Vector2(0.14, 0.14)
		var hole_material := StandardMaterial3D.new()
		hole_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hole_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hole_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		hole_material.albedo_texture = _bullet_hole_texture()
		var hole := MeshInstance3D.new()
		hole.mesh = quad
		hole.material_override = hole_material
		hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(hole)
		hole.global_position = point + normal * 0.012
		var up := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		hole.look_at(hole.global_position - normal, up)
		var tween := hole.create_tween()
		tween.tween_interval(8.0)
		tween.tween_property(hole_material, "albedo_color:a", 0.0, 2.0)
		tween.tween_callback(hole.queue_free)

@rpc("any_peer", "call_remote", "reliable")
func request_damage(target_id: int, hit_point: Vector3) -> void:
	if not multiplayer.is_server():
		return
	if multiplayer.get_remote_sender_id() != get_multiplayer_authority():
		return
	get_parent().server_process_hit(get_multiplayer_authority(), target_id, hit_point)

@rpc("any_peer", "call_local", "reliable")
func receive_health(value: int, attacker_id: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	health = value
	health_changed.emit(health)
	if health <= 0:
		input_enabled = false

@rpc("any_peer", "call_local", "reliable")
func receive_death(killer_id: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	health = 0
	input_enabled = false
	is_reloading = false
	visible = false
	collision_layer = 0
	collision_mask = 0
	player_killed.emit(killer_id, get_multiplayer_authority())

@rpc("any_peer", "call_local", "reliable")
func receive_respawn(new_health: int, new_position: Vector3, yaw: float) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	health = new_health
	ammo = MAGAZINE_SIZE
	reserve_ammo = MAX_RESERVE
	is_reloading = false
	fire_cooldown = 0.0
	global_position = new_position
	rotation.y = yaw
	pitch = 0.0
	if is_instance_valid(camera):
		camera.rotation.x = 0.0
	remote_target_position = new_position
	remote_target_yaw = yaw
	remote_target_pitch = 0.0
	last_accepted_pos = new_position
	last_accepted_time = Time.get_ticks_msec() / 1000.0
	velocity = Vector3.ZERO
	visible = true
	collision_layer = LAYER_PLAYER
	collision_mask = LAYER_WORLD | LAYER_PLAYER
	if is_multiplayer_authority():
		input_enabled = true
	health_changed.emit(health)
	ammo_changed.emit(ammo, reserve_ammo)

func _start_reload() -> void:
	if is_reloading or ammo == MAGAZINE_SIZE or reserve_ammo <= 0:
		return
	is_reloading = true
	reload_timer = RELOAD_TIME

func _finish_reload() -> void:
	var needed := MAGAZINE_SIZE - ammo
	var loaded: int = mini(needed, reserve_ammo)
	ammo += loaded
	reserve_ammo -= loaded
	is_reloading = false
	ammo_changed.emit(ammo, reserve_ammo)
