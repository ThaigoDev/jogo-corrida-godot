extends SceneTree
## Teste do mundo aberto (Fase 3).
##  1. Monta o mundo e mede o tempo.
##  2. Compara a altura calculada do terreno com a física (raycast) perto do spawn.
##  3. Dirige trajetos inteiros com o motorista automático (PathFollowerInput):
##     rodovia e Estrada da Serra (vila → mirante). Mede desvio da faixa, quedas,
##     capotamento e o carregamento/descarregamento de setores pelo caminho.
## Uso (rápido, sem esperar tempo real):
##   godot --headless --path . --fixed-fps 120 -s res://tests/world_test.gd

const ROUTES := [
	["Rodovia Vale Verde", 100.0, 75.0],
	["Estrada da Serra", 70.0, 150.0],
]
const MAX_LANE_ERROR := 6.0

var _world: OpenWorld
var _vehicle: VehicleController
var _driver: PathFollowerInput
var _route := -1
var _time := 0.0
var _max_error := 0.0
var _worst_at := Vector3.ZERO
var _worst_speed := 0.0
var _min_up := 1.0
var _distance := 0.0
var _last_position := Vector3.ZERO
var _loaded_events := 0
var _unloaded_events := 0
var _failures := PackedStringArray()
var _checked_heights := false


func _initialize() -> void:
	_world = (load("res://scenes/world/open_world.tscn") as PackedScene).instantiate() as OpenWorld
	root.add_child(_world)


func _physics_process(delta: float) -> bool:
	if _vehicle == null:
		_vehicle = _world.get_vehicle()
		if _vehicle == null:
			return false
		print("Montagem do mundo: %d ms" % _world.build_time_ms)
		_world.streamer.chunk_loaded.connect(func(_c: Vector2i) -> void: _loaded_events += 1)
		_world.streamer.chunk_unloaded.connect(func(_c: Vector2i) -> void: _unloaded_events += 1)
		return false
	if not _checked_heights:
		_checked_heights = true
		_check_terrain_heights()
		_check_junctions()
		_start_route(0)
		return false

	_time += delta
	var lane_error := _driver.get_lane_error(_vehicle)
	if lane_error > _max_error:
		_max_error = lane_error
		_worst_at = _vehicle.global_position
		_worst_speed = _vehicle.speed_kmh
	_min_up = minf(_min_up, _vehicle.global_basis.y.y)
	_distance += _vehicle.global_position.distance_to(_last_position)
	_last_position = _vehicle.global_position

	var limit: float = ROUTES[_route][2]
	if _driver.finished or _time > limit or _vehicle.global_position.y < -10.0:
		_finish_route()
		if _route + 1 >= ROUTES.size():
			return _finish()
		_start_route(_route + 1)
	return false


func _check_terrain_heights() -> void:
	var space := _vehicle.get_world_3d().direct_space_state
	var center := _vehicle.global_position
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var worst := 0.0
	var samples := 0
	for i in 60:
		var x := center.x + rng.randf_range(-200.0, 200.0)
		var z := center.z + rng.randf_range(-200.0, 200.0)
		var query := PhysicsRayQueryParameters3D.create(Vector3(x, 400.0, z), Vector3(x, -50.0, z), 1)
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit.collider is not TerrainChunkBody:
			continue
		var expected := _world.network.terrain_height(x, z)
		worst = maxf(worst, absf((hit.position as Vector3).y - expected))
		samples += 1
	print("Altura do terreno: %d pontos, erro máximo física × cálculo = %.2f m" % [samples, worst])
	if samples < 20:
		_failures.append("poucos pontos de terreno com colisão perto do spawn (%d)" % samples)
	if worst > 0.6:
		_failures.append("terreno físico diverge do calculado (%.2f m)" % worst)


