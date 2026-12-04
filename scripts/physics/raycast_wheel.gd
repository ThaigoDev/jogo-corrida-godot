class_name RaycastWheel
extends RayCast3D
## Uma roda simulada por raycast.
##
## Responsabilidades:
##  1. Suspensão: mola + amortecedor (compressão/retorno) + batente.
##  2. Pneu: força lateral (Pacejka simplificada) e longitudinal, limitadas pela
##     elipse de atrito; estados aderindo / patinando / travado.
##  3. Rotação da roda (usada pelo motor para calcular o RPM).
##  4. Visual placeholder (pneu, aro, raios) com giro, esterço e curso da suspensão.
##
## O VehicleController chama, em ordem, a cada tick:
##  update_suspension() → add_anti_roll_force() → apply_suspension_force() → apply_tire_forces()

enum Axle { FRONT, REAR }
enum WheelSide { LEFT, RIGHT }

const BUMP_STOP_START := 0.85
const BUMP_STOP_STIFFNESS := 8.0
## Abaixo desta velocidade (m/s) a força lateral migra para um modelo "estático" estável.
const LOW_SPEED_BLEND := 4.0
## Velocidade de deslizamento (m/s) abaixo da qual a patinagem termina.
const SPIN_EXIT_SLIP := 0.6
## Fração mínima de força lateral mantida mesmo com patinagem total.
const MIN_LATERAL_DURING_SPIN := 0.2
const MAX_SPIN := 450.0
## Fração da aderência restante que o controle de tração permite usar.
const TCS_MARGIN := 0.85

@export var axle: Axle = Axle.FRONT
@export var side: WheelSide = WheelSide.LEFT
## Opcional: modelo 3D da roda. Se vazio, um placeholder é gerado.
@export var custom_visual: Node3D

# --- Parâmetros (preenchidos em setup) ---
var radius: float = 0.34
var width: float = 0.26
var rest_length: float = 0.3
var spring_rate: float = 36000.0
var damper_bump: float = 2800.0
var damper_rebound: float = 3500.0
var tire_grip: float = 1.0
var tire_shape: float = 1.45
var lateral_peak_angle: float = 0.14
var kinetic_ratio: float = 0.85
var loose_surface_factor: float = 1.0
var wheel_inertia: float = 1.2
var is_steerable: bool = false
var is_driven: bool = false

# --- Entradas definidas pelo veículo a cada tick ---
var steer_angle: float = 0.0
var drive_torque: float = 0.0
var brake_torque: float = 0.0
var handbrake_engaged: bool = false
## Inércia do motor refletida nesta roda (depende da marcha).
var drive_inertia: float = 0.0
var abs_enabled: bool = true
var tcs_enabled: bool = true

# --- Estado (somente leitura para outros sistemas) ---
var in_contact: bool = false
var compression: float = 0.0
var suspension_force: float = 0.0
var tire_load: float = 0.0
var contact_point: Vector3 = Vector3.ZERO
var contact_normal: Vector3 = Vector3.UP
## Velocidade angular da roda (rad/s). Positiva = rolando para frente.
var spin: float = 0.0
var slip_angle: float = 0.0
var slip_ratio: float = 0.0
var longitudinal_force: float = 0.0
var lateral_force: float = 0.0
var is_wheelspinning: bool = false
var is_locked: bool = false
var is_sliding: bool = false
var surface: StringName = SurfaceTypes.DEFAULT
var surface_grip: float = 1.0

## Direção de rolagem da roda no plano do solo (para marcas de pneu).
var contact_forward: Vector3 = Vector3.FORWARD

var _vehicle: VehicleController
var _last_ground_speed: float = 0.0
var _lateral_b: float = 13.0
var _visual_root: Node3D
var _spinner: Node3D
var _spin_angle: float = 0.0


func setup(vehicle: VehicleController, config: VehicleConfig) -> void:
	_vehicle = vehicle
	radius = config.wheel_radius
	width = config.wheel_width
	refresh_parameters(config)
	collision_mask = 1
	exclude_parent = true
	# Atualizamos manualmente com force_raycast_update() para controlar a ordem.
	enabled = false

	_build_visual()
	reset_state()


