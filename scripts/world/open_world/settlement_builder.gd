class_name SettlementBuilder
extends Node3D
## Pontos de interesse do mundo aberto, gerados proceduralmente (não há modelos 3D de
## prédios): Vila Esperança (casas coloridas, igreja, praça, postes), Posto Vale Verde,
## Polo Industrial, Fazenda Boa Vista, placas de estrada, Lago Azul e os limites do mapa.
##
## Todas as paredes viram UMA malha e todos os telhados OUTRA (BuildingMeshBuilder);
## colisão por caixas simples. Iluminação noturna: postes com OmniLight3D no grupo
## "night_lights" (o ciclo dia/noite liga/desliga) e janelas que acendem pelo shader.

const BUILDING_SHADER := preload("res://shaders/building.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
const LAMP_SHADER := preload("res://shaders/night_emissive.gdshader")
const NIGHT_LIGHTS_GROUP: StringName = &"night_lights"

const TOWN_CENTER := Vector2(70.0, 50.0)
const TOWN_RADIUS := 215.0
const PRACA_RECT := Rect2(-28.0, -38.0, 96.0, 96.0)
const STREET_LIGHT_SPACING := 36.0
const MAX_STREET_LIGHTS := 16

## Cores de fachadas do interior: cal, amarelo-ouro, azul colonial, rosa, verde-água.
const HOUSE_COLORS := [
	Color(0.96, 0.95, 0.9), Color(0.98, 0.84, 0.42), Color(0.55, 0.72, 0.9),
	Color(0.95, 0.68, 0.66), Color(0.62, 0.85, 0.76), Color(0.98, 0.93, 0.7),
	Color(0.9, 0.55, 0.35),
]

var _field: HeightField
var _network: RoadNetwork
var _rng := RandomNumberGenerator.new()
var _buildings := BuildingMeshBuilder.new()
var _industrial := BuildingMeshBuilder.new()
var _collision: StaticBody3D
var _house_rects: Array[Rect2] = []
var _street_points: Array[Vector2] = []
var _concrete: StandardMaterial3D
var _lamp_positions: Array[Vector3] = []


func build(field: HeightField, network: RoadNetwork) -> void:
	_field = field
	_network = network
	_rng.seed = 7071
	_collision = StaticBody3D.new()
	_collision.name = "BuildingCollision"
	_collision.set_meta(&"surface", &"concrete")
	add_child(_collision)
	_concrete = _textured_material("brushed_concrete", 3.0)
	_concrete.albedo_color = Color(0.85, 0.84, 0.8)

	_collect_street_points()
	_build_church_and_praca()
	_build_town_houses()
	_build_gas_station(Vector2(-330.0, 300.0))
	# Por último entre os pontos com luz: cria postes para todas as posições registradas.
	_build_street_lights()
	_build_industrial()
	_build_farm()
	_build_signs()
	_build_lake()
	_build_world_bounds()
	_commit_buildings()


# ---------------------------------------------------------------------------
# Vila Esperança
# ---------------------------------------------------------------------------

func _collect_street_points() -> void:
	for road in _network.roads:
		if road.type != WorldLayout.RoadType.STREET:
			continue
		for i in range(0, road.frames.size(), 2):
			var p := road.frames.positions[i]
			_street_points.append(Vector2(p.x, p.z))


func _build_town_houses() -> void:
	for road in _network.roads:
		if road.type != WorldLayout.RoadType.STREET:
			continue
		var frames := road.frames
		var distance := 6.0
		while distance < frames.length - 6.0:
			var index := int(distance / RoadNetwork.SAMPLE_STEP)
			var p := frames.positions[mini(index, frames.size() - 1)]
			var right := frames.rights[mini(index, frames.size() - 1)]
			var frontage := _rng.randf_range(8.0, 13.0)
			for side: float in [-1.0, 1.0]:
				_try_house(Vector2(p.x, p.z), Vector2(right.x, right.z) * side, frontage, road.half_width)
			distance += frontage + _rng.randf_range(1.0, 4.0)


func _try_house(road_point: Vector2, outward: Vector2, frontage: float, half_width: float) -> void:
	var depth := _rng.randf_range(8.0, 12.0)
	var center := road_point + outward * (half_width + 1.5 + depth * 0.5)
	if center.distance_to(TOWN_CENTER) > TOWN_RADIUS or PRACA_RECT.has_point(center):
		return
	var tangent := Vector2(-outward.y, outward.x)
	var corners := [
		center + tangent * frontage * 0.5 + outward * depth * 0.5,
		center - tangent * frontage * 0.5 + outward * depth * 0.5,
		center + tangent * frontage * 0.5 - outward * depth * 0.5,
		center - tangent * frontage * 0.5 - outward * depth * 0.5,
	]
	for corner: Vector2 in corners:
		if _distance_to_streets(corner) < half_width + 0.8:
			return
	var rect := Rect2(center - Vector2.ONE * maxf(frontage, depth) * 0.5, Vector2.ONE * maxf(frontage, depth))
	for other in _house_rects:
		if other.intersects(rect.grow(-0.8)):
			return
	_house_rects.append(rect)

	var floors := 1 if _rng.randf() < 0.7 else 2
	var wall_height := 3.0 * floors + 0.3
	var ground := _network.terrain_height(center.x, center.y)
	# A frente (parede +Z local) fica virada para a rua.
	var yaw := atan2(-outward.x, -outward.y)
	var xform := Transform3D(Basis(Vector3.UP, yaw), Vector3(center.x, ground - 0.3, center.y))
	var color: Color = HOUSE_COLORS[_rng.randi() % HOUSE_COLORS.size()]
	_buildings.add_house(xform, frontage, depth, wall_height + 0.3, _rng.randf_range(1.6, 2.4),
		color, _rng.randf())
	_add_box_collision(xform, Vector3(frontage, wall_height + 2.0, depth))


func _distance_to_streets(point: Vector2) -> float:
	var best := INF
	for p in _street_points:
		best = minf(best, point.distance_squared_to(p))
	return sqrt(best)


func _build_church_and_praca() -> void:
	var praca_center := PRACA_RECT.get_center()
	var ground := _network.terrain_height(praca_center.x, praca_center.y)
	# Piso da praça.
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(PRACA_RECT.size.x - 6.0, 0.2, PRACA_RECT.size.y - 6.0)
	var floor_instance := MeshInstance3D.new()
	floor_instance.mesh = floor_mesh
	floor_instance.material_override = _concrete
	floor_instance.position = Vector3(praca_center.x, ground - 0.02, praca_center.y)
	add_child(floor_instance)
	_add_box_collision(Transform3D(Basis(), floor_instance.position - Vector3(0, 0.1, 0)),
		Vector3(floor_mesh.size.x, 0.2, floor_mesh.size.z))

	# Igreja branca no fundo da praça, de frente para o sul.
	var church_pos := Vector3(praca_center.x, ground - 0.2, PRACA_RECT.position.y + 16.0)
	var church := Transform3D(Basis(), church_pos)
	var white := Color(0.97, 0.97, 0.95)
	_buildings.add_house(church, 14.0, 24.0, 9.0, 4.5, white, 0.9, 0.6)
	_add_box_collision(church, Vector3(14.0, 13.0, 24.0))
	var tower := Transform3D(Basis(), church_pos + Vector3(0, 0, 13.5))
	_buildings.add_block(tower, 5.0, 5.0, 18.0, white, 0.1)
	_buildings.add_house(tower.translated(Vector3(0, 18.0, 0)), 5.2, 5.2, 0.01, 3.0, white, 0.1, 0.2)
	_add_box_collision(tower, Vector3(5.0, 21.0, 5.0))
	# Cruz no topo.
	var cross_material := StandardMaterial3D.new()
	cross_material.albedo_color = Color(0.95, 0.85, 0.5)
	cross_material.metallic = 0.8
	cross_material.roughness = 0.3
	for size: Vector3 in [Vector3(0.25, 2.2, 0.25), Vector3(1.2, 0.25, 0.25)]:
		var part := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		part.mesh = mesh
		part.material_override = cross_material
		part.position = church_pos + Vector3(0, 22.3 + (0.3 if size.y < 1.0 else 0.0), 13.5)
		add_child(part)

	# Árvores da praça (impostor) e bancos de concreto.
	var tree := ImpostorVegetation.load_species("island_tree_02", 600.0, true)
	if tree != null:
		var transforms: Array[Transform3D] = []
		var colors := PackedColorArray()
		for i in 10:
			var angle := TAU * float(i) / 10.0
			var at := praca_center + Vector2(cos(angle), sin(angle)) * 30.0 + Vector2(0, 8)
			var s := _rng.randf_range(1.8, 2.4)
			transforms.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * s),
				Vector3(at.x, ground, at.y)))
			colors.append(Color(1, 1, 1))
		ImpostorVegetation.build_chunks(self, "PracaTrees", tree, transforms, colors)
	for i in 6:
		var angle := TAU * float(i) / 6.0 + 0.3
		var at := praca_center + Vector2(cos(angle), sin(angle)) * 20.0 + Vector2(0, 8)
		var bench := MeshInstance3D.new()
		var bench_mesh := BoxMesh.new()
		bench_mesh.size = Vector3(2.2, 0.45, 0.6)
		bench.mesh = bench_mesh
		bench.material_override = _concrete
		bench.position = Vector3(at.x, ground + 0.22, at.y)
		bench.rotation.y = -angle
		add_child(bench)
	_lamp_positions.append(Vector3(praca_center.x, ground, praca_center.y + 8.0))


