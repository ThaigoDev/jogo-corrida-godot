class_name Tachometer
extends Control
## Conta-giros circular desenhado em _draw: arco de RPM, faixa vermelha,
## velocidade e marcha no centro, luz de troca.

const START_ANGLE := 2.3561945 # 135°
const END_ANGLE := 7.0685835 # 405° (passando pelo topo)
const ARC_WIDTH := 10.0

var rpm: float = 0.0
var max_rpm: float = 8000.0
var shift_rpm: float = 7000.0
var speed_kmh: float = 0.0
var gear_label: String = "N"

var _gauge_max: float = 8000.0


func _ready() -> void:
	custom_minimum_size = Vector2(280, 280)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_values(new_rpm: float, new_max_rpm: float, new_shift_rpm: float,
		new_speed_kmh: float, new_gear: String) -> void:
	rpm = new_rpm
	max_rpm = new_max_rpm
	shift_rpm = new_shift_rpm
	speed_kmh = new_speed_kmh
	gear_label = new_gear
	_gauge_max = ceilf((max_rpm + 500.0) / 1000.0) * 1000.0
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - 16.0
	var font := ThemeDB.fallback_font

	draw_circle(center, radius + 12.0, Color(0.0, 0.0, 0.0, 0.5))
	draw_arc(center, radius, START_ANGLE, END_ANGLE, 64, Color(1, 1, 1, 0.12), ARC_WIDTH, true)
	draw_arc(center, radius, _angle_for(max_rpm), END_ANGLE, 24, Color(0.9, 0.12, 0.08, 0.55), ARC_WIDTH, true)

	var rpm_color := Color(0.95, 0.95, 0.95)
	if rpm >= shift_rpm:
		rpm_color = Color(1.0, 0.25, 0.15)
	elif rpm >= shift_rpm * 0.85:
		rpm_color = Color(1.0, 0.75, 0.2)
	draw_arc(center, radius, START_ANGLE, _angle_for(rpm), 64, rpm_color, ARC_WIDTH, true)

	# Marcações a cada 1000 rpm.
	var steps := int(_gauge_max / 1000.0)
	for i in steps + 1:
		var angle := _angle_for(i * 1000.0)
		var direction := Vector2(cos(angle), sin(angle))
		var outer := center + direction * (radius - ARC_WIDTH)
		var inner := center + direction * (radius - ARC_WIDTH - 10.0)
		draw_line(inner, outer, Color(1, 1, 1, 0.7), 2.0, true)
		var label_pos := center + direction * (radius - ARC_WIDTH - 24.0)
		draw_string(font, label_pos + Vector2(-10, 6), str(i), HORIZONTAL_ALIGNMENT_CENTER, 20, 14, Color(1, 1, 1, 0.7))

	_draw_centered(font, "%d" % int(round(speed_kmh)), center + Vector2(0, 14), 58, Color.WHITE)
	_draw_centered(font, "km/h", center + Vector2(0, 38), 16, Color(1, 1, 1, 0.65))
	var gear_color := Color(1.0, 0.3, 0.2) if rpm >= shift_rpm else Color(1.0, 0.85, 0.3)
	_draw_centered(font, gear_label, center + Vector2(0, 92), 34, gear_color)
	_draw_centered(font, "x1000 rpm", center + Vector2(0, -40), 12, Color(1, 1, 1, 0.45))


func _draw_centered(font: Font, text: String, baseline: Vector2, font_size: int, color: Color) -> void:
	var width := 200.0
	draw_string(font, Vector2(baseline.x - width * 0.5, baseline.y), text,
		HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


func _angle_for(value: float) -> float:
	var t := clampf(value / maxf(_gauge_max, 1.0), 0.0, 1.0)
	return lerpf(START_ANGLE, END_ANGLE, t)
