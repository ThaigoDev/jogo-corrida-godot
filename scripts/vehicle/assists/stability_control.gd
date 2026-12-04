class_name StabilityControl
extends RefCounted
## Controle de estabilidade (ESC). Compara a taxa de guinada real (yaw rate) com a
## desejada pelo volante (modelo bicicleta: r = v·tan(δ)/L, limitada pela aderência) e:
##  - SOBRE-ESTERÇO (traseira escapando): freia a roda dianteira EXTERNA e corta
##    acelerador — gera um momento que "endireita" o carro;
##  - SUB-ESTERÇO (frente escorregando): freia a roda traseira INTERNA — ajuda a
##    o carro a fechar a curva.
## Só calcula; o VehicleController aplica os torques de freio e o corte de acelerador.

const MIN_SPEED := 8.0
const OVERSTEER_MARGIN := 0.08
const UNDERSTEER_MARGIN := 0.15
## Ângulo de deriva (rad) a partir do qual o ESC age mesmo sem erro de guinada.
const SLIP_LIMIT := 0.14
const OVERSTEER_GAIN := 5000.0
const UNDERSTEER_GAIN := 2200.0
const MAX_BRAKE_TORQUE := 2400.0
const GRAVITY := 9.81

var enabled: bool = true
## true quando o ESC interveio neste tick (luz no painel).
var active: bool = false
## Multiplicador aplicado ao acelerador (1 = sem corte).
var throttle_limit: float = 1.0
## Torque de freio extra por roda, na ordem FL, FR, RL, RR.
var wheel_brake: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])


func update(vehicle: VehicleController) -> void:
	active = false
	throttle_limit = 1.0
	wheel_brake.fill(0.0)
	var speed := vehicle.forward_speed
	if not enabled or speed < MIN_SPEED or vehicle.wheels_in_contact < 3:
		return

	var wheelbase := absf(vehicle.rear_left.position.z - vehicle.front_left.position.z)
	var yaw_rate := vehicle.angular_velocity.dot(vehicle.global_basis.y)
	var grip := (vehicle.config.front_tire_grip + vehicle.config.rear_tire_grip) * 0.5
	var max_yaw := 0.85 * grip * GRAVITY / speed
	var desired := clampf(speed * tan(vehicle.steer_angle) / maxf(wheelbase, 1.0), -max_yaw, max_yaw)
	var error := yaw_rate - desired
	var slip := vehicle.body_slip_angle

	var oversteer := absf(yaw_rate) > absf(desired) + OVERSTEER_MARGIN and signf(error) == signf(yaw_rate)
	if oversteer or absf(slip) > SLIP_LIMIT:
		# Guinada positiva = girando para a esquerda: a roda externa é a dianteira direita.
		var turning_left := yaw_rate > 0.0 if oversteer else slip > 0.0
		var amount := maxf(absf(error) * OVERSTEER_GAIN, (absf(slip) - SLIP_LIMIT) * OVERSTEER_GAIN * 2.0)
		wheel_brake[1 if turning_left else 0] = minf(amount, MAX_BRAKE_TORQUE)
		throttle_limit = clampf(1.0 - absf(slip) * 3.0, 0.15, 1.0)
		active = true
		return

	if absf(desired) > absf(yaw_rate) + UNDERSTEER_MARGIN:
		var wants_left := desired > 0.0
		var amount := (absf(desired) - absf(yaw_rate)) * UNDERSTEER_GAIN
		wheel_brake[2 if wants_left else 3] = minf(amount, MAX_BRAKE_TORQUE * 0.6)
		throttle_limit = 0.7
		active = true