## Relê suspensão, pneus e tração da config (usado pelo menu de ajuste em tempo real).
## Não mexe no raio/largura (que podem vir do modelo 3D) nem no visual.
func refresh_parameters(config: VehicleConfig) -> void:
	var front := axle == Axle.FRONT
	wheel_inertia = config.wheel_inertia
	rest_length = config.front_suspension_length if front else config.rear_suspension_length
	spring_rate = config.front_spring_rate if front else config.rear_spring_rate
	damper_bump = config.front_damper_bump if front else config.rear_damper_bump
	damper_rebound = config.front_damper_rebound if front else config.rear_damper_rebound
	tire_grip = config.front_tire_grip if front else config.rear_tire_grip
	tire_shape = maxf(config.tire_shape, 1.05)
	lateral_peak_angle = deg_to_rad(maxf(config.lateral_peak_angle_deg, 1.0))
	kinetic_ratio = config.tire_kinetic_ratio
	loose_surface_factor = config.loose_surface_factor
	is_steerable = front
	is_driven = config.is_axle_driven(front)
	# Pico da curva quando C·atan(B·α) = π/2  →  B = tan(π / 2C) / α_pico
	_lateral_b = tan(PI / (2.0 * tire_shape)) / lateral_peak_angle
	target_position = Vector3(0.0, -(rest_length + radius), 0.0)


## 0..1: quanto o pneu está derrapando/patinando/travado. Base de som, marcas e fumaça.
func get_slip_intensity() -> float:
	if not in_contact:
		return 0.0
	if is_locked:
		return 1.0
	var speed_factor := clampf(_last_ground_speed / 6.0, 0.0, 1.0)
	var lateral := clampf((absf(slip_angle) - lateral_peak_angle * 0.8) / 0.25, 0.0, 1.0)
	var longitudinal := clampf((absf(slip_ratio) - 0.15) / 0.6, 0.0, 1.0)
	if is_wheelspinning:
		# Patinando parado (burnout) também solta fumaça: não depende da velocidade.
		return maxf(longitudinal, lateral * speed_factor)
	return maxf(lateral, longitudinal) * speed_factor


## Troca o placeholder pela roda do modelo 3D e adota o raio/largura reais.
## spin_pivot gira com a roda; static_parts (pinças) só esterçam e sobem/descem.
func use_model_visual(spin_pivot: Node3D, static_parts: Array[Node3D],
		model_radius: float, model_width: float) -> void:
	radius = model_radius
	width = model_width
	target_position = Vector3(0.0, -(rest_length + radius), 0.0)
	for child in _spinner.get_children():
		child.queue_free()
	spin_pivot.reparent(_spinner, false)
	spin_pivot.transform = Transform3D.IDENTITY
	for part in static_parts:
		part.reparent(_visual_root, false)
		part.transform = Transform3D.IDENTITY


func reset_state() -> void:
	in_contact = false
	compression = 0.0
	suspension_force = 0.0
	tire_load = 0.0
	spin = 0.0
	slip_angle = 0.0
	slip_ratio = 0.0
	longitudinal_force = 0.0
	lateral_force = 0.0
	is_wheelspinning = false
	is_locked = false
	is_sliding = false
	drive_torque = 0.0
	brake_torque = 0.0


# ---------------------------------------------------------------------------
# Suspensão
# ---------------------------------------------------------------------------

func update_suspension(_delta: float) -> void:
	rotation.y = steer_angle if is_steerable else 0.0
	force_raycast_update()
	in_contact = is_colliding()

	if not in_contact:
		compression = 0.0
		suspension_force = 0.0
		tire_load = 0.0
		return

	contact_point = get_collision_point()
	contact_normal = get_collision_normal()
	_update_surface()

	var axis := global_basis.y
	var distance := (global_position - contact_point).dot(axis)
	var spring_length := clampf(distance - radius, 0.0, rest_length)
	compression = rest_length - spring_length

	var point_velocity := _vehicle.get_point_velocity(contact_point)
	var compress_speed := -point_velocity.dot(axis)
	var damping := damper_bump if compress_speed > 0.0 else damper_rebound

	var force := spring_rate * compression + damping * compress_speed

	var bump_start := rest_length * BUMP_STOP_START
	if compression > bump_start:
		force += (compression - bump_start) * spring_rate * BUMP_STOP_STIFFNESS
		force += maxf(compress_speed, 0.0) * damper_bump

	# A suspensão empurra, nunca puxa o carro para o chão.
	suspension_force = maxf(force, 0.0)


