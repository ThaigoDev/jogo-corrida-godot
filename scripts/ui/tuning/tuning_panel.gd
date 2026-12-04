class_name TuningPanel
extends CanvasLayer
## Menu de ajustes em tempo real (Tab). Cada controle altera a config PRÓPRIA do carro
## (cópia do .tres) e chama VehicleController.apply_tuning() — o efeito é imediato.
##
## Dois tipos de ajuste:
##  - "absolute": o slider é o próprio valor da config (ex.: balanço de freio);
##  - "scale": o slider é um fator sobre o valor de fábrica, aplicado a uma ou mais
##    propriedades juntas (ex.: amortecimento = compressão e retorno).

const PANEL_WIDTH := 560.0

## label, props, mode, min, max, step, display_mult, suffix, decimals, only_awd
const SETTINGS := [
	["Mola dianteira", ["front_spring_rate"], "scale", 0.5, 1.8, 0.05, 0.001, " kN/m", 0, false],
	["Mola traseira", ["rear_spring_rate"], "scale", 0.5, 1.8, 0.05, 0.001, " kN/m", 0, false],
	["Amortecimento dianteiro", ["front_damper_bump", "front_damper_rebound"], "scale", 0.5, 1.8, 0.05, 100.0, "%", 0, false],
	["Amortecimento traseiro", ["rear_damper_bump", "rear_damper_rebound"], "scale", 0.5, 1.8, 0.05, 100.0, "%", 0, false],
	["Barra estabilizadora diant.", ["front_anti_roll"], "scale", 0.0, 2.5, 0.05, 0.001, " kN/m", 1, false],
	["Barra estabilizadora tras.", ["rear_anti_roll"], "scale", 0.0, 2.5, 0.05, 0.001, " kN/m", 1, false],
	["Curso/altura dianteira", ["front_suspension_length"], "scale", 0.75, 1.2, 0.01, 100.0, " cm", 1, false],
	["Curso/altura traseira", ["rear_suspension_length"], "scale", 0.75, 1.2, 0.01, 100.0, " cm", 1, false],
	["Balanço de freio (diant.)", ["brake_bias_front"], "absolute", 0.45, 0.8, 0.01, 100.0, "%", 0, false],
	["Bloqueio do diferencial", ["diff_lock"], "absolute", 0.0, 1.0, 0.05, 100.0, "%", 0, false],
	["Torque na dianteira (AWD)", ["awd_front_torque"], "absolute", 0.1, 0.7, 0.05, 100.0, "%", 0, true],
	["Ângulo máximo de esterço", ["max_steer_angle"], "absolute", 24.0, 45.0, 1.0, 1.0, "°", 0, false],
	["Relação final (diferencial)", ["final_drive"], "scale", 0.8, 1.25, 0.01, 1.0, ":1", 2, false],
]

var _vehicle: VehicleController
var _panel: PanelContainer
var _title: Label
var _rows: VBoxContainer
var _sliders: Array[HSlider] = []
var _value_labels: Array[Label] = []
var _row_nodes: Array[Control] = []
## Fatores atuais dos ajustes do tipo "scale" (por índice de SETTINGS).
var _factors: Dictionary = {}
var _updating := false


func _ready() -> void:
	layer = 5
	_build_ui()
	_panel.visible = false


func set_vehicle(vehicle: VehicleController) -> void:
	_vehicle = vehicle
	_factors.clear()
	_refresh_from_vehicle()


func is_open() -> bool:
	return _panel.visible


## _input (e não _unhandled_input): com um slider focado, a interface consumiria o Tab
## para trocar o foco antes de o atalho chegar aqui.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_tuning"):
		_panel.visible = not _panel.visible
		if _panel.visible:
			_refresh_from_vehicle()
		get_viewport().set_input_as_handled()


func _refresh_from_vehicle() -> void:
	if _vehicle == null or not is_instance_valid(_vehicle) or _sliders.is_empty():
		return
	_updating = true
	_title.text = "AJUSTES  ·  %s" % _vehicle.config.display_name
	var is_awd := _vehicle.config.drive_type == VehicleConfig.DriveType.AWD
	for i in SETTINGS.size():
		var setting: Array = SETTINGS[i]
		_row_nodes[i].visible = is_awd or not bool(setting[9])
		_sliders[i].value = _current_slider_value(i)
		_update_value_label(i)
	_updating = false


func _current_slider_value(index: int) -> float:
	var setting: Array = SETTINGS[index]
	var props: Array = setting[1]
	if setting[2] == "absolute":
		return float(_vehicle.config.get(props[0]))
	return float(_factors.get(index, 1.0))


func _on_slider_changed(value: float, index: int) -> void:
	if _updating or _vehicle == null or not is_instance_valid(_vehicle):
		return
	var setting: Array = SETTINGS[index]
	var props: Array = setting[1]
	for prop: String in props:
		if setting[2] == "absolute":
			_vehicle.config.set(prop, value)
		else:
			_vehicle.config.set(prop, float(_vehicle.base_config.get(prop)) * value)
	if setting[2] == "scale":
		_factors[index] = value
	_vehicle.apply_tuning()
	_update_value_label(index)


func _update_value_label(index: int) -> void:
	var setting: Array = SETTINGS[index]
	var props: Array = setting[1]
	var shown := float(_vehicle.config.get(props[0]))
	if props.size() > 1:
		shown = float(_factors.get(index, 1.0))
	var decimals := int(setting[8])
	var text := ("%." + str(decimals) + "f") % (shown * float(setting[6]))
	_value_labels[index].text = text + String(setting[7])


func _restore_defaults() -> void:
	if _vehicle == null or not is_instance_valid(_vehicle):
		return
	for setting: Array in SETTINGS:
		for prop: String in setting[1]:
			_vehicle.config.set(prop, _vehicle.base_config.get(prop))
	_factors.clear()
	_vehicle.apply_tuning()
	_refresh_from_vehicle()


# ---------------------------------------------------------------------------
# Interface
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "Tuning"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -PANEL_WIDTH - 24.0
	_panel.offset_right = -24.0
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.07, 0.88)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(16.0)
	style.border_color = Color(1.0, 0.82, 0.25, 0.6)
	style.border_width_left = 3
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	_title = _make_label(22)
	column.add_child(_title)
	var hint := _make_label(13)
	hint.text = "Os ajustes valem na hora. Tab fecha. (Salvar ajustes: Fase 5, garagem)"
	hint.modulate = Color(1, 1, 1, 0.6)
	column.add_child(hint)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 2)
	column.add_child(_rows)
	for i in SETTINGS.size():
		var setting: Array = SETTINGS[i]
		var row := HBoxContainer.new()
		var name_label := _make_label(15)
		name_label.text = setting[0]
		name_label.custom_minimum_size = Vector2(220, 0)
		row.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = setting[3]
		slider.max_value = setting[4]
		slider.step = setting[5]
		slider.custom_minimum_size = Vector2(210, 24)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(_on_slider_changed.bind(i))
		row.add_child(slider)
		var value_label := _make_label(15)
		value_label.custom_minimum_size = Vector2(90, 0)
		value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value_label)
		_rows.add_child(row)
		_sliders.append(slider)
		_value_labels.append(value_label)
		_row_nodes.append(row)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 10)
	column.add_child(buttons)
	var restore := Button.new()
	restore.text = "Restaurar padrão"
	restore.pressed.connect(_restore_defaults)
	buttons.add_child(restore)
	var close := Button.new()
	close.text = "Fechar"
	close.pressed.connect(func() -> void: _panel.visible = false)
	buttons.add_child(close)


func _make_label(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	return label