func _build_street_lights() -> void:
	var placed := 0
	for road in _network.roads:
		if road.type != WorldLayout.RoadType.STREET:
			continue
		var frames := road.frames
		var distance := 10.0
		var side := 1.0
		while distance < frames.length - 10.0 and placed < MAX_STREET_LIGHTS:
			var index := int(distance / RoadNetwork.SAMPLE_STEP)
			var p := frames.positions[index]
			var at := p + frames.rights[index] * side * (road.half_width + 0.6)
			if Vector2(at.x, at.z).distance_to(TOWN_CENTER) < TOWN_RADIUS:
				_lamp_positions.append(Vector3(at.x, p.y, at.z))
				placed += 1
			distance += STREET_LIGHT_SPACING
			side = -side

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.07
	pole_mesh.bottom_radius = 0.1
	pole_mesh.height = 6.5
	pole_mesh.radial_segments = 8
	var pole_material := StandardMaterial3D.new()
	pole_material.albedo_color = Color(0.3, 0.32, 0.33)
	pole_material.metallic = 0.6
	pole_material.roughness = 0.5
	pole_mesh.material = pole_material
	var lamp_mesh := BoxMesh.new()
	lamp_mesh.size = Vector3(0.5, 0.18, 0.9)
	var lamp_material := ShaderMaterial.new()
	lamp_material.shader = LAMP_SHADER
	lamp_mesh.material = lamp_material

	var poles := MultiMesh.new()
	poles.transform_format = MultiMesh.TRANSFORM_3D
	poles.mesh = pole_mesh
	poles.instance_count = _lamp_positions.size()
	var lamps := MultiMesh.new()
	lamps.transform_format = MultiMesh.TRANSFORM_3D
	lamps.mesh = lamp_mesh
	lamps.instance_count = _lamp_positions.size()
	for i in _lamp_positions.size():
		var base := _lamp_positions[i]
		poles.set_instance_transform(i, Transform3D(Basis(), base + Vector3(0, 3.25, 0)))
		lamps.set_instance_transform(i, Transform3D(Basis(), base + Vector3(0, 6.5, 0)))
		var light := OmniLight3D.new()
		light.position = base + Vector3(0, 6.2, 0)
		light.light_color = Color(1.0, 0.82, 0.55)
		light.light_energy = 4.0
		light.omni_range = 24.0
		light.shadow_enabled = false
		light.visible = false
		light.add_to_group(NIGHT_LIGHTS_GROUP)
		add_child(light)
	for multimesh in [poles, lamps]:
		var instance := MultiMeshInstance3D.new()
		instance.multimesh = multimesh
		add_child(instance)


