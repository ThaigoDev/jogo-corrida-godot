class_name Drivetrain
extends RefCounted
## Liga motor → embreagem → câmbio → diferenciais → rodas.
## O RPM vem da rotação das rodas motrizes (acoplado) ou gira livre
## (neutro, troca de marcha, freio de mão com embreagem aberta).

const RAD_PER_SEC_TO_RPM := 60.0 / TAU
const FREE_REV_UP_RATE := 14000.0
const FREE_REV_DOWN_RATE := 7000.0
const COUPLED_RPM_SHARPNESS := 30.0
## Tempo para a embreagem acoplar totalmente depois de uma troca (s).
const CLUTCH_ENGAGE_TIME := 0.12
## Torque máximo do "clutch kick", como fração do torque máximo do motor.
const CLUTCH_KICK_LIMIT := 1.2

var config: VehicleConfig
var engine: VehicleEngine
var gearbox: Gearbox
var rpm: float = 0.0
var clutch_engaged: bool = true
## 0 = desacoplada, 1 = acoplada (rampa após trocas de marcha).
var clutch_engagement: float = 1.0
## Torque total entregue às rodas no último tick (N·m).
var output_torque: float = 0.0
var engine_torque: float = 0.0


func _init(vehicle_config: VehicleConfig) -> void:
	config = vehicle_config
	engine = VehicleEngine.new(config)
	gearbox = Gearbox.new(config)
	rpm = config.idle_rpm


func reset() -> void:
	rpm = config.idle_rpm
	output_torque = 0.0
	engine_torque = 0.0
	clutch_engagement = 1.0
	gearbox.set_gear_immediate(1)


## Retorna o torque total nas rodas (sinal já considera a ré).
func update(delta: float, throttle: float, clutch_requested: bool, automatic: bool,
		grounded: bool, driven: Array[RaycastWheel]) -> float:
	gearbox.update(delta, rpm, throttle, automatic and grounded)

	var ratio := gearbox.get_total_ratio()
	var average_spin := 0.0
	for wheel in driven:
		average_spin += wheel.spin
	if not driven.is_empty():
		average_spin /= float(driven.size())

	clutch_engaged = clutch_requested and not is_zero_approx(ratio)

	if not clutch_engaged:
		clutch_engagement = 0.0 if gearbox.is_shifting() else clutch_engagement
		var free_target := config.idle_rpm + throttle * (config.max_rpm - config.idle_rpm)
		if gearbox.is_shifting():
			# Durante a troca, o giro converge para o da próxima marcha.
			free_target = absf(average_spin * gearbox.get_target_total_ratio()) * RAD_PER_SEC_TO_RPM
		free_target = clampf(free_target, config.idle_rpm, config.max_rpm)
		var rate := FREE_REV_UP_RATE if free_target > rpm else FREE_REV_DOWN_RATE
		rpm = move_toward(rpm, free_target, rate * delta)
		for wheel in driven:
			wheel.drive_inertia = 0.0
		engine_torque = 0.0
		output_torque = 0.0
		return 0.0

	# Acoplamento progressivo da embreagem depois de cada troca (sem tranco seco).
	clutch_engagement = move_toward(clutch_engagement, 1.0, delta / CLUTCH_ENGAGE_TIME)

	var wheel_rpm := absf(average_spin * ratio) * RAD_PER_SEC_TO_RPM
	# Embreagem patinando em baixa velocidade mantém o motor no giro de arrancada.
	var clutch_slip_rpm := lerpf(config.idle_rpm, config.launch_rpm, throttle)
	var target_rpm := maxf(wheel_rpm, clutch_slip_rpm)
	var previous_rpm := rpm
	rpm = lerpf(rpm, target_rpm, 1.0 - exp(-COUPLED_RPM_SHARPNESS * delta))

	engine_torque = engine.get_torque(rpm, throttle)
	# "Clutch kick": quando a embreagem acopla com o motor mais rápido que as rodas,
	# a energia do volante do motor vira torque (T = I·dω/dt). Solta o freio de mão
	# a giro alto e a traseira recebe um tranco — é assim que se inicia um drift.
	var rpm_drop := (previous_rpm - rpm) / RAD_PER_SEC_TO_RPM
	var inertia_torque := config.engine_inertia * rpm_drop / maxf(delta, 0.0001)
	engine_torque += clampf(inertia_torque, 0.0, config.peak_torque * CLUTCH_KICK_LIMIT)
	engine_torque *= clutch_engagement
	var reflected_inertia := config.engine_inertia * ratio * ratio / maxf(float(driven.size()), 1.0)
	for wheel in driven:
		wheel.drive_inertia = reflected_inertia

	output_torque = engine_torque * ratio * config.drivetrain_efficiency
	return output_torque


## Distribui o torque total entre os eixos (diferencial central) e as rodas.
func distribute(total_torque: float, front_left: RaycastWheel, front_right: RaycastWheel,
		rear_left: RaycastWheel, rear_right: RaycastWheel) -> void:
	var front_share := 0.0
	match config.drive_type:
		VehicleConfig.DriveType.FWD:
			front_share = 1.0
		VehicleConfig.DriveType.RWD:
			front_share = 0.0
		VehicleConfig.DriveType.AWD:
			front_share = config.awd_front_torque

	Differential.split(total_torque * front_share, front_left, front_right,
		config.differential, config.diff_lock)
	Differential.split(total_torque * (1.0 - front_share), rear_left, rear_right,
		config.differential, config.diff_lock)
