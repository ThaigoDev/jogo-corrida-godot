class_name VehicleController
extends RigidBody3D
## Orquestra a simulação de um veículo a cada tick de física:
## entrada → pedais/ré → direção → suspensão → estabilizadoras → powertrain
## → freios → pneus → aerodinâmica.
##
## Os dados vêm de `config` (VehicleConfig). Quem dirige é um VehicleInputSource
## filho (jogador ou IA); troque com set_input_source().

signal gear_changed(gear: int)
signal vehicle_reset()
## Batida detectada pela desaceleração brusca (0..1). Usado por som e pontuação.
signal impact(strength: float)

const PAINT_GROUP: StringName = &"vehicle_paint"
## Diferença de esterço entre roda interna e externa (geometria de Ackermann).
const ACKERMANN := 0.08
const REVERSE_ENGAGE_SPEED := 0.6
## Variação de velocidade (m/s) em um tick que conta como batida.
const IMPACT_DELTA_V := 2.2

@export var config: VehicleConfig
## Config de fábrica (o .tres). `config` é uma cópia que ajustes/upgrades alteram.
var base_config: VehicleConfig

var abs_enabled: bool = true
var tcs_enabled: bool = true
var automatic_transmission: bool = true
var stability_control := StabilityControl.new()
var esc_enabled: bool:
	get:
		return stability_control.enabled
	set(value):
		stability_control.enabled = value

var drivetrain: Drivetrain
var input_source: VehicleInputSource
var wheels: Array[RaycastWheel] = []
var front_left: RaycastWheel
var front_right: RaycastWheel
var rear_left: RaycastWheel
var rear_right: RaycastWheel

## Velocidade no eixo longitudinal do carro (m/s, negativa = ré).
var forward_speed: float = 0.0
var speed_kmh: float = 0.0
## Ângulo entre a direção do carro e a direção do movimento (rad).
var body_slip_angle: float = 0.0
var steer_angle: float = 0.0
var throttle_applied: float = 0.0
var brake_applied: float = 0.0
var handbrake_applied: float = 0.0
var wheels_in_contact: int = 0

## Modelo 3D (null quando o carro usa o placeholder de caixas).
var visual: VehicleVisual
var audio: VehicleAudio
var tire_effects: TireEffects

var _driven_wheels: Array[RaycastWheel] = []
var _paint_material: StandardMaterial3D
var _previous_velocity := Vector3.ZERO
var _impact_cooldown := 0.0


func _ready() -> void:
	if config == null:
		push_error("VehicleController '%s': nenhum VehicleConfig definido." % name)
		set_physics_process(false)
		return

	# Cópia própria: ajustes e upgrades deste carro não alteram o .tres original.
	base_config = config
	config = config.duplicate()
	_configure_body()
	_collect_wheels()
	if wheels.size() != 4 or not (front_left and front_right and rear_left and rear_right):
		push_error("VehicleController '%s': são necessárias 4 RaycastWheel (FL, FR, RL, RR)." % name)
		set_physics_process(false)
		return

	_position_wheels()
	var has_model := _build_model()
	for wheel in wheels:
		wheel.setup(self, config)
		if wheel.is_driven:
			_driven_wheels.append(wheel)
	if has_model:
		_attach_model_wheels()
	_update_center_of_mass()

	drivetrain = Drivetrain.new(config)
	drivetrain.gearbox.gear_changed.connect(_on_gear_changed)

	audio = VehicleAudio.new()
	audio.name = "Audio"
	add_child(audio)
	audio.setup(self)

	tire_effects = TireEffects.new()
	tire_effects.name = "TireEffects"
	add_child(tire_effects)
	tire_effects.setup(self)

	for child in get_children():
		if child is VehicleInputSource:
			input_source = child as VehicleInputSource
			break

	if not has_model:
		_apply_paint(config.paint_color)


func _physics_process(delta: float) -> void:
	if input_source != null:
		input_source.update_input(delta, self)

	_update_kinematics()
	_handle_manual_shifting()

	var pedals := _resolve_pedals()
	throttle_applied = pedals.x
	brake_applied = pedals.y
	handbrake_applied = input_source.handbrake if input_source != null else 0.0

	_update_steering()

	for wheel in wheels:
		wheel.update_suspension(delta)
	_apply_anti_roll(front_left, front_right, config.front_anti_roll)
	_apply_anti_roll(rear_left, rear_right, config.rear_anti_roll)
	wheels_in_contact = 0
	for wheel in wheels:
		wheel.apply_suspension_force()
		if wheel.in_contact:
			wheels_in_contact += 1

	stability_control.update(self)
	throttle_applied *= stability_control.throttle_limit

	_update_powertrain(delta)
	_update_brakes()

	for wheel in wheels:
		wheel.apply_tire_forces(delta)

	_apply_aerodynamics()
	_detect_impact(delta)

	if visual != null:
		visual.update_state(brake_applied, drivetrain.gearbox.gear == Gearbox.REVERSE, steer_angle)