# ---------------------------------------------------------------------------
# Posto, polo industrial e fazenda
# ---------------------------------------------------------------------------

func _build_gas_station(road_point: Vector2) -> void:
	var ground := _network.terrain_height(road_point.x, road_point.y - 24.0)
	var center := Vector3(road_point.x, ground, road_point.y - 24.0)
	var pad_mesh := BoxMesh.new()
	pad_mesh.size = Vector3(46.0, 0.3, 30.0)
	var pad := MeshInstance3D.new()
	pad.mesh = pad_mesh
	pad.material_override = _concrete
	pad.position = center + Vector3(0, -0.1, 0)
	add_child(pad)
	_add_box_collision(Transform3D(Basis(), pad.position - Vector3(0, 0.05, 0)), pad_mesh.size)

	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.95, 0.96, 0.96)
	white.roughness = 0.4
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.05, 0.55, 0.3)
	green.roughness = 0.5
	# Cobertura sobre as bombas.
	_add_prop(BoxMesh, Vector3(22.0, 0.8, 13.0), center + Vector3(0, 5.6, 4.0), white)
	_add_prop(BoxMesh, Vector3(22.2, 0.35, 13.2), center + Vector3(0, 5.1, 4.0), green)
	for x: float in [-9.0, 9.0]:
		for z: float in [-1.5, 9.5]:
			_add_prop(BoxMesh, Vector3(0.6, 5.2, 0.6), center + Vector3(x, 2.6, z), white, true)
	# Bombas de combustível com visor aceso.
	var pump_material := ShaderMaterial.new()
	pump_material.shader = LAMP_SHADER
	pump_material.set_shader_parameter("base_color", Color(0.9, 0.9, 0.9))
	pump_material.set_shader_parameter("energy", 2.0)
	for x: float in [-5.0, 0.0, 5.0]:
		_add_prop(BoxMesh, Vector3(0.9, 1.9, 0.6), center + Vector3(x, 0.95, 4.0), pump_material, true)
	# Loja de conveniência.
	var shop := Transform3D(Basis(), center + Vector3(0, -0.1, -10.0))
	_buildings.add_house(shop, 16.0, 8.0, 4.0, 0.01, Color(0.95, 0.95, 0.93), 0.5)
	_add_box_collision(shop, Vector3(16.0, 4.0, 8.0))
	# Totem com nome e preço.
	var totem_pos := Vector3(road_point.x + 20.0, ground, road_point.y - 9.5)
	_add_prop(BoxMesh, Vector3(2.4, 8.0, 0.5), totem_pos + Vector3(0, 4.0, 0), green, true)
	_add_label("POSTO\nVALE VERDE", totem_pos + Vector3(0, 6.5, 0.3), 0.0, 52, Color.WHITE)
	_add_label("GASOLINA\nR$ 6,49", totem_pos + Vector3(0, 3.0, 0.3), 0.0, 40, Color(1.0, 0.9, 0.3))
	_lamp_positions.append(center + Vector3(0, -0.4, 4.0))


