class_name DriftScorer
extends Node
## Pontuação de drift no estilo dos jogos de corrida atuais.
##
## - Está "driftando" quando: velocidade > MIN_SPEED_KMH, ângulo de deriva entre
##   MIN_ANGLE e MAX_ANGLE, andando para frente e com pelo menos 3 rodas no chão.
## - Pontos por segundo = ângulo × velocidade × fator × multiplicador.
## - Encadear drifts sem parar mais de GRACE_TIME segundos aumenta o multiplicador
##   (até MAX_MULTIPLIER). Quando o combo termina, os pontos são "guardados".
## - Bater, rodar (ângulo > MAX_ANGLE) ou dar ré perde o combo inteiro.
##
## Só lê o veículo; o HUD escuta os sinais. Na Fase 4 os eventos de drift usam os
## mesmos sinais para contar pontos de prova.

signal chain_updated(points: int, multiplier: float, angle_deg: float)
signal chain_banked(points: int)
signal chain_lost(points: int, reason: String)

const MIN_SPEED_KMH := 30.0
const MIN_ANGLE := 12.0
const MAX_ANGLE := 100.0
const GRACE_TIME := 1.6
const POINTS_FACTOR := 0.5
const MULTIPLIER_STEP_TIME := 2.0
const MULTIPLIER_STEP := 0.5
const MAX_MULTIPLIER := 5.0
const CRASH_LOSS_STRENGTH := 0.3

var vehicle: VehicleController

## Pontos guardados na sessão.
var total_points: int = 0
var best_chain: int = 0
var is_drifting: bool = false
var chain_points: float = 0.0
var multiplier: float = 1.0

var _chain_active := false
var _chain_time := 0.0
var _grace := 0.0


func set_vehicle(new_vehicle: VehicleController) -> void:
	if vehicle != null and is_instance_valid(vehicle):
		if vehicle.impact.is_connected(_on_impact):
			vehicle.impact.disconnect(_on_impact)
		if vehicle.vehicle_reset.is_connected(_on_reset):
			vehicle.vehicle_reset.disconnect(_on_reset)
	vehicle = new_vehicle
	_clear_chain()
	if vehicle != null:
		vehicle.impact.connect(_on_impact)
		vehicle.vehicle_reset.connect(_on_reset)


func _physics_process(delta: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var angle := absf(rad_to_deg(vehicle.body_slip_angle))
	var speed := vehicle.speed_kmh

	if _chain_active and (angle > MAX_ANGLE or vehicle.forward_speed < -1.0):
		_lose("rodou")
		return

	is_drifting = speed > MIN_SPEED_KMH and angle > MIN_ANGLE and angle <= MAX_ANGLE \
		and vehicle.forward_speed > 0.0 and vehicle.wheels_in_contact >= 3

	if is_drifting:
		_chain_active = true
		_grace = GRACE_TIME
		_chain_time += delta
		multiplier = minf(1.0 + floorf(_chain_time / MULTIPLIER_STEP_TIME) * MULTIPLIER_STEP, MAX_MULTIPLIER)
		chain_points += angle * speed * POINTS_FACTOR * multiplier * delta
		chain_updated.emit(int(chain_points), multiplier, angle)
	elif _chain_active:
		_grace -= delta
		chain_updated.emit(int(chain_points), multiplier, 0.0)
		if _grace <= 0.0:
			_bank()


## Fração do tempo de tolerância restante (para a barra do HUD).
func get_grace_ratio() -> float:
	return clampf(_grace / GRACE_TIME, 0.0, 1.0) if _chain_active else 0.0


func _bank() -> void:
	var points := int(chain_points)
	total_points += points
	best_chain = maxi(best_chain, points)
	_clear_chain()
	if points > 0:
		chain_banked.emit(points)


func _lose(reason: String) -> void:
	var points := int(chain_points)
	_clear_chain()
	if points > 0:
		chain_lost.emit(points, reason)


func _clear_chain() -> void:
	_chain_active = false
	is_drifting = false
	chain_points = 0.0
	multiplier = 1.0
	_chain_time = 0.0
	_grace = 0.0


func _on_impact(strength: float) -> void:
	if _chain_active and strength >= CRASH_LOSS_STRENGTH:
		_lose("batida")


func _on_reset() -> void:
	if _chain_active:
		_lose("reset")
