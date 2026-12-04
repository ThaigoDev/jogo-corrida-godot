class_name VehicleVisual
extends Node3D
## Carrega o modelo 3D de um carro (glTF/GLB) e o adapta à física.
##
## A partir das 4 rodas do modelo (nomes em VehicleConfig.wheel_nodes, ordem FL, FR, RL, RR):
##  - deduz a orientação (frente → -Z, esquerda → -X, cima → +Y) — funciona com qualquer
##    convenção de eixos do arquivo original;
##  - mede posição e raio de cada roda (a física usa essa geometria real);
##  - separa cada roda num pivô próprio para girar/esterçar/subir com a suspensão;
##  - controla luzes de freio/ré, faróis e o volante.

const LIGHT_OFF_ENERGY := 0.0
const BRAKE_LIGHT_ENERGY := 6.0
const TAIL_LIGHT_ENERGY := 0.6
const REVERSE_LIGHT_ENERGY := 4.0
const HEAD_LIGHT_ENERGY := 2.5
## Voltas do volante por radiano de esterço das rodas (relação de direção visual).
const STEERING_WHEEL_RATIO := 12.0


class WheelVisualData:
	## Pivô no centro da roda, alinhado aos eixos do carro (gira em X).
	var spin_pivot: Node3D
	## Peças que acompanham esterço e suspensão mas não giram (pinças de freio).
	var static_parts: Array[Node3D] = []
	## Centro da roda em coordenadas do veículo.
	var center: Vector3
	var radius: float
	var width: float


var wheels: Array[WheelVisualData] = []
## Caixa envolvente do modelo em coordenadas do veículo.
var body_aabb: AABB

var _config: VehicleConfig
var _model: Node3D
var _steering_pivot: Node3D
var _paint_material: StandardMaterial3D
var _brake_materials: Array[StandardMaterial3D] = []
var _reverse_materials: Array[StandardMaterial3D] = []
var _head_materials: Array[StandardMaterial3D] = []


## Retorna false se o modelo não pôde ser montado (o veículo usa o placeholder).
func build(config: VehicleConfig, wheel_center_height: float) -> bool:
	_config = config
	if config.visual_scene == null or config.wheel_nodes.size() != 4:
		return false

	_model = config.visual_scene.instantiate() as Node3D
	if _model == null:
		push_warning("VehicleVisual: visual_scene não é uma cena 3D.")
		return false
	add_child(_model)

	for node_name in config.hidden_nodes:
		var hidden := _model.find_child(node_name, true, false) as Node3D
		if hidden != null:
			hidden.visible = false

	# Centros das rodas no espaço do modelo (antes de qualquer correção).
	var wheel_nodes: Array[Node3D] = []
	var model_centers: Array[Vector3] = []
	var to_model := _model.global_transform.affine_inverse()
	for node_name in config.wheel_nodes:
		var node := _model.find_child(node_name, true, false) as Node3D
		if node == null:
			push_warning("VehicleVisual: roda '%s' não encontrada no modelo." % node_name)
			_model.queue_free()
			return false
		wheel_nodes.append(node)
		model_centers.append(to_model * _global_aabb(node).get_center())

	_align_model(model_centers, wheel_center_height)
	_extract_wheels(wheel_nodes)
	set_paint_color(config.paint_color)
	_setup_lights()
	_setup_steering_wheel()
	body_aabb = _local_aabb(_model)
	_setup_headlight_beams()
	return true


## Chamado a cada frame de física pelo veículo.
func update_state(braking: float, reversing: bool, steer_angle: float) -> void:
	var brake_energy := lerpf(TAIL_LIGHT_ENERGY, BRAKE_LIGHT_ENERGY, clampf(braking, 0.0, 1.0))
	for material in _brake_materials:
		material.emission_energy_multiplier = brake_energy
	for material in _reverse_materials:
		material.emission_energy_multiplier = REVERSE_LIGHT_ENERGY if reversing else LIGHT_OFF_ENERGY
	if _steering_pivot != null:
		_steering_pivot.rotation = Vector3(0.0, 0.0, steer_angle * STEERING_WHEEL_RATIO * 0.25)


# ---------------------------------------------------------------------------
# Alinhamento
# ---------------------------------------------------------------------------

func _align_model(centers: Array[Vector3], wheel_center_height: float) -> void:
	var front := (centers[0] + centers[1]) * 0.5
	var rear := (centers[2] + centers[3]) * 0.5
	var left := (centers[0] + centers[2]) * 0.5
	var right := (centers[1] + centers[3]) * 0.5

	var back_axis := (rear - front).normalized()
	var right_axis := (right - left).normalized()
	var up_axis := back_axis.cross(right_axis).normalized()
	right_axis = up_axis.cross(back_axis).normalized()
	# model_basis leva vetores do carro (X direita, Y cima, Z trás) para o espaço do modelo;
	# a inversa (transposta) faz o caminho contrário.
	var model_basis := Basis(right_axis, up_axis, back_axis)
	var to_vehicle := model_basis.transposed().scaled(Vector3.ONE * _config.visual_scale)

	var middle := Vector3.ZERO
	for center in centers:
		middle += center
	middle /= 4.0
	var offset := -(to_vehicle * middle) + Vector3(0.0, wheel_center_height, 0.0)
	_model.transform = Transform3D(to_vehicle, offset) * _model.transform