func _build_industrial() -> void:
	var gray := Color(0.78, 0.8, 0.82)
	var blue := Color(0.45, 0.6, 0.78)
	var sheds := [
		[Vector2(520, 140), 46.0, 22.0, 11.0, gray],
		[Vector2(700, 150), 40.0, 26.0, 10.0, blue],
		[Vector2(655, 30), 50.0, 20.0, 12.0, gray],
	]
	for shed: Array in sheds:
		var at: Vector2 = shed[0]
		var ground := _network.terrain_height(at.x, at.y)
		var xform := Transform3D(Basis(), Vector3(at.x, ground - 0.3, at.y))
		_industrial.add_house(xform, shed[1], shed[2], shed[3], 2.2, shed[4], _rng.randf(), 0.6)
		_add_box_collision(xform, Vector3(shed[1], float(shed[3]) + 2.0, shed[2]))

	var silo_material := StandardMaterial3D.new()
	silo_material.albedo_color = Color(0.82, 0.83, 0.84)
	silo_material.metallic = 0.7
	silo_material.roughness = 0.35
	for i in 3:
		var at := Vector3(545.0 + i * 11.0, 0.0, 228.0)
		at.y = _network.terrain_height(at.x, at.z)
		var silo := CylinderMesh.new()
		silo.top_radius = 4.0
		silo.bottom_radius = 4.0
		silo.height = 18.0
		silo.radial_segments = 20
		_add_prop_mesh(silo, at + Vector3(0, 9.0, 0), silo_material)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.3
		cone.bottom_radius = 4.2
		cone.height = 3.0
		cone.radial_segments = 20
		_add_prop_mesh(cone, at + Vector3(0, 19.5, 0), silo_material)
		var shape := CylinderShape3D.new()
		shape.radius = 4.0
		shape.height = 21.0
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = at + Vector3(0, 10.5, 0)
		_collision.add_child(collision)

	var brick := StandardMaterial3D.new()
	brick.albedo_color = Color(0.55, 0.25, 0.18)
	brick.roughness = 0.9
	var chimney := CylinderMesh.new()
	chimney.top_radius = 1.2
	chimney.bottom_radius = 1.8
	chimney.height = 34.0
	chimney.radial_segments = 14
	var chimney_at := Vector3(740.0, 0.0, 70.0)
	chimney_at.y = _network.terrain_height(chimney_at.x, chimney_at.z)
	_add_prop_mesh(chimney, chimney_at + Vector3(0, 17.0, 0), brick)

	# Contêineres coloridos empilhados.
	var container_mesh := BoxMesh.new()
	container_mesh.size = Vector3(6.1, 2.6, 2.45)
	var container_material := StandardMaterial3D.new()
	container_material.vertex_color_use_as_albedo = true
	container_material.roughness = 0.6
	container_mesh.material = container_material
	var containers := MultiMesh.new()
	containers.transform_format = MultiMesh.TRANSFORM_3D
	containers.use_colors = true
	containers.mesh = container_mesh
	containers.instance_count = 18
	var palette := [Color(0.75, 0.2, 0.15), Color(0.15, 0.35, 0.65), Color(0.2, 0.55, 0.3), Color(0.85, 0.6, 0.15)]
	for i in 18:
		var column := i % 6
		var row := (i / 6) % 2
		var level := i / 12
		var at := Vector3(590.0 + column * 7.0, 0.0, -10.0 + row * 3.0)
		at.y = _network.terrain_height(at.x, at.z) + 1.3 + level * 2.6
		containers.set_instance_transform(i, Transform3D(Basis(), at))
		containers.set_instance_color(i, palette[_rng.randi() % palette.size()])
	var container_instance := MultiMeshInstance3D.new()
	container_instance.multimesh = containers
	add_child(container_instance)
	var stack_ground := _network.terrain_height(607.0, -8.5)
	_add_box_collision(Transform3D(Basis(), Vector3(607.5, stack_ground, -8.5)), Vector3(43.0, 5.2, 6.0))


