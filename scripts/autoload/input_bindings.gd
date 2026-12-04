extends Node
## Registra as ações de entrada em tempo de execução (teclado, mouse e controle).
## Mantém o project.godot limpo e facilita um futuro menu de remapeamento.
## Teclas usam physical_keycode → funcionam igual em teclados ABNT2 e US.

const DEFAULT_DEADZONE := 0.12

const KEYS := {
	&"accelerate": [KEY_W, KEY_UP],
	&"brake": [KEY_S, KEY_DOWN],
	&"steer_left": [KEY_A, KEY_LEFT],
	&"steer_right": [KEY_D, KEY_RIGHT],
	&"handbrake": [KEY_SPACE],
	&"shift_up": [KEY_E],
	&"shift_down": [KEY_Q],
	&"toggle_transmission": [KEY_M],
	&"toggle_abs": [KEY_B],
	&"toggle_tcs": [KEY_T],
	&"toggle_esc": [KEY_G],
	&"toggle_tuning": [KEY_TAB],
	&"camera_next": [KEY_C],
	&"reset_vehicle": [KEY_R],
	&"respawn_start": [KEY_BACKSPACE],
	&"toggle_debug": [KEY_F3],
	&"toggle_help": [KEY_F1],
	&"cycle_graphics": [KEY_F2],
	&"time_forward": [KEY_PERIOD],
	&"time_back": [KEY_COMMA],
	&"vehicle_1": [KEY_1],
	&"vehicle_2": [KEY_2],
	&"vehicle_3": [KEY_3],
	&"camera_left": [],
	&"camera_right": [],
	&"camera_up": [],
	&"camera_down": [],
	&"camera_orbit": [],
}

const JOY_BUTTONS := {
	&"handbrake": [JOY_BUTTON_A],
	&"shift_up": [JOY_BUTTON_B],
	&"shift_down": [JOY_BUTTON_X],
	&"camera_next": [JOY_BUTTON_Y],
	&"reset_vehicle": [JOY_BUTTON_BACK],
	&"toggle_transmission": [JOY_BUTTON_LEFT_STICK],
	&"toggle_tuning": [JOY_BUTTON_START],
}

## [eixo, direção]
const JOY_AXES := {
	&"accelerate": [[JOY_AXIS_TRIGGER_RIGHT, 1.0]],
	&"brake": [[JOY_AXIS_TRIGGER_LEFT, 1.0]],
	&"steer_left": [[JOY_AXIS_LEFT_X, -1.0]],
	&"steer_right": [[JOY_AXIS_LEFT_X, 1.0]],
	&"camera_left": [[JOY_AXIS_RIGHT_X, -1.0]],
	&"camera_right": [[JOY_AXIS_RIGHT_X, 1.0]],
	&"camera_up": [[JOY_AXIS_RIGHT_Y, -1.0]],
	&"camera_down": [[JOY_AXIS_RIGHT_Y, 1.0]],
}

const MOUSE_BUTTONS := {
	&"camera_orbit": [MOUSE_BUTTON_RIGHT],
}


func _enter_tree() -> void:
	for action: StringName in KEYS:
		_ensure_action(action)
		for keycode: int in KEYS[action]:
			var key_event := InputEventKey.new()
			key_event.physical_keycode = keycode as Key
			InputMap.action_add_event(action, key_event)

	for action: StringName in JOY_BUTTONS:
		_ensure_action(action)
		for button: int in JOY_BUTTONS[action]:
			var button_event := InputEventJoypadButton.new()
			button_event.button_index = button as JoyButton
			InputMap.action_add_event(action, button_event)

	for action: StringName in JOY_AXES:
		_ensure_action(action)
		for axis_def: Array in JOY_AXES[action]:
			var motion_event := InputEventJoypadMotion.new()
			motion_event.axis = int(axis_def[0]) as JoyAxis
			motion_event.axis_value = float(axis_def[1])
			InputMap.action_add_event(action, motion_event)

	for action: StringName in MOUSE_BUTTONS:
		_ensure_action(action)
		for button: int in MOUSE_BUTTONS[action]:
			var mouse_event := InputEventMouseButton.new()
			mouse_event.button_index = button as MouseButton
			InputMap.action_add_event(action, mouse_event)


func _ensure_action(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEFAULT_DEADZONE)
