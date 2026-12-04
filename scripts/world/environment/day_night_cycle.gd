class_name DayNightCycle
extends WorldLighting
## Ciclo dia/noite sobre a iluminação base (WorldLighting).
##
## - O sol nasce a leste (+X), passa pelo norte (-Z, hemisfério sul) e se põe a oeste.
## - À noite a mesma luz direcional vira a lua (fraca, azulada, oposta ao sol).
## - Céu: shader sky_day_night (HDRI de dia, degradê + estrelas à noite, pôr do sol laranja).
## - Variável global de shader `night_amount` (0..1): janelas e postes acendem.
## - Nós no grupo "night_lights" (postes, faróis) ligam quando escurece.
##
## Hora: start_hour; 1 dia de jogo dura day_length_minutes minutos reais.
## Teclas: "." avança 1 h, "," volta 1 h.

signal night_changed(is_night: bool)

const SKY_SHADER := preload("res://shaders/sky_day_night.gdshader")
const NIGHT_LIGHTS_GROUP: StringName = &"night_lights"
const NIGHT_THRESHOLD := 0.45
const SKY_UPDATE_INTERVAL := 0.25

@export_range(0.0, 24.0) var start_hour: float = 10.0
@export var day_length_minutes: float = 24.0
@export var time_running: bool = true

var hour: float = 10.0
var night_amount: float = 0.0
var is_night: bool = false

## Cópia estática do nível de noite (ler a variável global de shader em jogo é caro).
static var _current_night_amount := 0.0

var _sky_material: ShaderMaterial
var _sky_timer := 0.0
var _day_fog_color: Color


func _ready() -> void:
	super._ready()
	hour = start_hour
	_day_fog_color = world_environment.environment.fog_light_color
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = SKY_SHADER
	_sky_material.set_shader_parameter("day_sky", sky_hdri)
	var sky := world_environment.environment.sky
	sky.sky_material = _sky_material
	# Reflexos/ambiente do céu recalculados aos poucos (barato em GPU integrada).
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	_update_lighting(true)


func _process(delta: float) -> void:
	if time_running:
		hour = fposmod(hour + delta / (day_length_minutes * 60.0) * 24.0, 24.0)
	_sky_timer -= delta
	var refresh_sky := _sky_timer <= 0.0
	if refresh_sky:
		_sky_timer = SKY_UPDATE_INTERVAL
	_update_lighting(refresh_sky)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"time_forward"):
		set_hour(hour + 1.0)
	elif event.is_action_pressed(&"time_back"):
		set_hour(hour - 1.0)


func set_hour(new_hour: float) -> void:
	hour = fposmod(new_hour, 24.0)
	_update_lighting(true)


func get_clock_text() -> String:
	var minutes := int(hour * 60.0) % (24 * 60)
	return "%02d:%02d" % [minutes / 60, minutes % 60]


## Direção PARA o sol (vetor unitário).
func get_sun_direction() -> Vector3:
	var angle := (hour - 6.0) / 12.0 * PI
	return Vector3(cos(angle), sin(angle) * 0.85, -sin(angle) * 0.45).normalized()


func _update_lighting(refresh_sky: bool) -> void:
	var to_sun := get_sun_direction()
	var height := to_sun.y
	var day_amount := smoothstep(-0.12, 0.15, height)
	var sunset_amount := clampf(1.0 - absf(height - 0.03) / 0.28, 0.0, 1.0) * smoothstep(-0.2, -0.05, height)
	night_amount = 1.0 - smoothstep(-0.15, 0.05, height)
	_current_night_amount = night_amount
	RenderingServer.global_shader_parameter_set(&"night_amount", night_amount)

	if height > -0.05:
		# Sol: quente perto do horizonte, branco ao meio-dia.
		sun.global_basis = Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.BACK)
		var warm := Color(1.0, 0.55, 0.3).lerp(sun_color, smoothstep(0.0, 0.4, height))
		sun.light_color = warm
		sun.light_energy = sun_energy * smoothstep(-0.05, 0.2, height)
	else:
		# Lua: luz fraca e azulada vinda do lado oposto.
		var to_moon := -to_sun
		sun.global_basis = Basis.looking_at(-to_moon, Vector3.UP if absf(to_moon.y) < 0.99 else Vector3.BACK)
		sun.light_color = Color(0.55, 0.65, 1.0)
		sun.light_energy = 0.3 * smoothstep(-0.05, -0.25, height)

	var env := world_environment.environment
	var night_fog := Color(0.03, 0.04, 0.07)
	var fog := night_fog.lerp(_day_fog_color, day_amount)
	env.fog_light_color = fog.lerp(Color(0.95, 0.6, 0.4), sunset_amount * 0.5)
	# Leve "adaptação do olho" à noite para a cena não ficar preta.
	env.tonemap_exposure = lerpf(exposure * 2.4, exposure, day_amount)

	if refresh_sky:
		_sky_material.set_shader_parameter("day_amount", day_amount)
		_sky_material.set_shader_parameter("sunset_amount", sunset_amount)
		_sky_material.set_shader_parameter("sun_direction", to_sun)
		_sky_material.set_shader_parameter("sky_energy", sky_energy)

	var now_night := night_amount > NIGHT_THRESHOLD
	if now_night != is_night:
		is_night = now_night
		for node: Node in get_tree().get_nodes_in_group(NIGHT_LIGHTS_GROUP):
			(node as Node3D).visible = is_night
		night_changed.emit(is_night)


## Para quem cria luzes depois (ex.: carro trocado à noite): já nascem no estado certo.
static func is_night_now() -> bool:
	return _current_night_amount > NIGHT_THRESHOLD
