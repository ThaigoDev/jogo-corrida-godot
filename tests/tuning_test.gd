extends SceneTree
## Teste do menu de ajustes: mexer num controle altera a config própria do carro e a
## roda física; "Restaurar padrão" volta ao valor de fábrica; o .tres não é alterado.
## Uso: godot --headless --path . -s res://tests/tuning_test.gd

var _scene: Node
var _done := false


func _initialize() -> void:
	_scene = (load("res://scenes/world/test_track.tscn") as PackedScene).instantiate()
	root.add_child(_scene)


func _physics_process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var vehicle := _scene.get("_vehicle") as VehicleController
	var panel := _scene.get_node("TuningPanel") as TuningPanel
	var failures := PackedStringArray()
	var base := vehicle.base_config.front_spring_rate
	var sliders: Array = panel.get("_sliders")

	(sliders[0] as HSlider).value = 1.5
	var tuned := vehicle.config.front_spring_rate
	if not is_equal_approx(tuned, base * 1.5):
		failures.append("mola na config: %.0f (esperado %.0f)" % [tuned, base * 1.5])
	if not is_equal_approx(vehicle.front_left.spring_rate, base * 1.5):
		failures.append("mola na roda física não foi atualizada")
	if not is_equal_approx(vehicle.base_config.front_spring_rate, base):
		failures.append("o .tres original foi alterado")
	var reloaded := load("res://resources/vehicles/onca_gt.tres") as VehicleConfig
	if not is_equal_approx(reloaded.front_spring_rate, base):
		failures.append("o recurso carregado do disco mudou")

	(sliders[8] as HSlider).value = 0.7
	if not is_equal_approx(vehicle.config.brake_bias_front, 0.7):
		failures.append("balanço de freio não aplicado")

	panel.call("_restore_defaults")
	if not is_equal_approx(vehicle.front_left.spring_rate, base) \
			or not is_equal_approx(vehicle.config.brake_bias_front, vehicle.base_config.brake_bias_front):
		failures.append("restaurar padrão não voltou os valores")

	print("RESULTADO: %s" % ("OK" if failures.is_empty() else "FALHAS"))
	for failure in failures:
		print("  - " + failure)
	quit(0 if failures.is_empty() else 1)
	return true