func _build_farm() -> void:
	var house_at := Vector2(440.0, 575.0)
	var ground := _network.terrain_height(house_at.x, house_at.y)
	var house := Transform3D(Basis(Vector3.UP, PI), Vector3(house_at.x, ground - 0.3, house_at.y))
	_buildings.add_house(house, 14.0, 9.0, 3.6, 2.2, Color(0.97, 0.96, 0.9), 0.3, 0.9)
	_add_box_collision(house, Vector3(14.0, 6.0, 9.0))
	var barn_at := Vector2(380.0, 568.0)
	var barn_ground := _network.terrain_height(barn_at.x, barn_at.y)
	var barn := Transform3D(Basis(Vector3.UP, PI), Vector3(barn_at.x, barn_ground - 0.3, barn_at.y))
	_buildings.add_house(barn, 18.0, 12.0, 6.0, 3.5, Color(0.62, 0.16, 0.12), 0.7, 0.5)
	_add_box_collision(barn, Vector3(18.0, 9.0, 12.0))


# ---------------------------------------------------------------------------
# Placas, lago e limites
# ---------------------------------------------------------------------------

func _build_signs() -> void:
	var board_material := StandardMaterial3D.new()
	board_material.albedo_color = Color(0.05, 0.4, 0.2)
	board_material.roughness = 0.5
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color(0.6, 0.6, 0.6)
	post_material.metallic = 0.5
	for definition: Array in WorldLayout.SIGNS:
		var at: Vector2 = definition[0]
		var yaw := deg_to_rad(float(definition[1]))
		var ground := _network.terrain_height(at.x, at.y)
		var root := Node3D.new()
		root.name = "Sign"
		root.position = Vector3(at.x, ground, at.y)
		root.rotation.y = yaw
		add_child(root)
		var board := MeshInstance3D.new()
		var board_mesh := BoxMesh.new()
		board_mesh.size = Vector3(4.2, 2.0, 0.12)
		board.mesh = board_mesh
		board.material_override = board_material
		board.position = Vector3(0, 3.2, 0)
		root.add_child(board)
		for x: float in [-1.6, 1.6]:
			var post := MeshInstance3D.new()
			var post_mesh := CylinderMesh.new()
			post_mesh.top_radius = 0.06
			post_mesh.bottom_radius = 0.06
			post_mesh.height = 3.2
			post.mesh = post_mesh
			post.material_override = post_material
			post.position = Vector3(x, 1.6, -0.1)
			root.add_child(post)
		var label := _make_label(String(definition[2]), 34, Color.WHITE)
		label.position = Vector3(0, 3.2, 0.08)
		root.add_child(label)


func _build_lake() -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	var normal_texture := NoiseTexture2D.new()
	normal_texture.width = 256
	normal_texture.height = 256
	normal_texture.seamless = true
	normal_texture.as_normal_map = true
	normal_texture.bump_strength = 4.0
	normal_texture.noise = noise
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter("wave_normal", normal_texture)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * WorldLayout.LAKE_RADIUS * 2.4
	plane.subdivide_width = 8
	plane.subdivide_depth = 8
	var water := MeshInstance3D.new()
	water.name = "LakeWater"
	water.mesh = plane
	water.material_override = material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(WorldLayout.LAKE_CENTER.x, WorldLayout.WATER_LEVEL, WorldLayout.LAKE_CENTER.y)
	add_child(water)


