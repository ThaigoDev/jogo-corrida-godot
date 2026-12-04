class_name TestTrackBuilder
extends Node3D
## Constrói proceduralmente a pista de testes da Fase 1:
##  - Circuito fechado (~2,6 km) com subida, crista, descida, grampo e retas.
##  - Skidpad circular (drift / limite de aderência).
##  - Área de terra com lombadas e montes (suspensão / tração em piso solto).
##  - Rampas, slalom de cones, pórtico de largada.
##  - Vegetação instanciada (MultiMesh) e montanhas no horizonte.
## Cada colisor declara sua superfície via meta "surface" (ver SurfaceTypes).

const ROAD_SHADER := preload("res://shaders/road_asphalt.gdshader")
const TERRAIN_SHADER := preload("res://shaders/terrain_ground.gdshader")
const ASPHALT_TEXTURE := "asphalt_02"
const GRASS_TEXTURE := "aerial_grass_rock"
const DIRT_TEXTURE := "dirt_aerial_02"
const BOULDER_SCENE := "res://assets/environments/boulder_01/boulder_01.gltf"

const ROAD_WIDTH := 12.0
const ROAD_STEP := 2.0
const ROAD_HEIGHT := 0.05
const EMBANKMENT_SLOPE := 1.6
const EMBANKMENT_DEPTH := 1.0
const GROUND_SIZE := 2400.0
const START_LINE_OFFSET := 30.0
const SPAWN_OFFSET := 8.0

const CIRCUIT_POINTS: Array[Vector3] = [
	Vector3(0, 0, 0),
	Vector3(0, 0, -200),
	Vector3(0, 0, -400),
	Vector3(50, 0, -510),
	Vector3(170, 3, -550),
	Vector3(290, 10, -500),
	Vector3(360, 17, -400),
	Vector3(320, 20, -290),
	Vector3(330, 10, -180),
	Vector3(410, 6, -110),
	Vector3(450, 3, 0),
	Vector3(400, 1, 110),
	Vector3(310, 0, 100),
	Vector3(260, 0, 170),
	Vector3(160, 0, 215),
	Vector3(60, 0, 180),
	Vector3(5, 0, 100),
]

const SKIDPAD_CENTER := Vector3(-150, 0, -160)
const SKIDPAD_RADIUS := 45.0
const DIRT_CENTER := Vector3(-170, 0, 90)
const DIRT_SIZE := Vector2(130, 200)
const RAMP_ORIGIN := Vector3(-70, 0, -380)
const SLALOM_START := Vector3(-45, 0, -30)
const SLALOM_COUNT := 10
const SLALOM_SPACING := 22.0

@export var tree_count: int = 900
@export var shrub_count: int = 2500
@export var grass_count: int = 9000
@export var rock_count: int = 14
@export var random_seed: int = 20261112

var circuit_curve: Curve3D

var _rng := RandomNumberGenerator.new()
var _grass_material: ShaderMaterial
var _dirt_material: ShaderMaterial
var _road_material: ShaderMaterial
var _concrete_material: StandardMaterial3D
var _cone_material: StandardMaterial3D
var _cone_mesh: CylinderMesh
var _cone_shape: CylinderShape3D


func _ready() -> void:
	_rng.seed = random_seed
	_create_materials()
	_build_ground()
	circuit_curve = _create_circuit_curve()
	_build_circuit()
	_build_start_gantry()
	_build_skidpad()
	_build_dirt_area()
	_build_ramps()
	_build_slalom()
	_build_vegetation()
	_build_rocks()
	_build_horizon_mountains()


## Posição de largada sobre a pista, apontando no sentido do circuito.
func get_start_transform() -> Transform3D:
	var frame := _frame_at(SPAWN_OFFSET)
	frame.origin += Vector3.UP * 1.0
	return frame


# ---------------------------------------------------------------------------
# Materiais
# ---------------------------------------------------------------------------

