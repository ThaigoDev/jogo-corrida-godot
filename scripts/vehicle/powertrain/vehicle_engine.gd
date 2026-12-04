class_name VehicleEngine
extends RefCounted
## Motor: curva de torque paramétrica, freio-motor e limitador de giro.

var config: VehicleConfig


func _init(vehicle_config: VehicleConfig) -> void:
	config = vehicle_config


## Torque líquido no virabrequim (N·m). Negativo = freio-motor.
func get_torque(rpm: float, throttle: float) -> float:
	# Limitador: corta a injeção no giro máximo.
	var effective_throttle := throttle if rpm < config.max_rpm else 0.0
	var drive := config.peak_torque * get_curve_factor(rpm) * effective_throttle
	var rev_range := maxf(config.max_rpm - config.idle_rpm, 1.0)
	var brake_factor := clampf((rpm - config.idle_rpm) / rev_range, 0.0, 1.0)
	var engine_brake := config.engine_brake_torque * (1.0 - effective_throttle) * brake_factor
	return drive - engine_brake


## Fração do torque máximo disponível no giro informado (0..1).
func get_curve_factor(rpm: float) -> float:
	var r := clampf(rpm, config.idle_rpm, config.max_rpm)
	if r <= config.peak_torque_rpm:
		var rise := (r - config.idle_rpm) / maxf(config.peak_torque_rpm - config.idle_rpm, 1.0)
		return lerpf(config.idle_torque_ratio, 1.0, rise * (2.0 - rise))
	var fall := (r - config.peak_torque_rpm) / maxf(config.max_rpm - config.peak_torque_rpm, 1.0)
	return lerpf(1.0, config.redline_torque_ratio, fall * fall)


## Potência em kW (útil para a garagem/HUD).
func get_power_kw(rpm: float) -> float:
	return config.peak_torque * get_curve_factor(rpm) * rpm / 9549.0
