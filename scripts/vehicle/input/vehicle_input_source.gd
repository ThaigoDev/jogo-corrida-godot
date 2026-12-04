class_name VehicleInputSource
extends Node
## Interface de comandos de um veículo. O VehicleController só conhece esta classe:
## o jogador (PlayerVehicleInput) e a IA (Fase 4) herdam dela.

## 0..1
var throttle: float = 0.0
## 0..1
var brake: float = 0.0
## -1 (esquerda) .. +1 (direita)
var steering: float = 0.0
## 0..1
var handbrake: float = 0.0

var _shift_up_requested: bool = false
var _shift_down_requested: bool = false


## Chamado pelo veículo no início de cada tick de física.
func update_input(_delta: float, _vehicle: VehicleController) -> void:
	pass


func request_shift_up() -> void:
	_shift_up_requested = true


func request_shift_down() -> void:
	_shift_down_requested = true


func consume_shift_up() -> bool:
	var requested := _shift_up_requested
	_shift_up_requested = false
	return requested


func consume_shift_down() -> bool:
	var requested := _shift_down_requested
	_shift_down_requested = false
	return requested


func reset() -> void:
	throttle = 0.0
	brake = 0.0
	steering = 0.0
	handbrake = 0.0
	_shift_up_requested = false
	_shift_down_requested = false