func _create_materials() -> void:
	_grass_material = ShaderMaterial.new()
	_grass_material.shader = TERRAIN_SHADER
	_assign_pbr_textures(_grass_material, GRASS_TEXTURE, 5.0)
	_grass_material.set_shader_parameter("tint", Color(0.92, 1.0, 0.85))

	_dirt_material = ShaderMaterial.new()
	_dirt_material.shader = TERRAIN_SHADER
	_assign_pbr_textures(_dirt_material, DIRT_TEXTURE, 4.0)
	_dirt_material.set_shader_parameter("color_a", Color(0.42, 0.29, 0.17))
	_dirt_material.set_shader_parameter("color_b", Color(0.55, 0.39, 0.22))
	_dirt_material.set_shader_parameter("soil_color", Color(0.33, 0.22, 0.13))
	_dirt_material.set_shader_parameter("macro_scale", 0.05)
	_dirt_material.set_shader_parameter("soil_amount", 0.6)

	_road_material = ShaderMaterial.new()
	_road_material.shader = ROAD_SHADER
	_road_material.set_shader_parameter("road_width", ROAD_WIDTH)
	_assign_pbr_textures(_road_material, ASPHALT_TEXTURE, 3.0)

	_concrete_material = StandardMaterial3D.new()
	_concrete_material.albedo_color = Color(0.62, 0.61, 0.58)
	_concrete_material.roughness = 0.85


## Liga albedo/normal/rugosidade de uma textura Poly Haven (pasta assets/textures/<id>/).
## Se os arquivos não existirem, o shader cai no modo procedural.
func _assign_pbr_textures(material: ShaderMaterial, texture_id: String, size_m: float) -> void:
	var base := "res://assets/textures/%s/%s" % [texture_id, texture_id]
	var albedo: Texture2D = null
	if ResourceLoader.exists(base + "_albedo.jpg"):
		albedo = load(base + "_albedo.jpg") as Texture2D
	if albedo == null:
		material.set_shader_parameter("use_textures", false)
		return
	material.set_shader_parameter("use_textures", true)
	material.set_shader_parameter("albedo_texture", albedo)
	material.set_shader_parameter("normal_texture", load(base + "_normal.jpg"))
	material.set_shader_parameter("roughness_texture", load(base + "_roughness.jpg"))
	material.set_shader_parameter("texture_size_m", size_m)

	_cone_material = StandardMaterial3D.new()
	_cone_material.albedo_color = Color(1.0, 0.38, 0.05)
	_cone_material.roughness = 0.6

	_cone_mesh = CylinderMesh.new()
	_cone_mesh.top_radius = 0.03
	_cone_mesh.bottom_radius = 0.18
	_cone_mesh.height = 0.55
	_cone_mesh.radial_segments = 12
	_cone_mesh.rings = 1

	_cone_shape = CylinderShape3D.new()
	_cone_shape.radius = 0.16
	_cone_shape.height = 0.55


# ---------------------------------------------------------------------------
# Chão e circuito
# ---------------------------------------------------------------------------

func _build_ground() -> void:
	var body := _create_body("Ground", &"grass")
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	_add_mesh(body, plane, _grass_material)

	var shape := BoxShape3D.new()
	shape.size = Vector3(GROUND_SIZE, 2.0, GROUND_SIZE)
	_add_shape(body, shape, Transform3D(Basis(), Vector3(0, -1, 0)))


func _create_circuit_curve() -> Curve3D:
	var curve := Curve3D.new()
	curve.bake_interval = 0.5
	var count := CIRCUIT_POINTS.size()
	# Catmull-Rom → Bézier: alça = (próximo - anterior) / 6.
	for i in count + 1:
		var index := i % count
		var previous := CIRCUIT_POINTS[(index - 1 + count) % count]
		var next := CIRCUIT_POINTS[(index + 1) % count]
		var handle := (next - previous) / 6.0
		curve.add_point(CIRCUIT_POINTS[index], -handle, handle)
	return curve


