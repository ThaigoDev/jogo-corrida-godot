extends SceneTree
## Teste automatizado de direção: carrega a pista de testes, troca o piloto por um
## roteiro fixo e mede cada carro do catálogo (0–100 km/h, velocidade, frenagem,
## curva, estabilidade). Uso:
##   godot --path . -s res://tests/drive_smoke_test.gd              (com render + screenshot)
##   godot --headless --path . -s res://tests/drive_smoke_test.gd   (só física)

const SCREENSHOT_DIR := "res://tests/output"


class ScriptedInput:
	extends VehicleInputSource
	## Roteiro: 0–1 s parado | 1–9 s acelerando | 9–15 s freando até parar
	## | 15–18 s acelerando | 18–24 s curva em regime (esterço fixo).
	var time: float = 0.0
	var stopped: bool = false

	func update_input(delta: float, vehicle: VehicleController) -> void:
		time += delta
		throttle = 0.0
		brake = 0.0
		steering = 0.0
		handbrake = 0.0
		if time >= 1.0 and time < 9.0:
			throttle = 1.0
		elif time >= 9.0 and time < 15.0:
			# Solta o freio ao parar para não engatar a ré automática.
			if vehicle.speed_kmh < 1.0:
				stopped = true
			brake = 0.0 if stopped else 1.0
		elif time >= 15.0 and time < 18.0:
			throttle = 0.6
		elif time >= 18.0 and time < 24.0:
			throttle = 0.35
			steering = 0.35


var _scene: Node
var _vehicle: VehicleController
var _input: ScriptedInput
var _config_index: int = 0
var _config_count: int = 0
var _phase_log := {}
var _max_lateral_g: float = 0.0
var _min_up: float = 1.0
var _ride_height: float = 0.0
var _brake_start_pos := Vector3.ZERO
var _brake_start_speed: float = 0.0
var _time_to_100: float = -1.0
var _screenshot_taken := false
var _failures: PackedStringArray = []


func _initialize() -> void:
	_scene = (load("res://scenes/world/test_track.tscn") as PackedScene).instantiate()
	root.add_child(_scene)


## A cena só fica pronta (_ready) depois de _initialize; configuramos no 1º tick.
func _setup() -> void:
	_config_count = (_scene.get("_configs") as Array).size()
	# "-- car=2" testa só o segundo carro (útil para gravar vídeo).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("car="):
			_config_index = clampi(int(arg.substr(4)) - 1, 0, _config_count - 1)
			_config_count = _config_index + 1
	_begin_config()
	print("== %s ==" % _vehicle.config.display_name)


func _begin_config() -> void:
	if _config_index > 0:
		_scene.call("_switch_vehicle", _config_index)
	_vehicle = _scene.get("_vehicle") as VehicleController
	var track := _scene.get_node("Track") as TestTrackBuilder
	_vehicle.reset_to(track.get_start_transform())
	_input = ScriptedInput.new()
	_vehicle.add_child(_input)
	_vehicle.set_input_source(_input)
	_max_lateral_g = 0.0
	_min_up = 1.0
	_time_to_100 = -1.0
	_phase_log.clear()


func _physics_process(_delta: float) -> bool:
	if _input == null:
		_setup()
		return false
	var t := _input.time
	var v := _vehicle

	if not v.linear_velocity.is_finite() or not v.global_position.is_finite():
		_failures.append("%s: estado NaN/inf em t=%.2f" % [v.config.display_name, t])
		return _finish()

	_min_up = minf(_min_up, v.global_basis.y.y)
	if t > 0.9 and not _phase_log.has("ride"):
		_phase_log["ride"] = true
		_ride_height = v.global_position.y - _track_height()
		var loads := PackedStringArray()
		for w in [v.front_left, v.front_right, v.rear_left, v.rear_right]:
			loads.append("%.0f" % (w as RaycastWheel).tire_load)
		print("  parado: cargas FL/FR/RL/RR = %s N (peso %.0f N)" % [", ".join(loads), v.mass * 9.8])
	if _time_to_100 < 0.0 and v.speed_kmh >= 100.0:
		_time_to_100 = t - 1.0
	if t >= 3.0 and not _screenshot_taken and DisplayServer.get_name() != "headless":
		_screenshot_taken = true
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SCREENSHOT_DIR))
		var image := root.get_texture().get_image()
		image.save_png("%s/drive_%d.png" % [SCREENSHOT_DIR, _config_index])
	if t >= 9.0 and not _phase_log.has("brake_start"):
		_phase_log["brake_start"] = true
		_brake_start_pos = v.global_position
		_brake_start_speed = v.speed_kmh
		print("  t=9s: %.0f km/h, marcha %s, %d rpm" % [v.speed_kmh, v.get_gear_label(), int(v.get_rpm())])
	if t >= 9.0 and t < 15.0 and _input.stopped and not _phase_log.has("stopped"):
		_phase_log["stopped"] = true
		var braking_time := t - 9.0
		print("  frenagem de %.0f km/h a 0: %.1f m em %.2f s (média %.2f g)" % [
			_brake_start_speed, v.global_position.distance_to(_brake_start_pos), braking_time,
			_brake_start_speed / 3.6 / braking_time / 9.8])
	if t >= 21.0 and t < 24.0:
		var lateral_g := absf(v.angular_velocity.y * v.linear_velocity.length()) / 9.8
		_max_lateral_g = maxf(_max_lateral_g, lateral_g)
		if absf(v.body_slip_angle) > 0.6 and not _phase_log.has("spun"):
			_phase_log["spun"] = true
			_failures.append("%s: rodou na curva em regime (deriva %.0f°)" % [
				v.config.display_name, rad_to_deg(v.body_slip_angle)])
	if t >= 24.0:
		print("  curva em regime: %.0f km/h, aceleração lateral %.2f g, deriva %.1f°, superfície %s" % [
			v.speed_kmh, _max_lateral_g, rad_to_deg(v.body_slip_angle), String(v.rear_left.surface)])
		print("  0-100 km/h: %s | altura em repouso %.2f m | menor 'up.y' %.2f" % [
			"%.2f s" % _time_to_100 if _time_to_100 > 0.0 else "não atingiu", _ride_height, _min_up])
		if _min_up < 0.3:
			_failures.append("%s: carro capotou/tombou" % v.config.display_name)
		if _time_to_100 < 0.0:
			_failures.append("%s: não chegou a 100 km/h" % v.config.display_name)
		if not _phase_log.has("stopped"):
			_failures.append("%s: não parou na frenagem" % v.config.display_name)
		_config_index += 1
		if _config_index >= _config_count:
			return _finish()
		_begin_config()
		print("\n== %s ==" % _vehicle.config.display_name)
	return false


func _track_height() -> float:
	var space := _vehicle.get_world_3d().direct_space_state
	var from := _vehicle.global_position
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 5.0, 1)
	var hit := space.intersect_ray(query)
	return (hit["position"] as Vector3).y if hit.has("position") else 0.0


func _finish() -> bool:
	print("\nRESULTADO: %s" % ("OK" if _failures.is_empty() else "FALHAS"))
	for failure in _failures:
		print("  - " + failure)
	quit(0 if _failures.is_empty() else 1)
	return true
