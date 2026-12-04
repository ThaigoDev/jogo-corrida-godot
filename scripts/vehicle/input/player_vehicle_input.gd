class_name PlayerVehicleInput
extends VehicleInputSource
## Lê teclado/controle e converte em comandos do veículo.
## No teclado a direção é suavizada (rampa), no controle analógico é quase direta.

@export var keyboard_steer_speed: float = 2.6
@export var keyboard_return_speed: float = 4.5
@export var analog_steer_speed: float = 10.0

var _vehicle: VehicleController
var _using_gamepad: bool = false


func update_input(delta: float, vehicle: VehicleController) -> void:
	_vehicle = vehicle
	throttle = Input.get_action_strength(&"accelerate")
	brake = Input.get_action_strength(&"brake")
	handbrake = Input.get_action_strength(&"handbrake")

	var target := Input.get_axis(&"steer_left", &"steer_right")
	var rate := keyboard_steer_speed
	if _using_gamepad:
		rate = analog_steer_speed
	elif is_zero_approx(target) or signf(target) != signf(steering):
		rate = keyboard_return_speed
	steering = move_toward(steering, target, rate * delta)


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion or event is InputEventJoypadButton:
		_using_gamepad = true
	elif event is InputEventKey:
		_using_gamepad = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"shift_up"):
		request_shift_up()
	elif event.is_action_pressed(&"shift_down"):
		request_shift_down()
	elif _vehicle == null:
		return
	elif event.is_action_pressed(&"toggle_abs"):
		_vehicle.abs_enabled = not _vehicle.abs_enabled
	elif event.is_action_pressed(&"toggle_tcs"):
		_vehicle.tcs_enabled = not _vehicle.tcs_enabled
	elif event.is_action_pressed(&"toggle_esc"):
		_vehicle.esc_enabled = not _vehicle.esc_enabled
	elif event.is_action_pressed(&"toggle_transmission"):
		_vehicle.automatic_transmission = not _vehicle.automatic_transmission