func add_anti_roll_force(force: float) -> void:
	if in_contact:
		suspension_force = maxf(suspension_force + force, 0.0)


func apply_suspension_force() -> void:
	if not in_contact:
		return
	tire_load = suspension_force
	_vehicle.apply_force(global_basis.y * suspension_force, contact_point - _vehicle.global_position)


# ---------------------------------------------------------------------------
# Pneu
# ---------------------------------------------------------------------------

func apply_tire_forces(delta: float) -> void:
	if not in_contact:
		_update_airborne(delta)
		_update_visual(delta)
		return

	var normal := contact_normal
	var heading := -global_basis.z
	var forward := (heading - normal * heading.dot(normal)).normalized()
	var right := forward.cross(normal).normalized()

	var velocity := _vehicle.get_point_velocity(contact_point)
	var v_long := velocity.dot(forward)
	var v_lat := velocity.dot(right)
	var ground_speed := Vector2(v_long, v_lat).length()
	_last_ground_speed = ground_speed
	contact_forward = forward

	var max_force := tire_load * tire_grip * surface_grip
	# Força necessária para zerar 1 m/s da "massa" desta roda em um tick.
	var stop_force := _vehicle.mass * 0.25 / delta

	# --- Lateral -------------------------------------------------------------
	slip_angle = atan2(v_lat, maxf(absf(v_long), 1.0))
	var lat_dynamic := -signf(slip_angle) * max_force * _lateral_curve(absf(slip_angle))
	var lat_static := clampf(-v_lat * stop_force * 0.5, -max_force, max_force)
	var fy := lerpf(lat_static, lat_dynamic, clampf(ground_speed / LOW_SPEED_BLEND, 0.0, 1.0))

	# --- Longitudinal --------------------------------------------------------
	var drive_force := drive_torque / radius
	var brake_force := brake_torque / radius
	if tcs_enabled and is_driven:
		# Controle de tração: só libera a força longitudinal que sobra na elipse
		# de atrito depois da demanda lateral, com margem — a traseira não escapa.
		var lateral_usage := clampf(absf(fy) / maxf(max_force, 0.001), 0.0, 1.0)
		var budget := max_force * sqrt(1.0 - lateral_usage * lateral_usage) * TCS_MARGIN
		drive_force = clampf(drive_force, -budget, budget)

	var brake_would_lock := brake_force > max_force and absf(v_long) > 1.0
	if abs_enabled and not handbrake_engaged:
		brake_force = minf(brake_force, max_force * 0.95)
		brake_would_lock = false

	var rolling := SurfaceTypes.get_rolling_resistance(surface) * tire_load
	var resist := brake_force + rolling
	var resist_force := -signf(v_long) * minf(resist, absf(v_long) * stop_force)

	is_locked = (handbrake_engaged or brake_would_lock) and ground_speed > 0.5
	var fx := 0.0

	if is_locked:
		# Pneu travado: atrito dinâmico opõe-se à velocidade total do contato.
		is_wheelspinning = false
		spin = 0.0
		var kinetic := minf(max_force * kinetic_ratio, ground_speed * stop_force)
		var inv_speed := 1.0 / maxf(ground_speed, 0.001)
		fx = -v_long * inv_speed * kinetic
		fy = -v_lat * inv_speed * kinetic
	elif is_wheelspinning:
		var slip_velocity := spin * radius - v_long
		var slip_sign := signf(slip_velocity)
		fx = slip_sign * max_force * kinetic_ratio
		var inertia := wheel_inertia + drive_inertia
		var brake_on_spin := brake_torque * signf(spin)
		spin += (drive_torque - fx * radius - brake_on_spin) / inertia * delta
		spin = clampf(spin, -MAX_SPIN, MAX_SPIN)
		var new_slip := spin * radius - v_long
		var crossed := signf(new_slip) != slip_sign
		if (crossed or absf(new_slip) < SPIN_EXIT_SLIP) and absf(drive_force) <= max_force:
			is_wheelspinning = false
			spin = v_long / radius
	else:
		fx = drive_force + resist_force
		spin = v_long / radius
		if is_driven and max_force > 0.0 and absf(drive_force) > max_force:
			is_wheelspinning = true
			spin += signf(drive_force) * SPIN_EXIT_SLIP * 1.5 / radius
			fx = signf(drive_force) * max_force * kinetic_ratio

	# --- Elipse de atrito ----------------------------------------------------
	if is_wheelspinning:
		var usage := clampf(absf(fx) / maxf(max_force, 0.001), 0.0, 1.0)
		var lateral_available := max_force * maxf(sqrt(1.0 - usage * usage), MIN_LATERAL_DURING_SPIN)
		fy = clampf(fy, -lateral_available, lateral_available)
	elif not is_locked:
		var total := sqrt(fx * fx + fy * fy)
		if total > max_force and total > 0.0:
			var scale_factor := max_force / total
			fx *= scale_factor
			fy *= scale_factor

	is_sliding = is_wheelspinning or is_locked \
		or (ground_speed > 3.0 and absf(slip_angle) > lateral_peak_angle * 1.5)
	slip_ratio = (spin * radius - v_long) / maxf(absf(v_long), 1.0)
	longitudinal_force = fx
	lateral_force = fy

	var tire_force := forward * fx + right * fy
	_vehicle.apply_force(tire_force, contact_point - _vehicle.global_position)
	_update_visual(delta)


