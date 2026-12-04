class_name DrivingHud
extends CanvasLayer
## HUD de condução: conta-giros/velocímetro, nome do carro, assistências,
## pontuação de drift, ajuda de controles (F1) e telemetria de pneus/suspensão (F3).
## Só lê o estado do veículo; não altera a simulação.

const MARGIN := 24.0

var _vehicle: VehicleController
var _tachometer: Tachometer
var _vehicle_label: Label
var _assists_label: Label
var _help_panel: PanelContainer
var _debug_panel: PanelContainer
var _debug_label: Label
var _scorer: DriftScorer
var _drift_box: VBoxContainer
var _drift_points_label: Label
var _drift_detail_label: Label
var _drift_grace_bar: ProgressBar
var _drift_result_label: Label
var _drift_total_label: Label
var _result_tween: Tween
var _clock_label: Label
## Fonte do relógio (ex.: DayNightCycle). Sem fonte, o relógio fica oculto.
var _clock_source: Object


func _ready() -> void:
	_build_ui()


func set_vehicle(vehicle: VehicleController) -> void:
	_vehicle = vehicle
	if _vehicle != null and _vehicle.config != null:
		_vehicle_label.text = "%s  ·  %s" % [_vehicle.config.display_name, _vehicle.config.category]


func set_clock_source(source: Object) -> void:
	_clock_source = source
	_clock_label.visible = source != null


func set_drift_scorer(scorer: DriftScorer) -> void:
	_scorer = scorer
	scorer.chain_updated.connect(_on_drift_updated)
	scorer.chain_banked.connect(_on_drift_banked)
	scorer.chain_lost.connect(_on_drift_lost)
	_update_drift_total()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"toggle_debug"):
		_debug_panel.visible = not _debug_panel.visible
	elif event.is_action_pressed(&"toggle_help"):
		_help_panel.visible = not _help_panel.visible


func _process(_delta: float) -> void:
	if _vehicle == null or not is_instance_valid(_vehicle) or _vehicle.drivetrain == null:
		return
	var config := _vehicle.config
	_tachometer.set_values(_vehicle.get_rpm(), config.max_rpm,
		config.max_rpm * config.upshift_rpm_ratio, _vehicle.speed_kmh, _vehicle.get_gear_label())

	var esc_text := "OFF"
	if _vehicle.esc_enabled:
		esc_text = "ATIVO" if _vehicle.stability_control.active else "ON"
	_assists_label.text = "%s   ABS %s   TCS %s   ESC %s   ·   Gráficos %s   %d FPS" % [
		"AUTOMÁTICO" if _vehicle.automatic_transmission else "MANUAL",
		"ON" if _vehicle.abs_enabled else "OFF",
		"ON" if _vehicle.tcs_enabled else "OFF",
		esc_text,
		GraphicsManager.get_instance().get_preset_name(),
		Engine.get_frames_per_second(),
	]
	if _clock_source != null and is_instance_valid(_clock_source):
		_clock_label.text = String(_clock_source.call(&"get_clock_text"))
	if _scorer != null and _drift_box.visible:
		_drift_grace_bar.value = _scorer.get_grace_ratio()

	if _debug_panel.visible:
		_debug_label.text = _build_debug_text()


func _build_debug_text() -> String:
	var drivetrain := _vehicle.drivetrain
	var lines: PackedStringArray = []
	lines.append("TELEMETRIA")
	lines.append("RPM %5d   torque motor %6.1f N·m   rodas %7.1f N·m" % [
		int(drivetrain.rpm), drivetrain.engine_torque, drivetrain.output_torque])
	lines.append("acel %.2f  freio %.2f  freio de mão %.2f  embreagem %s" % [
		_vehicle.throttle_applied, _vehicle.brake_applied, _vehicle.handbrake_applied,
		"fechada" if drivetrain.clutch_engaged else "aberta"])
	lines.append("deriva do carro %5.1f°   esterço %5.1f°" % [
		rad_to_deg(_vehicle.body_slip_angle), rad_to_deg(_vehicle.steer_angle)])
	lines.append("")
	lines.append("RODA  CARGA(N)  COMPR  α(°)    SR     SUPERFÍCIE  ESTADO")
	var names := ["FL", "FR", "RL", "RR"]
	var ordered: Array[RaycastWheel] = [_vehicle.front_left, _vehicle.front_right,
		_vehicle.rear_left, _vehicle.rear_right]
	for i in ordered.size():
		var wheel := ordered[i]
		var state := "—"
		if not wheel.in_contact:
			state = "NO AR"
		elif wheel.is_locked:
			state = "TRAVADA"
		elif wheel.is_wheelspinning:
			state = "PATINANDO"
		elif wheel.is_sliding:
			state = "DESLIZANDO"
		lines.append("%-4s  %8.0f  %5.3f  %6.1f  %5.2f  %-10s  %s" % [
			names[i], wheel.tire_load, wheel.compression, rad_to_deg(wheel.slip_angle),
			wheel.slip_ratio, String(wheel.surface), state])
	return "\n".join(lines)


