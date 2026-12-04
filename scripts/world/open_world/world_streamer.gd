class_name WorldStreamer
extends Node3D
## Carregamento do terreno por setores (chunks).
##
## - Todos os setores têm, desde o início, uma malha simplificada (LOW_RESOLUTION):
##   o horizonte nunca tem buracos e custa pouco (~512 triângulos por setor).
## - Perto do alvo (HIGH_RADIUS) o setor ganha malha detalhada, colisão e vegetação
##   rasteira (grama, arbustos). Isso é gerado em threads (WorkerThreadPool) e
##   aplicado no thread principal quando pronto — sem travadas.
## - Longe (UNLOAD_RADIUS) esses recursos são liberados.
## - Árvores (impostores, 4 triângulos cada) são criadas uma vez por setor, no início.

signal chunk_loaded(coord: Vector2i)
signal chunk_unloaded(coord: Vector2i)

const LOW_RESOLUTION := 16
const HIGH_RESOLUTION := 64
const HIGH_RADIUS := 380.0
const UNLOAD_RADIUS := 520.0
const UPDATE_INTERVAL := 0.2
const MAX_PARALLEL_JOBS := 2
const TREE_DENSITY := {
	&"forest": 140, &"mountain": 45, &"plains": 22, &"cerrado": 10,
}


class ChunkState:
	var coord: Vector2i
	var root: Node3D
	var low: MeshInstance3D
	var high: MeshInstance3D
	var body: StaticBody3D
	var detail: Node3D
	var job: ChunkJob


class ChunkJob:
	var task_id: int = -1
	var data: TerrainChunkBuilder.ChunkData
	var grass: Array[Transform3D] = []
	var shrubs: Array[Transform3D] = []
	var grass_colors := PackedColorArray()
	var shrub_colors := PackedColorArray()


## Nó seguido pelo streaming (normalmente o carro do jogador).
var target: Node3D
var loaded_high_count: int = 0
var jobs_started: int = 0

var _field: HeightField
var _network: RoadNetwork
var _material: Material
var _tree: ImpostorVegetation.Species
var _grass: ImpostorVegetation.Species
var _shrub: ImpostorVegetation.Species
var _vegetation_density := 1.0
var _chunks := {}
var _timer := 0.0


func setup(field: HeightField, network: RoadNetwork, terrain_material: Material) -> void:
	_field = field
	_network = network
	_material = terrain_material
	_vegetation_density = GraphicsManager.get_instance().get_vegetation_density()
	_tree = ImpostorVegetation.load_species("island_tree_02", 1500.0, true, Color(0.92, 1.0, 0.9))
	_shrub = ImpostorVegetation.load_species("shrub_01", 240.0, false, Color(0.9, 1.0, 0.85), 0.03)
	_grass = ImpostorVegetation.load_species("grass_medium_01", 110.0, false, Color(0.85, 0.95, 0.75), 0.04)
	for cz in WorldLayout.CHUNKS_PER_SIDE:
		for cx in WorldLayout.CHUNKS_PER_SIDE:
			_create_chunk(Vector2i(cx, cz))


## Carrega (sem threads) todos os setores detalhados em volta de um ponto. Usado antes
## de colocar o carro no mundo, para ele nunca nascer sem chão.
func load_around_now(position: Vector3, radius: float = 300.0) -> void:
	for coord: Vector2i in _chunks:
		var state: ChunkState = _chunks[coord]
		if state.high == null and _distance_to_chunk(position, coord) < radius:
			var job := _compute_job(coord)
			_apply_job(state, job)


func is_loaded_at(position: Vector3) -> bool:
	var state: ChunkState = _chunks.get(WorldLayout.world_to_chunk(position.x, position.z))
	return state != null and state.body != null


func _process(delta: float) -> void:
	_collect_finished_jobs()
	_timer -= delta
	if _timer > 0.0 or target == null or not is_instance_valid(target):
		return
	_timer = UPDATE_INTERVAL
	var position := target.global_position
	# Segurança: o setor sob o carro precisa de colisão já.
	if not is_loaded_at(position):
		load_around_now(position, 1.0)
	_update_streaming(position)


func _update_streaming(position: Vector3) -> void:
	var candidates: Array = []
	var running := 0
	for coord: Vector2i in _chunks:
		var state: ChunkState = _chunks[coord]
		var distance := _distance_to_chunk(position, coord)
		if state.job != null:
			running += 1
		if distance < HIGH_RADIUS and state.high == null and state.job == null:
			candidates.append([distance, coord])
		elif distance > UNLOAD_RADIUS and state.high != null:
			_unload_high(state)
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for candidate: Array in candidates:
		if running >= MAX_PARALLEL_JOBS:
			break
		_start_job(_chunks[candidate[1]])
		running += 1