func _extract_wheels(wheel_nodes: Array[Node3D]) -> void:
	wheels.clear()
	for i in wheel_nodes.size():
		var node := wheel_nodes[i]
		var aabb := _local_aabb(node)
		var data := WheelVisualData.new()
		data.center = aabb.get_center()
		data.radius = maxf(aabb.size.y, aabb.size.z) * 0.5
		data.width = aabb.size.x

		data.spin_pivot = Node3D.new()
		data.spin_pivot.name = "WheelPivot%d" % i
		add_child(data.spin_pivot)
		data.spin_pivot.position = data.center
		node.reparent(data.spin_pivot, true)

		if i < _config.caliper_nodes.size():
			var caliper := _model.find_child(_config.caliper_nodes[i], true, false) as Node3D
			if caliper != null:
				var caliper_pivot := Node3D.new()
				caliper_pivot.name = "CaliperPivot%d" % i
				add_child(caliper_pivot)
				caliper_pivot.position = data.center
				caliper.reparent(caliper_pivot, true)
				data.static_parts.append(caliper_pivot)
		wheels.append(data)


# ---------------------------------------------------------------------------
# Pintura
# ---------------------------------------------------------------------------

## Pintura automotiva: base metálica + verniz (clearcoat). Também usada pela garagem.
func set_paint_color(color: Color) -> void:
	if _config.paint_materials.is_empty():
		return
	if _paint_material == null:
		_paint_material = StandardMaterial3D.new()
		_paint_material.resource_name = "VehiclePaint"
		_paint_material.metallic = 0.5
		_paint_material.metallic_specular = 0.6
		_paint_material.roughness = 0.24
		_paint_material.clearcoat_enabled = true
		_paint_material.clearcoat = 1.0
		_paint_material.clearcoat_roughness = 0.04
	_paint_material.albedo_color = color

	var wheel_roots: Array[Node] = []
	for data in wheels:
		wheel_roots.append(data.spin_pivot)
	for node: Node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if _is_inside_any(mesh_instance, wheel_roots):
			continue
		for surface in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.mesh.surface_get_material(surface)
			if material != null and _config.paint_materials.has(material.resource_name):
				mesh_instance.set_surface_override_material(surface, _paint_material)


func _is_inside_any(node: Node, roots: Array[Node]) -> bool:
	for root_node in roots:
		if root_node.is_ancestor_of(node):
			return true
	return false


# ---------------------------------------------------------------------------
# Luzes e volante
# ---------------------------------------------------------------------------

func _setup_lights() -> void:
	_brake_materials = _make_emissive(_config.brake_light_node, Color(1.0, 0.04, 0.02), TAIL_LIGHT_ENERGY)
	_reverse_materials = _make_emissive(_config.reverse_light_node, Color(1.0, 0.97, 0.9), LIGHT_OFF_ENERGY)
	_head_materials = _make_emissive(_config.head_light_node, Color(1.0, 0.95, 0.85), HEAD_LIGHT_ENERGY)


func _make_emissive(node_name: String, color: Color, energy: float) -> Array[StandardMaterial3D]:
	var materials: Array[StandardMaterial3D] = []
	if node_name.is_empty():
		return materials
	var root_node := _model.find_child(node_name, true, false)
	if root_node == null:
		return materials
	var meshes: Array[Node] = root_node.find_children("*", "MeshInstance3D", true, false)
	if root_node is MeshInstance3D:
		meshes.append(root_node)
	for node in meshes:
		var mesh_instance := node as MeshInstance3D
		for surface in mesh_instance.mesh.get_surface_count():
			var source := mesh_instance.get_active_material(surface) as StandardMaterial3D
			var material := source.duplicate() as StandardMaterial3D if source != null else StandardMaterial3D.new()
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = energy
			mesh_instance.set_surface_override_material(surface, material)
			materials.append(material)
	return materials


## Dois holofotes (sem sombra, baratos) na frente do carro. Ficam no grupo
## "night_lights": o ciclo dia/noite os liga ao escurecer.
func _setup_headlight_beams() -> void:
	var front := body_aabb.position.z
	var height := body_aabb.position.y + body_aabb.size.y * 0.35
	var spread := body_aabb.size.x * 0.32
	var source: Node = null
	if not _config.head_light_node.is_empty():
		source = _model.find_child(_config.head_light_node, true, false)
	if source != null:
		var box := _local_aabb(source)
		front = box.position.z
		height = box.get_center().y
		spread = box.size.x * 0.4
	for side: float in [-1.0, 1.0]:
		var beam := SpotLight3D.new()
		beam.name = "HeadlightBeam"
		beam.position = Vector3(spread * side, height, front - 0.1)
		beam.rotation.x = deg_to_rad(-6.0)
		beam.light_color = Color(1.0, 0.95, 0.85)
		beam.light_energy = 8.0
		beam.spot_range = 60.0
		beam.spot_angle = 28.0
		beam.spot_attenuation = 0.8
		beam.shadow_enabled = false
		beam.add_to_group(&"night_lights")
		beam.visible = DayNightCycle.is_night_now()
		add_child(beam)


func _setup_steering_wheel() -> void:
	if _config.steering_wheel_node.is_empty():
		return
	var steering := _model.find_child(_config.steering_wheel_node, true, false) as Node3D
	if steering == null:
		return
	_steering_pivot = Node3D.new()
	_steering_pivot.name = "SteeringPivot"
	add_child(_steering_pivot)
	_steering_pivot.position = _local_aabb(steering).get_center()
	steering.reparent(_steering_pivot, true)


# ---------------------------------------------------------------------------
# Utilidades de caixa envolvente
# ---------------------------------------------------------------------------

func _global_aabb(node: Node) -> AABB:
	var result := AABB()
	var first := true
	var meshes: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
	if node is MeshInstance3D:
		meshes.append(node)
	for item in meshes:
		var mesh_instance := item as MeshInstance3D
		if not mesh_instance.is_visible_in_tree():
			continue
		var box := mesh_instance.global_transform * mesh_instance.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


## Caixa em coordenadas deste nó (= coordenadas do veículo).
func _local_aabb(node: Node) -> AABB:
	return global_transform.affine_inverse() * _global_aabb(node)