# ---------------------------------------------------------------------------
# Construção da interface
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root := Control.new()
	root.name = "Root"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	# Conta-giros (canto inferior direito).
	_tachometer = Tachometer.new()
	_tachometer.name = "Tachometer"
	_tachometer.anchor_left = 1.0
	_tachometer.anchor_top = 1.0
	_tachometer.anchor_right = 1.0
	_tachometer.anchor_bottom = 1.0
	_tachometer.offset_left = -300.0 - MARGIN
	_tachometer.offset_top = -300.0 - MARGIN
	_tachometer.offset_right = -MARGIN
	_tachometer.offset_bottom = -MARGIN
	root.add_child(_tachometer)

	# Informações do carro (canto inferior esquerdo).
	var info := VBoxContainer.new()
	info.name = "VehicleInfo"
	info.anchor_top = 1.0
	info.anchor_bottom = 1.0
	info.offset_left = MARGIN
	info.offset_right = MARGIN
	info.offset_top = -MARGIN
	info.offset_bottom = -MARGIN
	info.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(info)
	_clock_label = _make_label(30)
	_clock_label.visible = false
	info.add_child(_clock_label)
	_vehicle_label = _make_label(26)
	_assists_label = _make_label(16)
	_assists_label.modulate = Color(1, 1, 1, 0.8)
	info.add_child(_vehicle_label)
	info.add_child(_assists_label)

	# Ajuda de controles (canto superior esquerdo).
	_help_panel = _make_panel()
	_help_panel.name = "Help"
	_help_panel.position = Vector2(MARGIN, MARGIN)
	root.add_child(_help_panel)
	var help_label := _make_label(14)
	help_label.text = "\n".join(PackedStringArray([
		"W/S ou ↑/↓  acelerar / frear (segure S parado = ré)",
		"A/D ou ←/→  direção        ESPAÇO  freio de mão",
		"M  câmbio auto/manual      E / Q  subir / descer marcha",
		"B  ABS     T  controle de tração     G  controle de estabilidade",
		"C  câmera  (botão direito do mouse: orbitar)",
		"R  desvirar carro          BACKSPACE  voltar à largada",
		"TAB  ajustes do carro      F2  qualidade gráfica      , / .  hora -1 / +1",
		"1 / 2 / 3  trocar carro    F3  telemetria    F1  esconder ajuda",
	]))
	_help_panel.add_child(help_label)

	# Telemetria (canto superior direito).
	_debug_panel = _make_panel()
	_debug_panel.name = "Debug"
	_debug_panel.anchor_left = 1.0
	_debug_panel.anchor_right = 1.0
	_debug_panel.offset_left = -MARGIN
	_debug_panel.offset_right = -MARGIN
	_debug_panel.offset_top = MARGIN
	_debug_panel.offset_bottom = MARGIN
	_debug_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug_panel.visible = false
	root.add_child(_debug_panel)
	_debug_label = _make_label(13)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas", "DejaVu Sans Mono", "Courier New", "monospace"])
	_debug_label.add_theme_font_override("font", mono)
	_debug_panel.add_child(_debug_label)

	_build_drift_ui(root)


func _build_drift_ui(root: Control) -> void:
	var top := VBoxContainer.new()
	top.name = "Drift"
	top.anchor_left = 0.5
	top.anchor_right = 0.5
	top.offset_top = MARGIN
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)

	_drift_total_label = _make_label(15)
	_drift_total_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_total_label.modulate = Color(1, 1, 1, 0.75)
	top.add_child(_drift_total_label)

	_drift_box = VBoxContainer.new()
	_drift_box.visible = false
	_drift_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_drift_box)
	_drift_points_label = _make_label(44)
	_drift_points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_points_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
	_drift_box.add_child(_drift_points_label)
	_drift_detail_label = _make_label(18)
	_drift_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_box.add_child(_drift_detail_label)
	_drift_grace_bar = ProgressBar.new()
	_drift_grace_bar.custom_minimum_size = Vector2(260, 6)
	_drift_grace_bar.max_value = 1.0
	_drift_grace_bar.show_percentage = false
	_drift_grace_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.82, 0.25)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0, 0, 0, 0.4)
	_drift_grace_bar.add_theme_stylebox_override("fill", fill)
	_drift_grace_bar.add_theme_stylebox_override("background", background)
	_drift_box.add_child(_drift_grace_bar)

	_drift_result_label = _make_label(28)
	_drift_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_result_label.modulate.a = 0.0
	top.add_child(_drift_result_label)
	_update_drift_total()


func _on_drift_updated(points: int, multiplier: float, angle_deg: float) -> void:
	_drift_box.visible = true
	_drift_points_label.text = "DRIFT  %s" % _format_points(points)
	if angle_deg > 0.0:
		_drift_detail_label.text = "x%.1f    %d°" % [multiplier, int(angle_deg)]
	else:
		_drift_detail_label.text = "x%.1f    continue o combo!" % multiplier


func _on_drift_banked(points: int) -> void:
	_drift_box.visible = false
	_show_drift_result("+%s  GUARDADO" % _format_points(points), Color(0.45, 1.0, 0.5))
	_update_drift_total()


func _on_drift_lost(points: int, reason: String) -> void:
	_drift_box.visible = false
	_show_drift_result("-%s  PERDIDO (%s)" % [_format_points(points), reason], Color(1.0, 0.35, 0.3))


func _show_drift_result(text: String, color: Color) -> void:
	_drift_result_label.text = text
	_drift_result_label.add_theme_color_override("font_color", color)
	if _result_tween != null:
		_result_tween.kill()
	_drift_result_label.modulate.a = 1.0
	_result_tween = create_tween()
	_result_tween.tween_interval(1.6)
	_result_tween.tween_property(_drift_result_label, "modulate:a", 0.0, 0.8)


func _update_drift_total() -> void:
	if _drift_total_label == null:
		return
	var total := _scorer.total_points if _scorer != null else 0
	var best := _scorer.best_chain if _scorer != null else 0
	_drift_total_label.text = "Pontos de drift: %s   ·   Melhor combo: %s" % [
		_format_points(total), _format_points(best)]


## 12345 → "12.345" (separador brasileiro).
func _format_points(value: int) -> String:
	var digits := str(absi(value))
	var result := ""
	while digits.length() > 3:
		result = "." + digits.right(3) + result
		digits = digits.left(digits.length() - 3)
	return digits + result


func _make_label(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12.0)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel
