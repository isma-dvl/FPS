extends RefCounted
# Définition des cartes. Chaque couvert : [position, taille].

const MAPS := [
	{
		"name": "Arène",
		"desc": "Terrain symétrique, couverts bas, combats équilibrés.",
		"size": Vector2(42, 42), "wall_h": 4.0, "spawn_x": 17.5,
		"sky_top": Color(0.10, 0.22, 0.42), "sky_horizon": Color(0.55, 0.68, 0.80), "ground": Color(0.10, 0.12, 0.15),
		"ambient": Color(0.62, 0.72, 0.85), "ambient_energy": 0.65, "sun_energy": 1.35, "sun_rot": Vector3(-52, -28, 0),
		"floor": Color(0.55, 0.62, 0.66), "wall": Color(0.62, 0.72, 0.80),
		"cover_a": Color(0.30, 0.85, 0.92), "cover_b": Color(1.0, 0.58, 0.32),
		"covers": [
			[Vector3(-8, 0.8, -7), Vector3(4, 1.6, 2)], [Vector3(8, 0.8, -7), Vector3(4, 1.6, 2)],
			[Vector3(-8, 0.8, 7), Vector3(4, 1.6, 2)], [Vector3(8, 0.8, 7), Vector3(4, 1.6, 2)],
			[Vector3(0, 1.2, 0), Vector3(3, 2.4, 3)],
			[Vector3(-14, 0.6, 0), Vector3(2, 1.2, 5)], [Vector3(14, 0.6, 0), Vector3(2, 1.2, 5)],
			[Vector3(0, 0.7, -14), Vector3(5, 1.4, 2)], [Vector3(0, 0.7, 14), Vector3(5, 1.4, 2)]
		],
		"pillars": [
			[Vector3(-17, 1.5, -17), Vector3(1.4, 3, 1.4)], [Vector3(17, 1.5, -17), Vector3(1.4, 3, 1.4)],
			[Vector3(-17, 1.5, 17), Vector3(1.4, 3, 1.4)], [Vector3(17, 1.5, 17), Vector3(1.4, 3, 1.4)]
		],
		"ramps": [], "platforms": [], "lights": []
	},
	{
		"name": "Entrepôt de nuit",
		"desc": "Long entrepôt éclairé aux néons : étagères, conteneurs, couloirs.",
		"size": Vector2(56, 32), "wall_h": 5.0, "spawn_x": 24.0,
		"sky_top": Color(0.03, 0.04, 0.10), "sky_horizon": Color(0.16, 0.13, 0.20), "ground": Color(0.05, 0.05, 0.07),
		"ambient": Color(0.55, 0.50, 0.62), "ambient_energy": 0.95, "sun_energy": 0.5, "sun_rot": Vector3(-60, 40, 0),
		"floor": Color(0.45, 0.45, 0.48), "wall": Color(0.58, 0.44, 0.36),
		"cover_a": Color(0.88, 0.46, 0.18), "cover_b": Color(0.30, 0.46, 0.62),
		"covers": [
			[Vector3(0, 1.3, -9), Vector3(8, 2.6, 2.6)], [Vector3(0, 1.3, 9), Vector3(8, 2.6, 2.6)],
			[Vector3(0, 0.8, 0), Vector3(2.4, 1.6, 2.4)],
			[Vector3(-9, 1.5, -6), Vector3(1.6, 3.0, 8)], [Vector3(9, 1.5, -6), Vector3(1.6, 3.0, 8)],
			[Vector3(-9, 1.5, 6), Vector3(1.6, 3.0, 8)], [Vector3(9, 1.5, 6), Vector3(1.6, 3.0, 8)],
			[Vector3(-16, 0.6, 0), Vector3(1.8, 1.2, 1.8)], [Vector3(16, 0.6, 0), Vector3(1.8, 1.2, 1.8)],
			[Vector3(-15, 0.6, -10), Vector3(1.8, 1.2, 1.8)], [Vector3(15, 0.6, -10), Vector3(1.8, 1.2, 1.8)],
			[Vector3(-15, 0.6, 10), Vector3(1.8, 1.2, 1.8)], [Vector3(15, 0.6, 10), Vector3(1.8, 1.2, 1.8)],
			[Vector3(-5, 0.5, -4.5), Vector3(1.2, 1.0, 1.2)], [Vector3(5, 0.5, -4.5), Vector3(1.2, 1.0, 1.2)],
			[Vector3(-5, 0.5, 4.5), Vector3(1.2, 1.0, 1.2)], [Vector3(5, 0.5, 4.5), Vector3(1.2, 1.0, 1.2)]
		],
		"pillars": [
			[Vector3(-19, 2.5, -12), Vector3(1.0, 5, 1.0)], [Vector3(19, 2.5, -12), Vector3(1.0, 5, 1.0)],
			[Vector3(-19, 2.5, 12), Vector3(1.0, 5, 1.0)], [Vector3(19, 2.5, 12), Vector3(1.0, 5, 1.0)]
		],
		"ramps": [], "platforms": [],
		"lights": [Vector3(-14, 4.5, 0), Vector3(14, 4.5, 0), Vector3(0, 4.5, -10), Vector3(0, 4.5, 10)]
	},
	{
		"name": "Ruines",
		"desc": "Plateforme centrale avec rampes, murs en ruine, grandes lignes de tir.",
		"size": Vector2(60, 60), "wall_h": 4.5, "spawn_x": 26.0,
		"sky_top": Color(0.28, 0.45, 0.75), "sky_horizon": Color(0.85, 0.75, 0.60), "ground": Color(0.35, 0.28, 0.20),
		"ambient": Color(0.85, 0.78, 0.68), "ambient_energy": 0.7, "sun_energy": 1.5, "sun_rot": Vector3(-45, 35, 0),
		"floor": Color(0.78, 0.68, 0.50), "wall": Color(0.72, 0.62, 0.48),
		"cover_a": Color(0.66, 0.58, 0.46), "cover_b": Color(0.46, 0.54, 0.42),
		"covers": [
			[Vector3(-12, 1.1, -14), Vector3(1.2, 2.2, 8)], [Vector3(12, 1.1, -14), Vector3(1.2, 2.2, 8)],
			[Vector3(-12, 1.1, 14), Vector3(1.2, 2.2, 8)], [Vector3(12, 1.1, 14), Vector3(1.2, 2.2, 8)],
			[Vector3(-8, 1.1, -22), Vector3(8, 2.2, 1.2)], [Vector3(8, 1.1, -22), Vector3(8, 2.2, 1.2)],
			[Vector3(-8, 1.1, 22), Vector3(8, 2.2, 1.2)], [Vector3(8, 1.1, 22), Vector3(8, 2.2, 1.2)],
			[Vector3(-20, 0.6, -6), Vector3(2.5, 1.2, 2.5)], [Vector3(20, 0.6, -6), Vector3(2.5, 1.2, 2.5)],
			[Vector3(-20, 0.6, 6), Vector3(2.5, 1.2, 2.5)], [Vector3(20, 0.6, 6), Vector3(2.5, 1.2, 2.5)],
			[Vector3(-20, 0.6, -14), Vector3(2.5, 1.2, 2.5)], [Vector3(20, 0.6, -14), Vector3(2.5, 1.2, 2.5)],
			[Vector3(-20, 0.6, 14), Vector3(2.5, 1.2, 2.5)], [Vector3(20, 0.6, 14), Vector3(2.5, 1.2, 2.5)],
			[Vector3(-6, 0.9, -12), Vector3(3, 1.8, 3)], [Vector3(6, 0.9, -12), Vector3(3, 1.8, 3)],
			[Vector3(-6, 0.9, 12), Vector3(3, 1.8, 3)], [Vector3(6, 0.9, 12), Vector3(3, 1.8, 3)],
			[Vector3(0, 2.5, -5.7), Vector3(12, 1.0, 0.6)], [Vector3(0, 2.5, 5.7), Vector3(12, 1.0, 0.6)]
		],
		"pillars": [
			[Vector3(-22, 2.25, -20), Vector3(1.6, 4.5, 1.6)], [Vector3(22, 2.25, -20), Vector3(1.6, 4.5, 1.6)],
			[Vector3(-22, 2.25, 20), Vector3(1.6, 4.5, 1.6)], [Vector3(22, 2.25, 20), Vector3(1.6, 4.5, 1.6)]
		],
		"platforms": [[Vector3(0, 1.0, 0), Vector3(12, 2.0, 12)]],
		# Rampes : [début au sol, fin en haut, largeur]
		"ramps": [
			[Vector3(-12, 0, 0), Vector3(-6, 2, 0), 6.0],
			[Vector3(12, 0, 0), Vector3(6, 2, 0), 6.0]
		],
		"lights": []
	}
]

static func spawn(map_id: int, team: int, index: int, count: int) -> Dictionary:
	# Équipe 0 à l'ouest (regarde vers l'est), équipe 1 à l'est.
	var spawn_x: float = MAPS[clampi(map_id, 0, MAPS.size() - 1)]["spawn_x"]
	var z := (float(index) - (count - 1) / 2.0) * 4.0
	if team == 0:
		return {"pos": Vector3(-spawn_x, 0.15, z), "yaw": -PI / 2.0}
	return {"pos": Vector3(spawn_x, 0.15, z), "yaw": PI / 2.0}