## Onde uma estrada passa por cima da área de outra (entroncamento), as alturas têm
## de coincidir — senão vira degrau/rampa no meio da pista.
func _check_junctions() -> void:
	var roads := _world.network.roads
	var worst := 0.0
	var where := ""
	for r in range(1, roads.size()):
		var frames := roads[r].frames
		for i in frames.size():
			if i > 20 and i < frames.size() - 20:
				continue
			var p := frames.positions[i]
			for other in range(r):
				var o := roads[other]
				# Compara com o ponto MAIS PRÓXIMO da outra estrada (numa rampa, pontos
				# alguns metros adiante já estão em outra altura).
				var best := o.half_width * o.half_width
				var nearest_y := NAN
				for j in range(0, o.frames.size()):
					var q := o.frames.positions[j]
					var d := Vector2(q.x - p.x, q.z - p.z).length_squared()
					if d < best:
						best = d
						nearest_y = q.y
				if not is_nan(nearest_y) and absf(nearest_y - p.y) > worst:
					worst = absf(nearest_y - p.y)
					where = "%s × %s em (%.0f, %.0f)" % [roads[r].name, o.name, p.x, p.z]
	print("Entroncamentos: maior diferença de altura %.3f m %s" % [worst, where])
	# Até ~10 cm é a suavização da spline (pontos de controle a cada 8 m), distribuída
	# por metros e absorvida pela suspensão. O defeito real que isto pega é rampa de dezenas de cm.
	if worst > 0.1:
		_failures.append("degrau em entroncamento: %.2f m (%s)" % [worst, where])


func _start_route(index: int) -> void:
	_route = index
	var road_name: String = ROUTES[index][0]
	var road := _world.network.find_road(road_name)
	var start := 3
	var spot := road.frames.positions[start] + road.frames.rights[start] * 1.8
	var ahead := road.frames.positions[start + 3] - road.frames.positions[start]
	ahead.y = 0.0
	_world.streamer.load_around_now(spot, 300.0)
	_vehicle.reset_to(Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP), spot + Vector3.UP))
	if _driver != null:
		_driver.queue_free()
	_driver = PathFollowerInput.new()
	_driver.target_speed_kmh = ROUTES[index][1]
	_driver.set_path(road.frames.positions, road.frames.rights, start)
	_vehicle.add_child(_driver)
	_vehicle.set_input_source(_driver)
	_time = 0.0
	_max_error = 0.0
	_min_up = 1.0
	_distance = 0.0
	_last_position = _vehicle.global_position
	print("\n== %s (alvo %d km/h) ==" % [road_name, int(ROUTES[index][1])])


func _finish_route() -> void:
	var road_name: String = ROUTES[_route][0]
	var progress := _driver.get_progress()
	print("  percorrido %.0f m em %.1f s (média %.0f km/h) | progresso %.0f%%" % [
		_distance, _time, _distance / maxf(_time, 0.1) * 3.6, progress * 100.0])
	print("  desvio máximo da faixa %.2f m em (%.0f, %.0f, %.0f) a %.0f km/h | menor 'up.y' %.2f | altura final %.1f m" % [
		_max_error, _worst_at.x, _worst_at.y, _worst_at.z, _worst_speed, _min_up, _vehicle.global_position.y])
	print("  setores: %d carregados, %d descarregados até agora (detalhados agora: %d)" % [
		_loaded_events, _unloaded_events, _world.streamer.loaded_high_count])
	if progress < 0.9:
		_failures.append("%s: não chegou ao fim (%.0f%%)" % [road_name, progress * 100.0])
	if _max_error > MAX_LANE_ERROR:
		_failures.append("%s: saiu da faixa (%.1f m)" % [road_name, _max_error])
	if _min_up < 0.5:
		_failures.append("%s: carro tombou" % road_name)


func _finish() -> bool:
	if _unloaded_events == 0:
		_failures.append("nenhum setor foi descarregado durante os trajetos")
	print("\nRESULTADO: %s" % ("OK" if _failures.is_empty() else "FALHAS"))
	for failure in _failures:
		print("  - " + failure)
	quit(0 if _failures.is_empty() else 1)
	return true
