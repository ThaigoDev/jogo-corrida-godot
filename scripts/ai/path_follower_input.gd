class_name PathFollowerInput
extends VehicleInputSource
## Motorista automático que segue um caminho (lista de pontos), mantendo-se na faixa.
## Base da IA de tráfego e de corrida (Fase 4); hoje também valida que as estradas do
## mundo aberto são dirigíveis nos testes.
##
## - Direção: "pure pursuit" — mira num ponto à frente (distância proporcional à velocidade).
## - Velocidade: alvo limitado pela curvatura adiante (v = √(a_lat · R)) e por target_speed.

## Pontos do caminho (centro da estrada), em ordem.
var path := PackedVector3Array()
## Direção "à direita" de cada ponto (para deslocar até a faixa).
var path_rights := PackedVector3Array()
## Deslocamento lateral (m) a partir do centro; positivo = à direita (mão brasileira).
var lane_offset: float = 1.8
var target_speed_kmh: float = 80.0
## Aceleração lateral máxima aceita nas curvas (m/s²).
var max_lateral_accel: float = 5.5
var finished: bool = false

var _index := 0


func set_path(points: PackedVector3Array, rights: PackedVector3Array, start_index: int = 0) -> void:
	path = points
	path_rights = rights
	_index = clampi(start_index, 0, maxi(points.size() - 1, 0))
	finished = false


## Distância (m) do carro até o centro da faixa no ponto atual.
func get_lane_error(vehicle: VehicleController) -> float:
	if path.is_empty():
		return 0.0
	var lane_point := _lane_point(_index)
	var flat := vehicle.global_position - lane_point
	flat.y = 0.0
	return flat.length()


func get_progress() -> float:
	return float(_index) / float(maxi(path.size() - 1, 1))


func update_input(_delta: float, vehicle: VehicleController) -> void:
	throttle = 0.0
	brake = 0.0
	steering = 0.0
	handbrake = 0.0
	if path.size() < 2:
		return
	_advance_index(vehicle.global_position)
	if _index >= path.size() - 2:
		finished = true
		brake = 1.0
		return

	var speed := maxf(vehicle.forward_speed, 0.0)
	var lookahead := clampf(speed * 0.55, 7.0, 28.0)
	var target := _point_ahead(lookahead)
	var local := vehicle.global_transform.affine_inverse() * target
	var alpha := atan2(local.x, -local.z)
	var max_steer := deg_to_rad(vehicle.config.max_steer_angle)
	steering = clampf(alpha / max_steer * 1.6, -1.0, 1.0)

	var desired := minf(target_speed_kmh / 3.6, _curve_speed_limit(maxf(speed * 2.5, 40.0)))
	var error := desired - speed
	if error >= 0.0:
		throttle = clampf(error * 0.25 + 0.15, 0.0, 1.0)
	else:
		brake = clampf(-error * 0.18, 0.0, 1.0)


func _advance_index(position: Vector3) -> void:
	var best := _index
	var best_distance := INF
	for i in range(_index, mini(_index + 40, path.size())):
		var d := path[i].distance_squared_to(position)
		if d < best_distance:
			best_distance = d
			best = i
	_index = best


func _lane_point(index: int) -> Vector3:
	var right := path_rights[index] if index < path_rights.size() else Vector3.ZERO
	return path[index] + right * lane_offset


func _point_ahead(distance: float) -> Vector3:
	var travelled := 0.0
	var i := _index
	while i < path.size() - 1 and travelled < distance:
		travelled += path[i].distance_to(path[i + 1])
		i += 1
	return _lane_point(i)


## Menor velocidade permitida pela curvatura nos próximos `distance` metros.
func _curve_speed_limit(distance: float) -> float:
	var limit := INF
	var travelled := 0.0
	var i := _index + 2
	while i < path.size() - 3 and travelled < distance:
		var a := path[i - 2]
		var b := path[i]
		var c := path[i + 2]
		var radius := _circumradius(a, b, c)
		limit = minf(limit, sqrt(max_lateral_accel * radius))
		travelled += path[i].distance_to(path[i + 1])
		i += 1
	return limit


static func _circumradius(a: Vector3, b: Vector3, c: Vector3) -> float:
	var p := Vector2(a.x, a.z)
	var q := Vector2(b.x, b.z)
	var r := Vector2(c.x, c.z)
	var area := absf((q - p).cross(r - p)) * 0.5
	if area < 0.001:
		return 10000.0
	return p.distance_to(q) * q.distance_to(r) * r.distance_to(p) / (4.0 * area)