func _build_circuit() -> void:
	var frames := RoadMeshBuilder.sample_frames(circuit_curve, ROAD_STEP, true)

	var road_body := _create_body("CircuitRoad", &"asphalt")
	var road_mesh := RoadMeshBuilder.build_road_mesh(frames, ROAD_WIDTH, ROAD_HEIGHT)
	_add_mesh(road_body, road_mesh, _road_material)
	_add_trimesh_collision(road_body, road_mesh)

	var bank_body := _create_body("CircuitEmbankment", &"grass")
	var bank_mesh := RoadMeshBuilder.build_embankment_mesh(frames, ROAD_WIDTH, ROAD_HEIGHT,
		EMBANKMENT_SLOPE, EMBANKMENT_DEPTH)
	_add_mesh(bank_body, bank_mesh, _grass_material)
	_add_trimesh_collision(bank_body, bank_mesh)


func _build_start_gantry() -> void:
	var frame := _frame_at(START_LINE_OFFSET)
	var gantry := Node3D.new()
	gantry.name = "StartGantry"
	gantry.transform = frame
	add_child(gantry)

	# Faixa de largada (sem colisão).
	var line := MeshInstance3D.new()
	var line_mesh := BoxMesh.new()
	line_mesh.size = Vector3(ROAD_WIDTH, 0.02, 0.8)
	line.mesh = line_mesh
	var line_material := StandardMaterial3D.new()
	line_material.albedo_color = Color(0.95, 0.95, 0.95)
	line.material_override = line_material
	line.position = Vector3(0, ROAD_HEIGHT + 0.01, 0)
	gantry.add_child(line)

	var pillar_body := StaticBody3D.new()
	pillar_body.name = "Pillars"
	pillar_body.set_meta(&"surface", &"concrete")
	gantry.add_child(pillar_body)
	var pillar_x := ROAD_WIDTH * 0.5 + 1.5
	for x: float in [-pillar_x, pillar_x]:
		var pillar_mesh := BoxMesh.new()
		pillar_mesh.size = Vector3(0.7, 7.0, 0.7)
		var pillar := MeshInstance3D.new()
		pillar.mesh = pillar_mesh
		pillar.material_override = _concrete_material
		pillar.position = Vector3(x, 3.5, 0)
		pillar_body.add_child(pillar)
		var pillar_shape := BoxShape3D.new()
		pillar_shape.size = pillar_mesh.size
		var collision := CollisionShape3D.new()
		collision.shape = pillar_shape
		collision.position = pillar.position
		pillar_body.add_child(collision)

	var beam := MeshInstance3D.new()
	var beam_mesh := BoxMesh.new()
	beam_mesh.size = Vector3(pillar_x * 2.0 + 0.7, 1.2, 0.8)
	beam.mesh = beam_mesh
	var beam_material := StandardMaterial3D.new()
	beam_material.albedo_color = Color(0.0, 0.55, 0.25)
	beam_material.emission_enabled = true
	beam_material.emission = Color(0.0, 0.6, 0.3)
	beam_material.emission_energy_multiplier = 0.4
	beam.material_override = beam_material
	beam.position = Vector3(0, 6.6, 0)
	gantry.add_child(beam)


# ---------------------------------------------------------------------------
# Áreas de teste
# ---------------------------------------------------------------------------

func _build_skidpad() -> void:
	var body := _create_body("Skidpad", &"asphalt")
	body.position = SKIDPAD_CENTER
	var pad_mesh := CylinderMesh.new()
	pad_mesh.top_radius = SKIDPAD_RADIUS
	pad_mesh.bottom_radius = SKIDPAD_RADIUS
	pad_mesh.height = 0.1
	pad_mesh.radial_segments = 72
	pad_mesh.rings = 1
	var pad_material := StandardMaterial3D.new()
	pad_material.albedo_color = Color(0.11, 0.11, 0.12)
	pad_material.roughness = 0.85
	_add_mesh(body, pad_mesh, pad_material)
	var shape := CylinderShape3D.new()
	shape.radius = SKIDPAD_RADIUS
	shape.height = 0.1
	_add_shape(body, shape, Transform3D.IDENTITY)

	# Círculo pintado de referência (r = 30 m).
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 29.8
	ring_mesh.outer_radius = 30.2
	ring_mesh.rings = 96
	ring.mesh = ring_mesh
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.92, 0.92, 0.9)
	ring.material_override = paint
	ring.scale = Vector3(1.0, 0.08, 1.0)
	ring.position = Vector3(0, 0.05, 0)
	body.add_child(ring)

	for i in 12:
		var angle := TAU * float(i) / 12.0
		_create_cone(SKIDPAD_CENTER + Vector3(cos(angle), 0, sin(angle)) * 20.0 + Vector3.UP * 0.05)