# ---------------------------------------------------------------------------
# API pública
# ---------------------------------------------------------------------------

## Velocidade de um ponto do corpo em coordenadas globais.
func get_point_velocity(point: Vector3) -> Vector3:
	var center := global_transform * center_of_mass
	return linear_velocity + angular_velocity.cross(point - center)


func set_input_source(source: VehicleInputSource) -> void:
	input_source = source


func get_rpm() -> float:
	return drivetrain.rpm if drivetrain else 0.0


func get_gear_label() -> String:
	return drivetrain.gearbox.get_gear_label() if drivetrain else "N"


func set_paint_color(color: Color) -> void:
	if visual != null:
		visual.set_paint_color(color)
	else:
		_apply_paint(color)


func reset_to(target: Transform3D) -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = target
	reset_physics_interpolation()
	for wheel in wheels:
		wheel.reset_state()
	if drivetrain:
		drivetrain.reset()
	if input_source:
		input_source.reset()
	# Teletransporte zera a velocidade de uma vez: não pode contar como batida.
	_previous_velocity = Vector3.ZERO
	_impact_cooldown = 0.5
	vehicle_reset.emit()


## Reaplica a config (já alterada pelo menu de ajuste) às rodas e ao corpo.
func apply_tuning() -> void:
	for wheel in wheels:
		wheel.refresh_parameters(config)
	_driven_wheels.clear()
	for wheel in wheels:
		if wheel.is_driven:
			_driven_wheels.append(wheel)
	_update_center_of_mass()
	angular_damp = config.angular_damping


## Transform em pé, na posição atual, mantendo a direção horizontal.
func get_upright_transform(lift: float = 1.5) -> Transform3D:
	var heading := -global_basis.z
	heading.y = 0.0
	if heading.length_squared() < 0.01:
		heading = Vector3.FORWARD
	var upright := Basis.looking_at(heading.normalized(), Vector3.UP)
	return Transform3D(upright, global_position + Vector3.UP * lift)


func reset_upright() -> void:
	reset_to(get_upright_transform())


# ---------------------------------------------------------------------------
# Configuração
# ---------------------------------------------------------------------------

func _configure_body() -> void:
	mass = config.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	# O arrasto é calculado por nós; o amortecimento padrão do Godot limitaria a velocidade.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = config.angular_damping
	continuous_cd = true
	can_sleep = false
	var body_material := PhysicsMaterial.new()
	body_material.friction = 0.3
	body_material.bounce = 0.05
	physics_material_override = body_material


func _collect_wheels() -> void:
	for child in get_children():
		var wheel := child as RaycastWheel
		if wheel == null:
			continue
		wheels.append(wheel)
		var left := wheel.side == RaycastWheel.WheelSide.LEFT
		if wheel.axle == RaycastWheel.Axle.FRONT:
			if left:
				front_left = wheel
			else:
				front_right = wheel
		else:
			if left:
				rear_left = wheel
			else:
				rear_right = wheel


func _position_wheels() -> void:
	var half_track := config.track_width * 0.5
	var half_base := config.wheelbase * 0.5
	for wheel in wheels:
		var x := -half_track if wheel.side == RaycastWheel.WheelSide.LEFT else half_track
		var z := -half_base if wheel.axle == RaycastWheel.Axle.FRONT else half_base
		wheel.position = Vector3(x, config.suspension_mount_height, z)


## Centro de massa entre os eixos reais, conforme a % de peso dianteiro (frente = -Z).
func _update_center_of_mass() -> void:
	var front_z := (front_left.position.z + front_right.position.z) * 0.5
	var rear_z := (rear_left.position.z + rear_right.position.z) * 0.5
	var com_z := lerpf(rear_z, front_z, config.front_weight_ratio)
	center_of_mass = Vector3(0.0, config.center_of_mass_height, com_z)


