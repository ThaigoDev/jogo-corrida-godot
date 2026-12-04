class_name DrivingSession
extends Node3D
## Base das cenas jogáveis (pista de testes, mundo aberto).
## Instancia o veículo e liga câmera, HUD, pontuação de drift e menu de ajustes;
## trata reset, respawn, queda para fora do mundo e troca de carro.
## É a única peça que conhece todos esses sistemas — eles não se conhecem entre si.
##
## Subclasses informam onde o carro nasce (get_spawn_transform) e podem preparar o
## mundo antes do spawn (_prepare_world).

signal vehicle_spawned(vehicle: VehicleController)

@export var vehicle_scene: PackedScene
@export var fall_reset_height: float = -40.0

var _vehicle: VehicleController
var _configs: Array[VehicleConfig] = []
var _current_index: int = 0
var _drift_scorer: DriftScorer

@onready var _camera: ChaseCamera = $ChaseCamera
@onready var _hud: DrivingHud = $DrivingHud
@onready var _tuning: TuningPanel = $TuningPanel


func _ready() -> void:
	_drift_scorer = DriftScorer.new()
	_drift_scorer.name = "DriftScorer"
	add_child(_drift_scorer)
	_hud.set_drift_scorer(_drift_scorer)

	_configs = VehicleCatalog.load_all()
	if vehicle_scene == null or _configs.is_empty():
		push_error("%s: vehicle_scene ou catálogo de veículos ausente." % name)
		return
	_prepare_world()
	_spawn_vehicle(0, get_spawn_transform())


## Onde o carro nasce e para onde volta com Backspace. Subclasses sobrescrevem.
func get_spawn_transform() -> Transform3D:
	return Transform3D(Basis(), Vector3.UP)


## Gancho para a subclasse montar o mundo antes do primeiro spawn.
func _prepare_world() -> void:
	pass


func get_vehicle() -> VehicleController:
	return _vehicle


func _physics_process(_delta: float) -> void:
	if _vehicle != null and _vehicle.global_position.y < fall_reset_height:
		_respawn(get_spawn_transform())


func _unhandled_input(event: InputEvent) -> void:
	if _vehicle == null:
		return
	if event.is_action_pressed(&"reset_vehicle"):
		_respawn(_vehicle.get_upright_transform())
		return
	if event.is_action_pressed(&"respawn_start"):
		_respawn(get_spawn_transform())
		return
	for i in _configs.size():
		var action := StringName("vehicle_%d" % (i + 1))
		if InputMap.has_action(action) and event.is_action_pressed(action):
			if i != _current_index:
				_switch_vehicle(i)
			return


func _respawn(target: Transform3D) -> void:
	_vehicle.reset_to(target)
	_camera.snap_to_target()


func _spawn_vehicle(index: int, spawn_transform: Transform3D) -> void:
	var vehicle := vehicle_scene.instantiate() as VehicleController
	vehicle.config = _configs[index]
	# A cena está na origem, então transform local == global.
	vehicle.transform = spawn_transform
	add_child(vehicle)
	vehicle.reset_physics_interpolation()
	_vehicle = vehicle
	_current_index = index
	_camera.set_target(vehicle)
	_hud.set_vehicle(vehicle)
	_drift_scorer.set_vehicle(vehicle)
	_tuning.set_vehicle(vehicle)
	vehicle_spawned.emit(vehicle)


func _switch_vehicle(index: int) -> void:
	var spawn := _vehicle.get_upright_transform(1.0)
	var old := _vehicle
	# Remove já da árvore para não colidir com o carro novo no mesmo tick.
	remove_child(old)
	_spawn_vehicle(index, spawn)
	old.queue_free()