# ---------------------------------------------------------------------------
# Trabalhos em thread
# ---------------------------------------------------------------------------

func _start_job(state: ChunkState) -> void:
	var job := ChunkJob.new()
	state.job = job
	jobs_started += 1
	job.task_id = WorkerThreadPool.add_task(_run_job.bind(state.coord, job), false, "terrain chunk")


## Executa numa thread de trabalho: só cálculo, nada de nós da cena.
func _run_job(coord: Vector2i, job: ChunkJob) -> void:
	var computed := _compute_job(coord)
	job.data = computed.data
	job.grass = computed.grass
	job.shrubs = computed.shrubs
	job.grass_colors = computed.grass_colors
	job.shrub_colors = computed.shrub_colors


func _compute_job(coord: Vector2i) -> ChunkJob:
	var job := ChunkJob.new()
	job.data = TerrainChunkBuilder.build(coord, HIGH_RESOLUTION, _field, _network, true)
	_scatter_ground_cover(coord, job)
	return job


func _collect_finished_jobs() -> void:
	for coord: Vector2i in _chunks:
		var state: ChunkState = _chunks[coord]
		if state.job == null or state.job.task_id < 0:
			continue
		if not WorkerThreadPool.is_task_completed(state.job.task_id):
			continue
		WorkerThreadPool.wait_for_task_completion(state.job.task_id)
		var job := state.job
		state.job = null
		if state.high == null:
			_apply_job(state, job)


func _apply_job(state: ChunkState, job: ChunkJob) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, job.data.arrays)
	mesh.surface_set_material(0, _material)
	state.high = MeshInstance3D.new()
	state.high.name = "High"
	state.high.mesh = mesh
	state.root.add_child(state.high)

	var body := TerrainChunkBody.new()
	body.name = "Collision"
	body.field = _field
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(job.data.collision_faces)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	state.root.add_child(body)
	state.body = body

	state.detail = Node3D.new()
	state.detail.name = "GroundCover"
	state.root.add_child(state.detail)
	if _grass != null and not job.grass.is_empty():
		ImpostorVegetation.build_chunks(state.detail, "Grass", _grass, job.grass, job.grass_colors)
	if _shrub != null and not job.shrubs.is_empty():
		ImpostorVegetation.build_chunks(state.detail, "Shrubs", _shrub, job.shrubs, job.shrub_colors)

	state.low.visible = false
	loaded_high_count += 1
	chunk_loaded.emit(state.coord)


func _unload_high(state: ChunkState) -> void:
	for node: Node in [state.high, state.body, state.detail]:
		if node != null:
			node.queue_free()
	state.high = null
	state.body = null
	state.detail = null
	state.low.visible = true
	loaded_high_count -= 1
	chunk_unloaded.emit(state.coord)


# ---------------------------------------------------------------------------
# Criação inicial (malha simplificada e árvores)
# ---------------------------------------------------------------------------

func _create_chunk(coord: Vector2i) -> void:
	var state := ChunkState.new()
	state.coord = coord
	state.root = Node3D.new()
	state.root.name = "Chunk_%d_%d" % [coord.x, coord.y]
	add_child(state.root)

	var data := TerrainChunkBuilder.build(coord, LOW_RESOLUTION, _field, _network, false)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data.arrays)
	mesh.surface_set_material(0, _material)
	state.low = MeshInstance3D.new()
	state.low.name = "Low"
	state.low.mesh = mesh
	state.low.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	state.root.add_child(state.low)

	if _tree != null:
		var transforms: Array[Transform3D] = []
		var colors := PackedColorArray()
		_scatter_trees(coord, transforms, colors)
		if not transforms.is_empty():
			ImpostorVegetation.build_chunks(state.root, "Trees", _tree, transforms, colors)
	_chunks[coord] = state