## Carrega o modelo 3D. As rodas físicas passam para a posição das rodas do modelo
## e a colisão é ajustada ao tamanho real da carroceria.
func _build_model() -> bool:
	if config.visual_scene == null:
		return false
	visual = VehicleVisual.new()
	visual.name = "Model"
	add_child(visual)
	if not visual.build(config, _static_wheel_center_height()):
		visual.queue_free()
		visual = null
		return false

	var ordered: Array[RaycastWheel] = [front_left, front_right, rear_left, rear_right]
	for i in ordered.size():
		var center := visual.wheels[i].center
		ordered[i].position = Vector3(center.x, config.suspension_mount_height, center.z)

	var placeholder := get_node_or_null(^"Body") as Node3D
	if placeholder != null:
		placeholder.visible = false
	_fit_collision_to_model(visual.body_aabb)
	return true


func _attach_model_wheels() -> void:
	var ordered: Array[RaycastWheel] = [front_left, front_right, rear_left, rear_right]
	for i in ordered.size():
		var data := visual.wheels[i]
		ordered[i].use_model_visual(data.spin_pivot, data.static_parts, data.radius, data.width)


## Altura (no referencial do carro) do centro das rodas com o carro parado:
## ponto de fixação − (curso livre − compressão estática pelo peso).
func _static_wheel_center_height() -> float:
	var gravity := 9.81
	var front_load := config.mass * gravity * config.front_weight_ratio * 0.5
	var rear_load := config.mass * gravity * (1.0 - config.front_weight_ratio) * 0.5
	var front_sag := front_load / maxf(config.front_spring_rate, 1.0)
	var rear_sag := rear_load / maxf(config.rear_spring_rate, 1.0)
	var front_length := config.front_suspension_length - front_sag
	var rear_length := config.rear_suspension_length - rear_sag
	return config.suspension_mount_height - (front_length + rear_length) * 0.5


func _fit_collision_to_model(box: AABB) -> void:
	var lower := get_node_or_null(^"BodyCollision") as CollisionShape3D
	var upper := get_node_or_null(^"CabinCollision") as CollisionShape3D
	if lower == null or upper == null:
		return
	var bottom := box.position.y + 0.18
	var split := box.position.y + box.size.y * 0.6
	var lower_shape := BoxShape3D.new()
	lower_shape.size = Vector3(box.size.x * 0.96, split - bottom, box.size.z * 0.97)
	lower.shape = lower_shape
	lower.position = Vector3(box.get_center().x, (bottom + split) * 0.5, box.get_center().z)

	var top := box.end.y - 0.03
	var upper_shape := BoxShape3D.new()
	upper_shape.size = Vector3(box.size.x * 0.72, maxf(top - split, 0.1), box.size.z * 0.45)
	upper.shape = upper_shape
	upper.position = Vector3(box.get_center().x, (split + top) * 0.5, box.get_center().z)


func _apply_paint(color: Color) -> void:
	if _paint_material == null:
		_paint_material = StandardMaterial3D.new()
		_paint_material.metallic = 0.55
		_paint_material.roughness = 0.28
		_paint_material.clearcoat_enabled = true
		_paint_material.clearcoat = 1.0
		_paint_material.clearcoat_roughness = 0.08
	_paint_material.albedo_color = color
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		if node.is_in_group(PAINT_GROUP):
			(node as MeshInstance3D).material_override = _paint_material


# ---------------------------------------------------------------------------
# Simulação
# ---------------------------------------------------------------------------

func _update_kinematics() -> void:
	forward_speed = linear_velocity.dot(-global_basis.z)
	var speed := linear_velocity.length()
	speed_kmh = speed * 3.6
	if speed > 3.0:
		var side_speed := linear_velocity.dot(global_basis.x)
		body_slip_angle = atan2(side_speed, absf(forward_speed))
	else:
		body_slip_angle = 0.0


func _handle_manual_shifting() -> void:
	if input_source == null:
		return
	var wants_up := input_source.consume_shift_up()
	var wants_down := input_source.consume_shift_down()
	if automatic_transmission:
		return
	if wants_up:
		drivetrain.gearbox.shift_up()
	elif wants_down:
		drivetrain.gearbox.shift_down()


