class_name ChaseCamera
extends Node3D
## Câmera de perseguição em 3ª pessoa (duas distâncias) e câmera de capô.
## - Segue a direção do carro com atraso suave (em drift, o carro "gira" na tela).
## - FOV aumenta com a velocidade; leve tremor em alta velocidade.
## - Mouse (botão direito) ou analógico direito orbitam; volta sozinha depois.
## - SpringArm3D evita atravessar o cenário.
## Atualiza em _process usando a transform interpolada do carro (render suave).

enum Mode { CHASE_FAR, CHASE_NEAR, HOOD }

const DISTANCES := [6.4, 4.6, 0.0]
const HEIGHTS := [1.4, 1.2, 0.0]
const PITCHES := [-0.16, -0.12, 0.0]
const BASE_FOVS := [70.0, 74.0, 78.0]
const HOOD_OFFSET := Vector3(0.0, 0.95, -0.25)

@export var target: VehicleController
@export var follow_sharpness: float = 5.0
@export var vertical_sharpness: float = 12.0
@export var fov_speed_boost: float = 16.0
## Velocidade (m/s) em que o aumento de FOV é total.
@export var fov_boost_speed: float = 75.0
@export var orbit_mouse_sensitivity: float = 0.005
@export var orbit_stick_speed: float = 2.5
@export var orbit_return_delay: float = 1.2
@export var shake_strength: float = 0.03

var mode: Mode = Mode.CHASE_FAR

var _yaw: float = 0.0
var _pivot_height: float = 0.0
var _orbit_yaw: float = 0.0
var _orbit_pitch: float = 0.0
var _orbit_idle: float = 0.0
var _fov: float = 70.0
var _time: float = 0.0

@onready var _arm: SpringArm3D = $SpringArm
@onready var _camera: Camera3D = $SpringArm/Camera


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.current = true
	_fov = BASE_FOVS[mode]
	if target != null:
		set_target(target)


func set_target(vehicle: VehicleController) -> void:
	if target != null and is_instance_valid(target) and target != vehicle:
		_arm.remove_excluded_object(target.get_rid())
	target = vehicle
	if target == null:
		return
	_arm.add_excluded_object(target.get_rid())
	snap_to_target()


func snap_to_target() -> void:
	if target == null:
		return
	var xform := target.global_transform
	_yaw = _heading_yaw(xform)
	_pivot_height = xform.origin.y
	_orbit_yaw = 0.0
	_orbit_pitch = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"camera_next"):
		mode = ((mode + 1) % Mode.size()) as Mode
		snap_to_target()
		return

	var motion := event as InputEventMouseMotion
	if motion != null and Input.is_action_pressed(&"camera_orbit"):
		_orbit_yaw -= motion.relative.x * orbit_mouse_sensitivity
		_orbit_pitch = clampf(_orbit_pitch - motion.relative.y * orbit_mouse_sensitivity, -0.6, 0.5)
		_orbit_idle = 0.0


func _process(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	_time += delta

	var xform := target.get_global_transform_interpolated()
	var speed := target.linear_velocity.length()

	_update_orbit(delta)
	if mode == Mode.HOOD:
		_update_hood(xform)
	else:
		_update_chase(xform, delta)
	_update_lens(speed, delta)


func _update_orbit(delta: float) -> void:
	var look := Input.get_vector(&"camera_left", &"camera_right", &"camera_up", &"camera_down")
	if look.length() > 0.1:
		_orbit_yaw -= look.x * orbit_stick_speed * delta
		_orbit_pitch = clampf(_orbit_pitch - look.y * orbit_stick_speed * delta, -0.6, 0.5)
		_orbit_idle = 0.0

	_orbit_idle += delta
	if _orbit_idle > orbit_return_delay and not Input.is_action_pressed(&"camera_orbit"):
		var t := 1.0 - exp(-3.0 * delta)
		_orbit_yaw = lerp_angle(_orbit_yaw, 0.0, t)
		_orbit_pitch = lerpf(_orbit_pitch, 0.0, t)


func _update_chase(xform: Transform3D, delta: float) -> void:
	_yaw = lerp_angle(_yaw, _heading_yaw(xform), 1.0 - exp(-follow_sharpness * delta))
	# Suaviza só a altura para absorver lombadas sem atrasar a câmera em alta velocidade.
	_pivot_height = lerpf(_pivot_height, xform.origin.y, 1.0 - exp(-vertical_sharpness * delta))

	var pivot := xform.origin
	pivot.y = _pivot_height + float(HEIGHTS[mode])
	global_position = pivot
	global_basis = Basis.from_euler(Vector3(float(PITCHES[mode]) + _orbit_pitch, _yaw + _orbit_yaw, 0.0))
	_arm.spring_length = float(DISTANCES[mode])


func _update_hood(xform: Transform3D) -> void:
	global_position = xform * HOOD_OFFSET
	global_basis = xform.basis.orthonormalized() * Basis.from_euler(Vector3(_orbit_pitch, _orbit_yaw, 0.0))
	_arm.spring_length = 0.0
	_yaw = _heading_yaw(xform)
	_pivot_height = xform.origin.y


func _update_lens(speed: float, delta: float) -> void:
	var boost := clampf(speed / fov_boost_speed, 0.0, 1.0)
	var target_fov := float(BASE_FOVS[mode]) + boost * boost * fov_speed_boost
	_fov = lerpf(_fov, target_fov, 1.0 - exp(-4.0 * delta))
	_camera.fov = _fov

	var shake := clampf((speed - 40.0) / 40.0, 0.0, 1.0) * shake_strength
	_camera.h_offset = (sin(_time * 37.0) + sin(_time * 23.0)) * 0.5 * shake
	_camera.v_offset = (cos(_time * 31.0) + sin(_time * 19.0)) * 0.5 * shake


## Ângulo Y tal que a frente do carro (-Z) aponte na direção atual, no plano horizontal.
func _heading_yaw(xform: Transform3D) -> float:
	var forward := -xform.basis.z
	return atan2(-forward.x, -forward.z)
