class_name VehicleConfig
extends Resource
## Parâmetros de um veículo. Apenas dados: nenhuma lógica de simulação aqui.
## Consumido por VehicleController, RaycastWheel e Drivetrain.
## Para criar um carro novo, duplique um .tres em res://resources/vehicles/.

enum DriveType { FWD, RWD, AWD }
enum DiffType { OPEN, LIMITED_SLIP, LOCKED }

@export_group("Identidade")
@export var id: StringName = &"vehicle"
@export var display_name: String = "Veículo"
@export var category: String = "Esportivo"
@export var paint_color: Color = Color(0.8, 0.1, 0.1)
@export var price: int = 0

@export_group("Modelo 3D")
## Cena do modelo (glb/gltf importado). Vazio = carro placeholder de caixas.
@export var visual_scene: PackedScene
## Escala aplicada ao modelo (use quando o arquivo vem em outra unidade).
@export var visual_scale: float = 1.0
## Nomes dos nós das rodas no modelo, na ordem FL, FR, RL, RR.
## Com o modelo, entre-eixos, bitola e raio passam a vir da geometria real.
@export var wheel_nodes: PackedStringArray = PackedStringArray()
## Pinças de freio (mesma ordem): esterçam e sobem com a roda, mas não giram.
@export var caliper_nodes: PackedStringArray = PackedStringArray()
@export var steering_wheel_node: String = ""
@export var brake_light_node: String = ""
@export var reverse_light_node: String = ""
@export var head_light_node: String = ""
## Materiais do modelo trocados pela pintura do jogo (cor = paint_color).
## Rodas nunca são pintadas.
@export var paint_materials: PackedStringArray = PackedStringArray()
## Nós do modelo que devem ficar ocultos (ex.: sombra falsa do Sketchfab).
@export var hidden_nodes: PackedStringArray = PackedStringArray()
## Crédito exigido pela licença do modelo (exibido nos créditos).
@export var model_credit: String = ""

@export_group("Som do motor")
## Número de cilindros: define a frequência de explosões da camada sintetizada.
@export var engine_cylinders: int = 4
## Giro em que a amostra gravada soa natural (pitch 1.0).
@export var engine_sample_rpm: float = 2600.0
## Caráter do motor: 0 = suave, 1 = áspero/agressivo.
@export_range(0.0, 1.0) var engine_roughness: float = 0.4

@export_group("Chassi")
## Massa total em kg.
@export var mass: float = 1350.0
## Fração do peso sobre o eixo dianteiro (0.52 = 52% na frente).
@export_range(0.3, 0.7, 0.01) var front_weight_ratio: float = 0.52
## Altura do centro de massa relativa à origem do corpo (m). Mais baixo = menos rolagem.
@export var center_of_mass_height: float = -0.1
## Distância entre eixos (m).
@export var wheelbase: float = 2.65
## Bitola: distância entre rodas esquerda/direita (m).
@export var track_width: float = 1.62
## Altura do ponto de fixação da suspensão relativa à origem do corpo (m).
@export var suspension_mount_height: float = 0.0
@export var angular_damping: float = 0.2

@export_group("Motor")
@export var idle_rpm: float = 900.0
## Corte de giro (limitador).
@export var max_rpm: float = 7500.0
## Torque máximo em N·m.
@export var peak_torque: float = 420.0
@export var peak_torque_rpm: float = 5000.0
## Fração do torque máximo disponível em marcha lenta.
@export_range(0.1, 1.0) var idle_torque_ratio: float = 0.55
## Fração do torque máximo disponível no limitador.
@export_range(0.1, 1.0) var redline_torque_ratio: float = 0.78
## Freio-motor máximo (N·m) com acelerador solto.
@export var engine_brake_torque: float = 70.0
## Inércia rotacional do motor (kg·m²). Afeta a velocidade de subida de giro ao patinar.
@export var engine_inertia: float = 0.22
## Giro mantido pela embreagem patinando em arrancadas.
@export var launch_rpm: float = 3000.0

@export_group("Transmissão")
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.1, 2.15, 1.6, 1.25, 1.0, 0.82])
@export var reverse_ratio: float = 3.2
@export var final_drive: float = 3.7
@export_range(0.5, 1.0) var drivetrain_efficiency: float = 0.88
## Duração da troca de marcha (s) — sem torque nesse intervalo.
@export var shift_time: float = 0.18
@export_range(0.5, 1.0) var upshift_rpm_ratio: float = 0.94
@export_range(0.2, 0.8) var downshift_rpm_ratio: float = 0.52

@export_group("Tração")
@export var drive_type: DriveType = DriveType.RWD
## Fração do torque enviada ao eixo dianteiro (somente AWD).
@export_range(0.0, 1.0) var awd_front_torque: float = 0.4
@export var differential: DiffType = DiffType.LIMITED_SLIP
## Bloqueio do diferencial autoblocante (0 = aberto, 1 = travado).
@export_range(0.0, 1.0) var diff_lock: float = 0.45

@export_group("Direção")
@export var max_steer_angle: float = 34.0
## Fração do ângulo máximo permitida em alta velocidade.
@export_range(0.1, 1.0) var high_speed_steer_ratio: float = 0.3
## Velocidade (m/s) em que a redução de esterço é total.
@export var steer_reduction_speed: float = 50.0
## Quanto o limite de esterço é liberado quando o carro está de lado (drift).
@export_range(0.0, 1.0) var countersteer_assist: float = 0.8

@export_group("Suspensão dianteira")
@export var front_suspension_length: float = 0.3
@export var front_spring_rate: float = 38000.0
@export var front_damper_bump: float = 2800.0
@export var front_damper_rebound: float = 3600.0
@export var front_anti_roll: float = 15000.0

@export_group("Suspensão traseira")
@export var rear_suspension_length: float = 0.3
@export var rear_spring_rate: float = 36000.0
@export var rear_damper_bump: float = 2700.0
@export var rear_damper_rebound: float = 3500.0
@export var rear_anti_roll: float = 11000.0

@export_group("Rodas e pneus")
@export var wheel_radius: float = 0.34
@export var wheel_width: float = 0.26
@export var wheel_inertia: float = 1.2
@export var front_tire_grip: float = 1.1
@export var rear_tire_grip: float = 1.1
## Ângulo de deriva (graus) com aderência lateral máxima.
@export var lateral_peak_angle_deg: float = 8.0
## Fator de forma "C" da curva de Pacejka. Maior = queda mais acentuada após o pico.
@export_range(1.05, 1.9) var tire_shape: float = 1.45
## Aderência dinâmica (deslizando) relativa à estática.
@export_range(0.4, 1.0) var tire_kinetic_ratio: float = 0.85
## Multiplicador de aderência em terra/grama/cascalho (rally > 1).
@export var loose_surface_factor: float = 0.9

@export_group("Freios")
## Torque de frenagem total (N·m) somando as quatro rodas.
@export var max_brake_torque: float = 5200.0
@export_range(0.3, 0.8) var brake_bias_front: float = 0.64
## Torque por roda traseira do freio de mão (N·m).
@export var handbrake_torque: float = 3000.0

@export_group("Aerodinâmica")
## 0.5·ρ·Cd·A agregado. Força = coef · v².
@export var drag_coefficient: float = 0.42
## Downforce = coef · v² (N).
@export var downforce_coefficient: float = 0.5
@export_range(0.0, 1.0) var downforce_front_ratio: float = 0.45


func is_axle_driven(front: bool) -> bool:
	match drive_type:
		DriveType.FWD:
			return front
		DriveType.RWD:
			return not front
	return true


func get_gear_count() -> int:
	return gear_ratios.size()