func _build_dirt_area() -> void:
	var body := _create_body("DirtArea", &"dirt")
	body.position = DIRT_CENTER
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(DIRT_SIZE.x, 0.1, DIRT_SIZE.y)
	_add_mesh(body, box_mesh, _dirt_material)
	var shape := BoxShape3D.new()
	shape.size = box_mesh.size
	_add_shape(body, shape, Transform3D.IDENTITY)

	# Lombadas transversais.
	var bump_length := DIRT_SIZE.x * 0.6
	for i in 6:
		var z := -DIRT_SIZE.y * 0.4 + float(i) * 14.0
		var bump_mesh := CylinderMesh.new()
		bump_mesh.top_radius = 0.35
		bump_mesh.bottom_radius = 0.35
		bump_mesh.height = bump_length
		var bump_shape := CylinderShape3D.new()
		bump_shape.radius = 0.35
		bump_shape.height = bump_length
		var xform := Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(-DIRT_SIZE.x * 0.15, -0.1, z))
		_add_mesh(body, bump_mesh, _dirt_material, xform)
		_add_shape(body, bump_shape, xform)

	# Montes (saltos suaves).
	var mounds: Array[Vector3] = [Vector3(35, 0, -40), Vector3(-30, 0, 20), Vector3(30, 0, 60), Vector3(-25, 0, 85)]
	for offset in mounds:
		var mound_mesh := SphereMesh.new()
		mound_mesh.radius = 8.0
		mound_mesh.height = 16.0
		var mound_shape := SphereShape3D.new()
		mound_shape.radius = 8.0
		var xform := Transform3D(Basis(), offset + Vector3(0, -6.6, 0))
		_add_mesh(body, mound_mesh, _dirt_material, xform)
		_add_shape(body, mound_shape, xform)


func _build_ramps() -> void:
	_create_ramp(RAMP_ORIGIN, Vector3(6.0, 1.0, 10.0), 10.0)
	_create_ramp(RAMP_ORIGIN + Vector3(-14, 0, 0), Vector3(8.0, 1.0, 16.0), 14.0)


## Rampa subindo no sentido -Z, com a borda de entrada rente ao chão.
func _create_ramp(origin: Vector3, size: Vector3, angle_degrees: float) -> void:
	var angle := deg_to_rad(angle_degrees)
	var half_length := size.z * 0.5
	var half_height := size.y * 0.5
	var center_y := half_length * sin(angle) - half_height * cos(angle)

	var body := _create_body("Ramp", &"concrete")
	body.position = origin + Vector3(0, center_y, 0)
	body.rotation = Vector3(angle, 0, 0)
	var mesh := BoxMesh.new()
	mesh.size = size
	_add_mesh(body, mesh, _concrete_material)
	var shape := BoxShape3D.new()
	shape.size = size
	_add_shape(body, shape, Transform3D.IDENTITY)


func _build_slalom() -> void:
	# Cones alinhados: o piloto ziguezagueia entre eles.
	for i in SLALOM_COUNT:
		_create_cone(SLALOM_START + Vector3(0.0, 0.05, -float(i) * SLALOM_SPACING))


func _create_cone(at_position: Vector3) -> void:
	var cone := RigidBody3D.new()
	cone.name = "Cone"
	cone.mass = 4.0
	cone.collision_layer = 4
	cone.collision_mask = 7
	cone.position = at_position + Vector3.UP * (_cone_mesh.height * 0.5 + 0.01)
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = _cone_mesh
	mesh_instance.material_override = _cone_material
	cone.add_child(mesh_instance)
	var collision := CollisionShape3D.new()
	collision.shape = _cone_shape
	cone.add_child(collision)
	add_child(cone)