## Paredes invisíveis na borda do mapa (além dos morros de contorno).
func _build_world_bounds() -> void:
	var walls := StaticBody3D.new()
	walls.name = "WorldBounds"
	add_child(walls)
	var half := WorldLayout.HALF_SIZE
	for definition: Array in [
		[Vector3(0, 100, -half), Vector3(WorldLayout.WORLD_SIZE, 400, 4)],
		[Vector3(0, 100, half), Vector3(WorldLayout.WORLD_SIZE, 400, 4)],
		[Vector3(-half, 100, 0), Vector3(4, 400, WorldLayout.WORLD_SIZE)],
		[Vector3(half, 100, 0), Vector3(4, 400, WorldLayout.WORLD_SIZE)],
	]:
		var shape := BoxShape3D.new()
		shape.size = definition[1]
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = definition[0]
		walls.add_child(collision)


# ---------------------------------------------------------------------------
# Utilitários
# ---------------------------------------------------------------------------

func _commit_buildings() -> void:
	var plaster := _texture_set("white_plaster_rough_01")
	var wall_material := ShaderMaterial.new()
	wall_material.shader = BUILDING_SHADER
	wall_material.set_shader_parameter("wall_albedo", plaster[0])
	wall_material.set_shader_parameter("wall_normal", plaster[1])
	wall_material.set_shader_parameter("texture_size_m", 2.5)
	var roof_material := _textured_material("clay_roof_tiles", 2.0)
	_add_mesh(_buildings.commit_walls(wall_material), "TownWalls")
	_add_mesh(_buildings.commit_roofs(roof_material), "TownRoofs")

	var metal := _texture_set("corrugated_iron_02")
	var shed_material := ShaderMaterial.new()
	shed_material.shader = BUILDING_SHADER
	shed_material.set_shader_parameter("wall_albedo", metal[0])
	shed_material.set_shader_parameter("wall_normal", metal[1])
	shed_material.set_shader_parameter("texture_size_m", 2.0)
	shed_material.set_shader_parameter("windows_enabled", false)
	var metal_roof := _textured_material("corrugated_iron_02", 2.0)
	metal_roof.metallic = 0.6
	_add_mesh(_industrial.commit_walls(shed_material), "IndustrialWalls")
	_add_mesh(_industrial.commit_roofs(metal_roof), "IndustrialRoofs")


func _add_mesh(mesh: ArrayMesh, node_name: String) -> void:
	if mesh.get_surface_count() == 0:
		return
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	add_child(instance)


func _add_prop(mesh_type: Variant, size: Vector3, at: Vector3, material: Material,
		collide: bool = false) -> void:
	var mesh: BoxMesh = mesh_type.new()
	mesh.size = size
	_add_prop_mesh(mesh, at, material)
	if collide:
		_add_box_collision(Transform3D(Basis(), at - Vector3(0, size.y * 0.5, 0)), size)


func _add_prop_mesh(mesh: Mesh, at: Vector3, material: Material) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	add_child(instance)


## Caixa de colisão com a base em xform.origin.
func _add_box_collision(xform: Transform3D, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = xform * Transform3D(Basis(), Vector3(0, size.y * 0.5, 0))
	_collision.add_child(collision)


func _add_label(text: String, at: Vector3, yaw: float, font_size: int, color: Color) -> void:
	var label := _make_label(text, font_size, color)
	label.position = at
	label.rotation.y = yaw
	add_child(label)


func _make_label(text: String, font_size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font_size = font_size
	label.pixel_size = 0.01
	label.modulate = color
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.6)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.shaded = false
	return label


func _textured_material(id: String, size_m: float) -> StandardMaterial3D:
	var textures := _texture_set(id)
	var material := StandardMaterial3D.new()
	material.albedo_texture = textures[0]
	material.normal_enabled = true
	material.normal_texture = textures[1]
	material.roughness_texture = textures[2]
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE / size_m
	return material


static func _texture_set(id: String) -> Array:
	var base := "res://assets/textures/%s/%s_" % [id, id]
	return [load(base + "albedo.jpg"), load(base + "normal.jpg"), load(base + "roughness.jpg")]
