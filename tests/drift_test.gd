extends SceneTree
## Teste de drift e assistências (Fase 2), no skidpad.
## Roda a mesma manobra duas vezes:
##   A) ESC e TCS desligados → precisa pontuar drift, deixar marcas e soltar fumaça;
##   B) ESC e TCS ligados    → a deriva máxima precisa ser menor que em A (ESC atuando).
## Manobra: arranca reto, puxa freio de mão com volante virado ("clutch kick" na
## soltura) e segura o drift com um controlador de contraesterço.
## Uso: godot --headless --path . -s res://tests/drift_test.gd [-- car=1]

const SKIDPAD_START := Vector3(-150.0, 1.0, -122.0)
const TARGET_SLIP := 0.5
const RUN_TIME := 12.0


class DriftInput:
	extends VehicleInputSource
	var time: float = 0.0

	func update_input(delta: float, vehicle: VehicleController) -> void:
		time += delta
		throttle = 0.0
		brake = 0.0
		steering = 0.0
		handbrake = 0.0
		if time < 1.0:
			return
		if time < 3.4:
			throttle = 1.0
		elif time < 3.9:
			throttle = 1.0
			steering = -1.0
			handbrake = 1.0
		elif time < 8.5:
			# Drift para a esquerda: deriva positiva. Contraesterço = volante à direita (+).
			var error := vehicle.body_slip_angle - TARGET_SLIP
			steering = clampf(0.35 + 2.5 * error, -1.0, 1.0)
			throttle = clampf(0.75 - 1.5 * error, 0.3, 1.0)


class RunResult:
	var max_slip_deg := 0.0
	var drift_time := 0.0
	var best_chain := 0
	var total_points := 0
	var marks := 0
	var smoke_seen := false
	var esc_ticks := 0
	var spun := false


var _scene: Node
var _vehicle: VehicleController
var _scorer: DriftScorer
var _input: DriftInput
var _run := 0
var _results: Array[RunResult] = []
var _current: RunResult
var _car_index := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("car="):
			_car_index = int(arg.substr(4)) - 1
	_scene = (load("res://scenes/world/test_track.tscn") as PackedScene).instantiate()
	root.add_child(_scene)


func _physics_process(delta: float) -> bool:
	if _input == null:
		_start_run()
		return false
	var v := _vehicle
	var r := _current
	var slip := absf(rad_to_deg(v.body_slip_angle))
	r.max_slip_deg = maxf(r.max_slip_deg, slip if v.speed_kmh > 10.0 else 0.0)
	if slip > 100.0:
		r.spun = true
	if _scorer.is_drifting:
		r.drift_time += delta
	if v.stability_control.active:
		r.esc_ticks += 1
	for emitter: Node in v.tire_effects.find_children("*", "GPUParticles3D", false, false):
		if (emitter as GPUParticles3D).emitting:
			r.smoke_seen = true

	# Com renderização, guarda uma imagem no meio do drift (marcas + fumaça + HUD).
	if _run == 0 and absf(_input.time - 6.0) < delta * 0.5 and DisplayServer.get_name() != "headless":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/output"))
		root.get_texture().get_image().save_png("res://tests/output/drift.png")

	if _input.time >= RUN_TIME:
		r.best_chain = _scorer.best_chain
		r.total_points = _scorer.total_points
		r.marks = int(v.tire_effects.get("_segments_used"))
		_results.append(r)
		_print_run(r)
		_run += 1
		if _run >= 2:
			return _finish()
		_start_run()
	return false


func _start_run() -> void:
	if _run == 0 and _car_index > 0:
		_scene.call("_switch_vehicle", _car_index)
	_vehicle = _scene.get("_vehicle") as VehicleController
	_scorer = _scene.get("_drift_scorer") as DriftScorer
	_vehicle.reset_to(Transform3D(Basis(), SKIDPAD_START))
	_vehicle.tire_effects.clear_marks()
	_scorer.total_points = 0
	_scorer.best_chain = 0
	var assists := _run == 1
	_vehicle.esc_enabled = assists
	_vehicle.tcs_enabled = assists
	if _input != null:
		_input.queue_free()
	_input = DriftInput.new()
	_vehicle.add_child(_input)
	_vehicle.set_input_source(_input)
	_current = RunResult.new()
	print("\n== %s — %s ==" % [_vehicle.config.display_name,
		"ESC/TCS LIGADOS" if assists else "ESC/TCS DESLIGADOS"])


func _print_run(r: RunResult) -> void:
	print("  deriva máxima %.1f°  |  tempo em drift %.2f s  |  rodou: %s" % [
		r.max_slip_deg, r.drift_time, "sim" if r.spun else "não"])
	print("  melhor combo %d  |  pontos guardados %d" % [r.best_chain, r.total_points])
	print("  segmentos de marca de pneu %d  |  fumaça: %s  |  ticks com ESC atuando %d" % [
		r.marks, "sim" if r.smoke_seen else "não", r.esc_ticks])


func _finish() -> bool:
	var a := _results[0]
	var b := _results[1]
	var failures := PackedStringArray()
	if a.drift_time < 1.0:
		failures.append("sem assistências o carro quase não driftou (%.2f s)" % a.drift_time)
	if a.best_chain <= 0:
		failures.append("drift não pontuou")
	if a.marks < 20:
		failures.append("poucas marcas de pneu (%d)" % a.marks)
	if not a.smoke_seen and GraphicsManager.get_instance().current != GraphicsManager.Preset.LOW:
		failures.append("nenhuma fumaça emitida")
	if b.esc_ticks == 0:
		failures.append("ESC nunca atuou")
	if b.max_slip_deg >= a.max_slip_deg:
		failures.append("ESC não reduziu a deriva (%.1f° vs %.1f°)" % [b.max_slip_deg, a.max_slip_deg])
	print("\nRESULTADO: %s" % ("OK" if failures.is_empty() else "FALHAS"))
	for failure in failures:
		print("  - " + failure)
	quit(0 if failures.is_empty() else 1)
	return true
