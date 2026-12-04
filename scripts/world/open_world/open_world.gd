class_name OpenWorld
extends DrivingSession
## Mundo aberto (Fase 3): monta relevo, estradas, vila e pontos de interesse, e liga o
## streaming de setores ao carro do jogador. Spawn, reset, HUD etc. vêm de DrivingSession.

const TERRAIN_SHADER := preload("res://shaders/terrain_splat.gdshader")
const HORIZON_SHADER := preload("res://shaders/terrain_ground.gdshader")
const SPAWN_ROAD := "Rodovia Vale Verde"
## Faixa da direita (mão brasileira), a partir do centro da pista.
const LANE_OFFSET := 1.9

var field: HeightField
var network: RoadNetwork
var streamer: WorldStreamer
## Tempo de montagem do mundo (ms), para diagnóstico.
var build_time_ms: int = 0

@onready var _day_night: DayNightCycle = $DayNight


func _prepare_world() -> void:
	var started := Time.get_ticks_msec()
	field = HeightField.new()
	network = RoadNetwork.new()
	network.build(field)

	var roads := RoadVisualBuilder.new()
	roads.name = "Roads"
	add_child(roads)
	roads.build(network)

	var settlements := SettlementBuilder.new()
	settlements.name = "Settlements"
	add_child(settlements)
	settlements.build(field, network)

	streamer = WorldStreamer.new()
	streamer.name = "Terrain"
	add_child(streamer)
	streamer.setup(field, network, _create_terrain_material())
	streamer.load_around_now(get_spawn_transform().origin, 300.0)
	_build_horizon()
	build_time_ms = Time.get_ticks_msec() - started
	print("Mundo aberto montado em %d ms (%d estradas, %d setores detalhados)." % [
		build_time_ms, network.roads.size(), streamer.loaded_high_count])

	vehicle_spawned.connect(func(vehicle: VehicleController) -> void: streamer.target = vehicle)
	_hud.set_clock_source(_day_night)


func get_spawn_transform() -> Transform3D:
	return road_transform(SPAWN_ROAD, WorldLayout.SPAWN_POINT, LANE_OFFSET)


## Transform sobre uma estrada, no frame mais próximo de `near`, apontando no sentido
## da estrada e deslocado `lane_offset` m para a direita.
func road_transform(road_name: String, near: Vector2, lane_offset: float) -> Transform3D:
	var road := network.find_road(road_name)
	var best := 0
	var best_distance := INF
	for i in road.frames.size():
		var p := road.frames.positions[i]
		var d := Vector2(p.x, p.z).distance_squared_to(near)
		if d < best_distance:
			best_distance = d
			best = i
	var spot := road.frames.positions[best] + road.frames.rights[best] * lane_offset
	var ahead := road.frames.positions[mini(best + 2, road.frames.size() - 1)] - road.frames.positions[best]
	ahead.y = 0.0
	return Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP), spot + Vector3.UP * 1.0)


## Anel de serras além da borda do mapa: o horizonte nunca termina no vazio.
## Colinas largas e achatadas, sem colisão nem sombra (só cenário distante sob neblina).
func _build_horizon() -> void:
	var material := ShaderMaterial.new()
	material.shader = HORIZON_SHADER
	var base := "res://assets/textures/aerial_grass_rock/aerial_grass_rock_"
	material.set_shader_parameter("use_textures", true)
	material.set_shader_parameter("albedo_texture", load(base + "albedo.jpg"))
	material.set_shader_parameter("normal_texture", load(base + "normal.jpg"))
	material.set_shader_parameter("roughness_texture", load(base + "roughness.jpg"))
	material.set_shader_parameter("texture_size_m", 60.0)
	material.set_shader_parameter("tint", Color(0.5, 0.65, 0.48))
	material.set_shader_parameter("normal_strength", 0.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var horizon := Node3D.new()
	horizon.name = "Horizon"
	add_child(horizon)
	for i in 28:
		var angle := TAU * float(i) / 28.0 + rng.randf_range(-0.08, 0.08)
		var distance := rng.randf_range(1500.0, 1900.0)
		var radius := rng.randf_range(320.0, 520.0)
		var height := rng.randf_range(120.0, 300.0)
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 20
		mesh.rings = 10
		var hill := MeshInstance3D.new()
		hill.mesh = mesh
		hill.material_override = material
		hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hill.scale = Vector3(1.0, height / radius, rng.randf_range(0.7, 1.3))
		hill.rotation.y = rng.randf_range(0.0, TAU)
		hill.position = Vector3(cos(angle) * distance, -height * 0.3, sin(angle) * distance)
		horizon.add_child(hill)


func _create_terrain_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = TERRAIN_SHADER
	for layer: Array in [["grass", "aerial_grass_rock"], ["soil", "red_laterite_soil_stones"],
			["rock", "aerial_rocks_02"]]:
		var base := "res://assets/textures/%s/%s_" % [layer[1], layer[1]]
		material.set_shader_parameter(String(layer[0]) + "_albedo", load(base + "albedo.jpg"))
		material.set_shader_parameter(String(layer[0]) + "_normal", load(base + "normal.jpg"))
	return material