# ---------------------------------------------------------------------------
# Vegetação e horizonte
# ---------------------------------------------------------------------------

func _build_vegetation() -> void:
	# Impostores de modelos Poly Haven (ver tools/impostor_baker.gd).
	var tree := ImpostorVegetation.load_species("island_tree_02", 1400.0, true, Color(0.92, 1.0, 0.9))
	var shrub := ImpostorVegetation.load_species("shrub_01", 260.0, false, Color(0.9, 1.0, 0.85), 0.03)
	var grass := ImpostorVegetation.load_species("grass_medium_01", 110.0, false, Color(0.85, 0.95, 0.75), 0.04)
	if tree != null:
		_scatter_species("Trees", tree, tree_count, 2.0, 3.2, 0.0, GROUND_SIZE * 0.45)
	var density := GraphicsManager.get_instance().get_vegetation_density()
	if shrub != null:
		_scatter_species("Shrubs", shrub, int(shrub_count * density), 0.8, 1.6, 0.0, 700.0)
	if grass != null:
		# Tufos de grama concentrados perto das áreas de direção, onde a câmera passa.
		_scatter_species("Grass", grass, int(grass_count * density), 0.35, 0.7, 0.0, 600.0)


func _scatter_species(node_name: String, species: ImpostorVegetation.Species, count: int,
		min_scale: float, max_scale: float, min_radius: float, max_radius: float) -> void:
	var transforms: Array[Transform3D] = []
	var colors := PackedColorArray()
	var attempts := 0
	var center := Vector3(225.0, 0.0, -170.0)
	while transforms.size() < count and attempts < count * 8:
		attempts += 1
		var angle := _rng.randf_range(0.0, TAU)
		var distance := sqrt(_rng.randf_range(min_radius * min_radius, max_radius * max_radius))
		var candidate := center + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		if absf(candidate.x) > GROUND_SIZE * 0.48 or absf(candidate.z) > GROUND_SIZE * 0.48:
			continue
		if not _is_free_for_vegetation(candidate):
			continue
		var s := _rng.randf_range(min_scale, max_scale)
		var plant_basis := Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(
			Vector3(s, s * _rng.randf_range(0.9, 1.15), s))
		transforms.append(Transform3D(plant_basis, candidate))
		var shade := _rng.randf_range(0.8, 1.08)
		colors.append(Color(shade * _rng.randf_range(0.94, 1.04), shade, shade * _rng.randf_range(0.9, 1.0)))
	ImpostorVegetation.build_chunks(self, node_name, species, transforms, colors)


func _is_free_for_vegetation(point: Vector3) -> bool:
	var closest := circuit_curve.get_closest_point(point)
	var flat_distance := Vector2(point.x - closest.x, point.z - closest.z).length()
	var clearance := ROAD_WIDTH * 0.5 + (closest.y + EMBANKMENT_DEPTH) * EMBANKMENT_SLOPE + 6.0
	if flat_distance < clearance:
		return false
	if Vector2(point.x - SKIDPAD_CENTER.x, point.z - SKIDPAD_CENTER.z).length() < SKIDPAD_RADIUS + 12.0:
		return false
	if _inside_rect(point, DIRT_CENTER, DIRT_SIZE + Vector2(20, 20)):
		return false
	if _inside_rect(point, RAMP_ORIGIN + Vector3(-7, 0, -40), Vector2(60, 120)):
		return false
	if _inside_rect(point, SLALOM_START + Vector3(0, 0, -110), Vector2(50, 280)):
		return false
	return true


func _inside_rect(point: Vector3, center: Vector3, size: Vector2) -> bool:
	return absf(point.x - center.x) < size.x * 0.5 and absf(point.z - center.z) < size.y * 0.5


