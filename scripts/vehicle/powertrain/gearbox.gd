class_name Gearbox
extends RefCounted
## Câmbio: marchas, tempo de troca e lógica automática.
## Marcha -1 = ré, 0 = neutro, 1..N = marchas à frente.

signal gear_changed(gear: int)

const REVERSE := -1
const NEUTRAL := 0

var config: VehicleConfig
var gear: int = 1
var _target_gear: int = 1
var _shift_timer: float = 0.0


func _init(vehicle_config: VehicleConfig) -> void:
	config = vehicle_config


func get_gear_count() -> int:
	return config.get_gear_count()


func get_ratio(for_gear: int) -> float:
	if for_gear == REVERSE:
		return -config.reverse_ratio
	if for_gear <= NEUTRAL or for_gear > get_gear_count():
		return 0.0
	return config.gear_ratios[for_gear - 1]


## Relação total (câmbio × diferencial). 0 enquanto troca ou em neutro.
func get_total_ratio() -> float:
	if is_shifting():
		return 0.0
	return get_ratio(gear) * config.final_drive


func get_target_total_ratio() -> float:
	return get_ratio(_target_gear) * config.final_drive


func is_shifting() -> bool:
	return _shift_timer > 0.0


func get_display_gear() -> int:
	return _target_gear if is_shifting() else gear


func get_gear_label() -> String:
	var shown := get_display_gear()
	if shown == REVERSE:
		return "R"
	if shown == NEUTRAL:
		return "N"
	return str(shown)


func request_shift(new_gear: int) -> void:
	new_gear = clampi(new_gear, REVERSE, get_gear_count())
	if new_gear == get_display_gear():
		return
	_target_gear = new_gear
	_shift_timer = maxf(config.shift_time, 0.01)


func shift_up() -> void:
	request_shift(get_display_gear() + 1)


func shift_down() -> void:
	request_shift(get_display_gear() - 1)


func set_gear_immediate(new_gear: int) -> void:
	gear = clampi(new_gear, REVERSE, get_gear_count())
	_target_gear = gear
	_shift_timer = 0.0
	gear_changed.emit(gear)


## automatic: troca sozinho com base no RPM. Só passa marchas à frente.
func update(delta: float, rpm: float, throttle: float, automatic: bool) -> void:
	if is_shifting():
		_shift_timer -= delta
		if _shift_timer <= 0.0:
			_shift_timer = 0.0
			gear = _target_gear
			gear_changed.emit(gear)
		return

	if not automatic or gear < 1:
		return

	var upshift_rpm := config.max_rpm * config.upshift_rpm_ratio
	if rpm >= upshift_rpm and gear < get_gear_count():
		request_shift(gear + 1)
		return

	if gear > 1:
		# Com pé embaixo reduz mais cedo (kickdown); aliviando, segura a marcha.
		var downshift_ratio := lerpf(config.downshift_rpm_ratio * 0.7, config.downshift_rpm_ratio, throttle)
		var downshift_rpm := config.max_rpm * downshift_ratio
		var rpm_after := rpm * get_ratio(gear - 1) / get_ratio(gear)
		if rpm < downshift_rpm and rpm_after < upshift_rpm * 0.9:
			request_shift(gear - 1)
