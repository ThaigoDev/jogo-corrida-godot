class_name WorldLighting
extends Node3D
## Céu, sol e pós-processamento (Forward+). Na Fase 3 evolui para o ciclo dia/noite:
## basta animar sun_pitch_degrees e as cores do céu/neblina.

@export_range(-90.0, 0.0) var sun_pitch_degrees: float = -48.0
@export var sun_yaw_degrees: float = -35.0
@export var sun_energy: float = 1.0
@export var exposure: float = 0.9
@export var sun_color: Color = Color(1.0, 0.96, 0.9)
@export var sky_top_color: Color = Color(0.2, 0.4, 0.75)
@export var sky_horizon_color: Color = Color(0.68, 0.78, 0.88)
@export var fog_density: float = 0.0011
## Céu HDRI (Poly Haven). Vazio = céu procedural.
@export var sky_hdri: Texture2D = preload("res://assets/environments/sky/kloofendal_48d_partly_cloudy_puresky.hdr")
@export var sky_energy: float = 1.0
## SDFGI: iluminação global dinâmica. Desligado por padrão: nesta pista plana e
## extensa ele superexpõe superfícies próximas e é caro em GPUs integradas.
## A estratégia de GI será revista no mundo aberto (Fase 3).
@export var use_sdfgi: bool = false

var sun: DirectionalLight3D
var world_environment: WorldEnvironment


func _ready() -> void:
	_create_environment()
	_create_sun()
	GraphicsManager.get_instance().preset_changed.connect(_apply_quality.unbind(1))
	_apply_quality()


## Ajustes que dependem do preset de qualidade (F2).
func _apply_quality() -> void:
	world_environment.environment.ssao_enabled = GraphicsManager.get_instance().is_ssao_enabled()
	sun.directional_shadow_max_distance = GraphicsManager.get_instance().get_shadow_distance()
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS \
		if GraphicsManager.get_instance().current == GraphicsManager.Preset.HIGH \
		else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS


func _create_environment() -> void:
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	if sky_hdri != null:
		# Céu fotografado (HDRI): ilumina a cena e aparece nos reflexos da pintura.
		var panorama := PanoramaSkyMaterial.new()
		panorama.panorama = sky_hdri
		panorama.energy_multiplier = sky_energy
		sky.sky_material = panorama
	else:
		var sky_material := ProceduralSkyMaterial.new()
		sky_material.sky_top_color = sky_top_color
		sky_material.sky_horizon_color = sky_horizon_color
		sky_material.ground_horizon_color = sky_horizon_color
		sky_material.ground_bottom_color = Color(0.22, 0.24, 0.2)
		sky_material.sun_angle_max = 30.0
		sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.tonemap_exposure = exposure

	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.6

	env.sdfgi_enabled = use_sdfgi
	env.sdfgi_use_occlusion = true

	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2

	env.fog_enabled = true
	env.fog_light_color = sky_horizon_color
	env.fog_density = fog_density
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.25

	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	env.adjustment_contrast = 1.05

	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = env
	add_child(world_environment)


func _create_sun() -> void:
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = sun_color
	sun.light_energy = sun_energy
	sun.light_angular_distance = 0.5
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 350.0
	sun.rotation_degrees = Vector3(sun_pitch_degrees, sun_yaw_degrees, 0.0)
	add_child(sun)