func _lateral_curve(angle: float) -> float:
	return sin(tire_shape * atan(_lateral_b * angle))


func _update_airborne(delta: float) -> void:
	_last_ground_speed = 0.0
	is_wheelspinning = false
	is_locked = false
	is_sliding = false
	slip_angle = 0.0
	slip_ratio = 0.0
	longitudinal_force = 0.0
	lateral_force = 0.0
	if handbrake_engaged:
		spin = 0.0
		return
	var inertia := wheel_inertia + drive_inertia
	spin += drive_torque / inertia * delta
	spin = move_toward(spin, 0.0, (brake_torque / inertia + 2.0) * delta)
	spin = clampf(spin, -MAX_SPIN, MAX_SPIN)


func _update_surface() -> void:
	surface = SurfaceTypes.from_collider(get_collider(), contact_point, contact_normal)
	surface_grip = SurfaceTypes.get_grip(surface)
	if SurfaceTypes.is_loose(surface):
		surface_grip *= loose_surface_factor


# ---------------------------------------------------------------------------
# Visual
# ---------------------------------------------------------------------------

func _update_visual(delta: float) -> void:
	if _visual_root == null:
		return
	var spring_length := rest_length - compression if in_contact else rest_length
	_visual_root.position = Vector3(0.0, -spring_length, 0.0)
	_spin_angle = wrapf(_spin_angle - spin * delta, -PI, PI)
	_spinner.rotation = Vector3(_spin_angle, 0.0, 0.0)


func _build_visual() -> void:
	if _visual_root != null:
		_visual_root.queue_free()

	_visual_root = Node3D.new()
	_visual_root.name = "WheelVisual"
	add_child(_visual_root)
	_spinner = Node3D.new()
	_spinner.name = "Spinner"
	_visual_root.add_child(_spinner)

	if custom_visual != null:
		custom_visual.reparent(_spinner, false)
		return

	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = radius
	tire_mesh.bottom_radius = radius
	tire_mesh.height = width
	tire_mesh.radial_segments = 28
	tire_mesh.rings = 1
	_add_wheel_part(tire_mesh, _make_material(Color(0.06, 0.06, 0.065), 0.0, 0.92))

	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = radius * 0.62
	rim_mesh.bottom_radius = radius * 0.62
	rim_mesh.height = width + 0.02
	rim_mesh.radial_segments = 24
	rim_mesh.rings = 1
	var rim_material := _make_material(Color(0.72, 0.73, 0.76), 0.9, 0.28)
	_add_wheel_part(rim_mesh, rim_material)

	# Raios: deixam o giro da roda visível.
	var spoke_mesh := BoxMesh.new()
	spoke_mesh.size = Vector3(width + 0.04, radius * 1.15, 0.07)
	var spoke_material := _make_material(Color(0.2, 0.2, 0.22), 0.8, 0.35)
	for i in 3:
		var spoke := MeshInstance3D.new()
		spoke.mesh = spoke_mesh
		spoke.material_override = spoke_material
		spoke.rotation = Vector3(i * PI / 3.0, 0.0, 0.0)
		_spinner.add_child(spoke)


func _add_wheel_part(mesh: Mesh, material: Material) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	# Cilindros do Godot são verticais (eixo Y); giramos para o eixo X (eixo da roda).
	part.rotation = Vector3(0.0, 0.0, PI * 0.5)
	_spinner.add_child(part)


func _make_material(color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material