## Pedras grandes (modelo fotogramétrico Poly Haven) com colisão simplificada.
## O LOD automático da importação reduz a malha com a distância.
func _build_rocks() -> void:
	if not ResourceLoader.exists(BOULDER_SCENE):
		return
	var boulder_scene := load(BOULDER_SCENE) as PackedScene
	var container := Node3D.new()
	container.name = "Rocks"
	add_child(container)
	var placed := 0
	var attempts := 0
	while placed < rock_count and attempts < rock_count * 20:
		attempts += 1
		# Perto do circuito (visíveis ao dirigir), mas fora da pista e dos taludes.
		var along := _rng.randf_range(0.0, circuit_curve.get_baked_length())
		var frame := _frame_at(along)
		var side := 1.0 if _rng.randf() > 0.5 else -1.0
		var offset := _rng.randf_range(16.0, 45.0) + frame.origin.y * EMBANKMENT_SLOPE
		var at := frame.origin + frame.basis.x * side * offset
		at.y = 0.0
		if not _is_free_for_vegetation(at):
			continue
		var s := _rng.randf_range(1.4, 3.2)
		var body := _create_body("Boulder", &"concrete")
		body.reparent(container)
		body.position = at + Vector3.UP * -0.15 * s
		body.rotation.y = _rng.randf_range(0.0, TAU)
		var rock := boulder_scene.instantiate() as Node3D
		rock.scale = Vector3.ONE * s
		body.add_child(rock)
		var shape := SphereShape3D.new()
		shape.radius = 0.62 * s
		_add_shape(body, shape, Transform3D(Basis(), Vector3(0.0, 0.42 * s, 0.0)))
		placed += 1


## Serras ao redor: colinas largas com a mesma textura do terreno, esmaecidas pela neblina.
func _build_horizon_mountains() -> void:
	var hill_material := ShaderMaterial.new()
	hill_material.shader = TERRAIN_SHADER
	_assign_pbr_textures(hill_material, GRASS_TEXTURE, 60.0)
	hill_material.set_shader_parameter("tint", Color(0.55, 0.7, 0.5))
	hill_material.set_shader_parameter("macro_scale", 0.004)
	hill_material.set_shader_parameter("macro_variation", 0.5)
	hill_material.set_shader_parameter("normal_strength", 0.3)
	for i in 22:
		var angle := TAU * float(i) / 22.0 + _rng.randf_range(-0.1, 0.1)
		var distance := _rng.randf_range(1250.0, 1650.0)
		var radius := _rng.randf_range(260.0, 480.0)
		var height := _rng.randf_range(90.0, 240.0)
		var hill_mesh := SphereMesh.new()
		hill_mesh.radius = radius
		hill_mesh.height = radius * 2.0
		hill_mesh.radial_segments = 24
		hill_mesh.rings = 12
		var hill := MeshInstance3D.new()
		hill.mesh = hill_mesh
		hill.material_override = hill_material
		hill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Esfera achatada e afundada: só a calota aparece, como uma serra arredondada.
		hill.scale = Vector3(1.0, height / radius, _rng.randf_range(0.7, 1.3))
		hill.rotation.y = _rng.randf_range(0.0, TAU)
		hill.position = Vector3(cos(angle) * distance + 225.0, -height * 0.35, sin(angle) * distance - 170.0)
		add_child(hill)


# ---------------------------------------------------------------------------
# Utilitários
# ---------------------------------------------------------------------------

func _frame_at(offset: float) -> Transform3D:
	var length := circuit_curve.get_baked_length()
	var origin := circuit_curve.sample_baked(fposmod(offset, length), true)
	var ahead := circuit_curve.sample_baked(fposmod(offset + 2.0, length), true)
	var direction := ahead - origin
	direction.y = 0.0
	var frame_basis := Basis.looking_at(direction.normalized(), Vector3.UP)
	return Transform3D(frame_basis, origin)


func _create_body(body_name: String, surface: StringName) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta(&"surface", surface)
	add_child(body)
	return body


func _add_mesh(body: Node3D, mesh: Mesh, material: Material,
		xform: Transform3D = Transform3D.IDENTITY) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.transform = xform
	body.add_child(instance)
	return instance


func _add_shape(body: Node3D, shape: Shape3D, xform: Transform3D) -> void:
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = xform
	body.add_child(collision)


func _add_trimesh_collision(body: Node3D, mesh: Mesh) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(mesh.get_faces())
	_add_shape(body, shape, Transform3D.IDENTITY)