func _scatter_trees(coord: Vector2i, transforms: Array[Transform3D], colors: PackedColorArray) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord) ^ 0x51F1
	var origin := WorldLayout.chunk_origin(coord)
	var center := origin + Vector2.ONE * WorldLayout.CHUNK_SIZE * 0.5
	var biome := _biome_at(center.x, center.y)
	var count := int(TREE_DENSITY[biome])
	for i in count * 2:
		if transforms.size() >= count:
			break
		var x := origin.x + rng.randf() * WorldLayout.CHUNK_SIZE
		var z := origin.y + rng.randf() * WorldLayout.CHUNK_SIZE
		# Densidade local segue a máscara de mata (bordas da floresta rareiam).
		if biome == &"forest" and rng.randf() > _field.forest_mask(x, z) + 0.15:
			continue
		if not _is_free_ground(x, z, 22.0):
			continue
		var h := _field.base_height(x, z)
		var s := rng.randf_range(2.0, 3.3)
		var plant_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(
			Vector3(s, s * rng.randf_range(0.9, 1.15), s))
		transforms.append(Transform3D(plant_basis, Vector3(x, h - 0.2, z)))
		var shade := rng.randf_range(0.78, 1.05)
		colors.append(Color(shade * rng.randf_range(0.92, 1.03), shade, shade * rng.randf_range(0.88, 1.0)))


## Grama e arbustos do setor detalhado; altura lida da própria malha (inclui a escavação).
func _scatter_ground_cover(coord: Vector2i, job: ChunkJob) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(coord) ^ 0x6A55
	var origin := WorldLayout.chunk_origin(coord)
	var vertices: PackedVector3Array = job.data.arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = job.data.arrays[Mesh.ARRAY_NORMAL]
	var per_row := HIGH_RESOLUTION + 1
	var spacing := WorldLayout.CHUNK_SIZE / float(HIGH_RESOLUTION)
	var center := origin + Vector2.ONE * WorldLayout.CHUNK_SIZE * 0.5
	var biome := _biome_at(center.x, center.y)
	var grass_target := int((900 if biome != &"forest" else 500) * _vegetation_density)
	var shrub_target := int((160 if biome == &"forest" else 70) * _vegetation_density)
	for kind in 2:
		var target_count := grass_target if kind == 0 else shrub_target
		var list: Array[Transform3D] = job.grass if kind == 0 else job.shrubs
		var colors: PackedColorArray = job.grass_colors if kind == 0 else job.shrub_colors
		for i in target_count * 2:
			if list.size() >= target_count:
				break
			var lx := rng.randf() * WorldLayout.CHUNK_SIZE
			var lz := rng.randf() * WorldLayout.CHUNK_SIZE
			var x := origin.x + lx
			var z := origin.y + lz
			if not _is_free_ground(x, z, 6.0):
				continue
			var gx := mini(int(lx / spacing), HIGH_RESOLUTION - 1)
			var gz := mini(int(lz / spacing), HIGH_RESOLUTION - 1)
			var index := gz * per_row + gx
			if normals[index].y < 0.85:
				continue
			# Altura bilinear dentro da célula da grade.
			var fx := lx / spacing - float(gx)
			var fz := lz / spacing - float(gz)
			var h0 := lerpf(vertices[index].y, vertices[index + 1].y, fx)
			var h1 := lerpf(vertices[index + per_row].y, vertices[index + per_row + 1].y, fx)
			var h := lerpf(h0, h1, fz)
			var s := rng.randf_range(0.35, 0.7) if kind == 0 else rng.randf_range(0.8, 1.6)
			var plant_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, s, s))
			list.append(Transform3D(plant_basis, Vector3(x, h - 0.03, z)))
			var dry := _field.soil_weight(x, z) * 0.5 + _field.cerrado_mask(x, z) * 0.3
			var shade := rng.randf_range(0.8, 1.05)
			colors.append(Color(shade * (1.0 + dry * 0.25), shade, shade * (1.0 - dry * 0.3)))
		if kind == 0:
			job.grass_colors = colors
		else:
			job.shrub_colors = colors


func _is_free_ground(x: float, z: float, road_margin: float) -> bool:
	if _network.is_near_road(x, z, road_margin):
		return false
	if _field.lake_weight(x, z) > 0.05:
		return false
	for zone: Array in WorldLayout.FLAT_ZONES:
		if Vector2(x, z).distance_to(zone[0]) < float(zone[1]) * 0.8:
			return false
	return true


func _biome_at(x: float, z: float) -> StringName:
	if _field.forest_mask(x, z) > 0.5:
		return &"forest"
	if _field.mountain_mask(x, z) > 0.5:
		return &"mountain"
	if _field.cerrado_mask(x, z) > 0.5:
		return &"cerrado"
	return &"plains"


func _distance_to_chunk(position: Vector3, coord: Vector2i) -> float:
	var origin := WorldLayout.chunk_origin(coord)
	var dx := maxf(maxf(origin.x - position.x, 0.0), position.x - (origin.x + WorldLayout.CHUNK_SIZE))
	var dz := maxf(maxf(origin.y - position.z, 0.0), position.z - (origin.y + WorldLayout.CHUNK_SIZE))
	return sqrt(dx * dx + dz * dz)
