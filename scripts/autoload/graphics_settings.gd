class_name GraphicsManager
extends Node
## Presets de qualidade gráfica aplicados ao iniciar (autoload "GraphicsSettings").
## Detecta GPU integrada (Intel UHD/Iris, AMD Radeon Graphics de APU) e escolhe "Médio".
## F2 alterna entre os presets durante o jogo.
##
## Acesso: GraphicsManager.get_instance() — funciona também em scripts de teste (-s),
## onde a Godot não registra autoloads.

signal preset_changed(preset: Preset)

enum Preset { LOW, MEDIUM, HIGH }

const NAMES := ["Baixo", "Médio", "Alto"]
## Escala de renderização 3D (o FSR reconstrói até a resolução da janela).
const RENDER_SCALE := [0.6, 0.77, 1.0]
const SHADOW_ATLAS := [2048, 4096, 8192]
const SHADOW_DISTANCE := [120.0, 220.0, 400.0]
const MSAA := [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X]
const SSAO := [false, false, true]
const SOFT_SHADOWS := [
	RenderingServer.SHADOW_QUALITY_HARD,
	RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
]
## Multiplicador da densidade de vegetação próxima (grama e arbustos).
const VEGETATION_DENSITY := [0.35, 0.65, 1.0]

var current: Preset = Preset.HIGH

static var _instance: GraphicsManager


static func get_instance() -> GraphicsManager:
	if _instance == null:
		var tree := Engine.get_main_loop() as SceneTree
		var manager := GraphicsManager.new()
		manager.name = "GraphicsSettings"
		manager.current = manager._detect_preset()
		_instance = manager
		# Adiado: pode ser chamado enquanto outra cena está montando seus filhos.
		tree.root.add_child.call_deferred(manager)
	return _instance


func _enter_tree() -> void:
	_instance = self
	current = _detect_preset()


func _ready() -> void:
	apply(current)


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cycle_graphics"):
		apply(((current + 1) % Preset.size()) as Preset)


func apply(preset: Preset) -> void:
	current = preset
	var viewport := get_viewport()
	var scale := float(RENDER_SCALE[preset])
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = scale
	viewport.fsr_sharpness = 0.3
	viewport.msaa_3d = MSAA[preset]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if scale < 1.0 else Viewport.SCREEN_SPACE_AA_FXAA
	RenderingServer.directional_shadow_atlas_set_size(int(SHADOW_ATLAS[preset]), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(SOFT_SHADOWS[preset])
	preset_changed.emit(preset)


func get_preset_name() -> String:
	return NAMES[current]


func get_shadow_distance() -> float:
	return SHADOW_DISTANCE[current]


func is_ssao_enabled() -> bool:
	return SSAO[current]


func get_vegetation_density() -> float:
	return VEGETATION_DENSITY[current]


func _detect_preset() -> Preset:
	var adapter := RenderingServer.get_video_adapter_name().to_lower()
	var device_type := RenderingServer.get_video_adapter_type()
	if device_type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU \
			or adapter.contains("uhd") or adapter.contains("iris") or adapter.contains("intel(r) hd"):
		return Preset.MEDIUM
	if device_type == RenderingDevice.DEVICE_TYPE_CPU:
		return Preset.LOW
	return Preset.HIGH