## Retorna (acelerador, freio). No automático, o freio parado engata a ré
## e, em ré, os pedais se invertem (padrão de jogos de corrida).
func _resolve_pedals() -> Vector2:
	var throttle := input_source.throttle if input_source != null else 0.0
	var brake := input_source.brake if input_source != null else 0.0
	if not automatic_transmission:
		return Vector2(throttle, brake)

	var gearbox := drivetrain.gearbox
	if gearbox.gear == Gearbox.REVERSE:
		if throttle > 0.1 and brake < 0.1 and forward_speed > -1.0:
			gearbox.set_gear_immediate(1)
			return Vector2(throttle, 0.0)
		return Vector2(brake, throttle)

	if gearbox.gear == Gearbox.NEUTRAL:
		gearbox.set_gear_immediate(1)

	if brake > 0.1 and throttle < 0.1 and absf(forward_speed) < REVERSE_ENGAGE_SPEED:
		gearbox.set_gear_immediate(Gearbox.REVERSE)
		return Vector2(brake, 0.0)

	return Vector2(throttle, brake)


func _update_steering() -> void:
	var input_steer := input_source.steering if input_source != null else 0.0
	var speed_factor := clampf(absf(forward_speed) / maxf(config.steer_reduction_speed, 1.0), 0.0, 1.0)
	var limit := lerpf(1.0, config.high_speed_steer_ratio, speed_factor)
	# Carro de lado: libera esterço para permitir contraesterço.
	var drift_amount := clampf((absf(body_slip_angle) - 0.08) / 0.35, 0.0, 1.0)
	limit = lerpf(limit, 1.0, drift_amount * config.countersteer_assist)

	# Positivo = esquerda (rotação anti-horária em Y vista de cima).
	steer_angle = -input_steer * deg_to_rad(config.max_steer_angle) * limit
	var inner_boost := 1.0 + ACKERMANN
	var outer_cut := 1.0 - ACKERMANN
	if steer_angle > 0.0:
		front_left.steer_angle = steer_angle * inner_boost
		front_right.steer_angle = steer_angle * outer_cut
	else:
		front_left.steer_angle = steer_angle * outer_cut
		front_right.steer_angle = steer_angle * inner_boost


func _apply_anti_roll(left: RaycastWheel, right: RaycastWheel, stiffness: float) -> void:
	var force := (left.compression - right.compression) * stiffness
	left.add_anti_roll_force(force)
	right.add_anti_roll_force(-force)


func _update_powertrain(delta: float) -> void:
	# Freio de mão puxado abre a embreagem (o motor gira livre).
	var clutch := handbrake_applied < 0.5
	var total_torque := drivetrain.update(delta, throttle_applied, clutch,
		automatic_transmission, wheels_in_contact > 0, _driven_wheels)
	drivetrain.distribute(total_torque, front_left, front_right, rear_left, rear_right)
	for wheel in wheels:
		wheel.abs_enabled = abs_enabled
		wheel.tcs_enabled = tcs_enabled


func _update_brakes() -> void:
	var total := brake_applied * config.max_brake_torque
	var front_each := total * config.brake_bias_front * 0.5
	var rear_each := total * (1.0 - config.brake_bias_front) * 0.5
	var handbrake_torque := handbrake_applied * config.handbrake_torque
	var handbrake_on := handbrake_applied > 0.5

	var esc := stability_control.wheel_brake
	front_left.brake_torque = front_each + esc[0]
	front_right.brake_torque = front_each + esc[1]
	front_left.handbrake_engaged = false
	front_right.handbrake_engaged = false
	rear_left.brake_torque = rear_each + handbrake_torque + esc[2]
	rear_right.brake_torque = rear_each + handbrake_torque + esc[3]
	rear_left.handbrake_engaged = handbrake_on
	rear_right.handbrake_engaged = handbrake_on


func _apply_aerodynamics() -> void:
	var velocity := linear_velocity
	var speed := velocity.length()
	if speed < 0.5:
		return
	apply_central_force(-velocity * speed * config.drag_coefficient)

	var downforce := config.downforce_coefficient * forward_speed * forward_speed
	var down := -global_basis.y
	var front_point := global_basis * Vector3(0.0, 0.0, -config.wheelbase * 0.5)
	var rear_point := global_basis * Vector3(0.0, 0.0, config.wheelbase * 0.5)
	apply_force(down * downforce * config.downforce_front_ratio, front_point)
	apply_force(down * downforce * (1.0 - config.downforce_front_ratio), rear_point)


func _detect_impact(delta: float) -> void:
	_impact_cooldown = maxf(_impact_cooldown - delta, 0.0)
	var delta_v := (linear_velocity - _previous_velocity).length()
	_previous_velocity = linear_velocity
	if _impact_cooldown <= 0.0 and delta_v > IMPACT_DELTA_V:
		_impact_cooldown = 0.25
		impact.emit(clampf(delta_v / 12.0, 0.2, 1.0))


func _on_gear_changed(gear: int) -> void:
	gear_changed.emit(gear)
