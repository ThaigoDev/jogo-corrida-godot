class_name TerrainChunkBuilder
extends RefCounted
## Gera a malha de um setor do terreno. Funções puras (sem nós): podem rodar em
## WorkerThreadPool. Duas resoluções: detalhada (perto do jogador, com colisão) e
## simplificada (longe). As bordas têm "saias" verticais que escondem frestas entre
## setores de resoluções diferentes.
##
## Cor do vértice (lida pelo shader terrain_splat):
##   R = terra vermelha (laterita)   G = rocha   B = mata (tom mais escuro e úmido)

const SKIRT_DEPTH := 3.0


class ChunkData:
	var coord: Vector2i
	var resolution: int
	var arrays: Array
	## Faces para colisão (só na resolução detalhada; sem as saias).
	var collision_faces: PackedVector3Array


static func build(coord: Vector2i, resolution: int, field: HeightField,
		network: RoadNetwork, with_collision: bool) -> ChunkData:
	var origin := WorldLayout.chunk_origin(coord)
	var spacing := WorldLayout.CHUNK_SIZE / float(resolution)
	# Grade com um anel extra para calcular normais contínuas entre setores.
	var side := resolution + 3
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	var road_soil := PackedFloat32Array()
	road_soil.resize(side * side)
	for gz in side:
		for gx in side:
			var x := origin.x + float(gx - 1) * spacing
			var z := origin.y + float(gz - 1) * spacing
			heights[gz * side + gx] = field.base_height(x, z)
	_carve_roads(coord, origin, spacing, side, heights, road_soil, network)

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var verts_per_row := resolution + 1
	for gz in range(1, side - 1):
		for gx in range(1, side - 1):
			var x := origin.x + float(gx - 1) * spacing
			var z := origin.y + float(gz - 1) * spacing
			var h := heights[gz * side + gx]
			var normal := Vector3(
				heights[gz * side + gx - 1] - heights[gz * side + gx + 1],
				2.0 * spacing,
				heights[(gz - 1) * side + gx] - heights[(gz + 1) * side + gx]).normalized()
			vertices.append(Vector3(x, h, z))
			normals.append(normal)
			uvs.append(Vector2(x, z))
			colors.append(_material_weights(field, x, z, h, normal, road_soil[gz * side + gx]))

	var indices := PackedInt32Array()
	for row in resolution:
		for col in resolution:
			var a := row * verts_per_row + col
			var b := a + 1
			var c := a + verts_per_row
			var d := c + 1
			# Horário visto de cima (face frontal no Godot).
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))

	var data := ChunkData.new()
	data.coord = coord
	data.resolution = resolution
	if with_collision:
		data.collision_faces = PackedVector3Array()
		data.collision_faces.resize(indices.size())
		for i in indices.size():
			data.collision_faces[i] = vertices[indices[i]]

	_add_skirts(vertices, normals, colors, uvs, indices, verts_per_row)
	data.arrays = []
	data.arrays.resize(Mesh.ARRAY_MAX)
	data.arrays[Mesh.ARRAY_VERTEX] = vertices
	data.arrays[Mesh.ARRAY_NORMAL] = normals
	data.arrays[Mesh.ARRAY_COLOR] = colors
	data.arrays[Mesh.ARRAY_TEX_UV] = uvs
	data.arrays[Mesh.ARRAY_INDEX] = indices
	return data


## Escava/aterra o terreno em volta das estradas. Para cada vértice vale o carimbo de
## maior peso e, em empate, o mais próximo (RoadNetwork.is_better_stamp); cruzamentos
## não se somam.
static func _carve_roads(coord: Vector2i, origin: Vector2, spacing: float, side: int,
		heights: PackedFloat32Array, road_soil: PackedFloat32Array, network: RoadNetwork) -> void:
	var stamps := network.get_chunk_stamps(coord)
	if stamps.is_empty():
		return
	var weights := PackedFloat32Array()
	weights.resize(side * side)
	weights.fill(0.0)
	var targets := PackedFloat32Array()
	targets.resize(side * side)
	var distances := PackedFloat32Array()
	distances.resize(side * side)
	distances.fill(INF)
	var grid_x0 := origin.x - spacing
	var grid_z0 := origin.y - spacing
	for s in stamps:
		var sx := network.stamp_x[s]
		var sz := network.stamp_z[s]
		var reach := network.stamp_half_width[s] + RoadNetwork.CORE_MARGIN
		var radius := reach + RoadNetwork.FALLOFF
		var target := network.stamp_y[s] - RoadNetwork.UNDER_ROAD
		var dirt := network.stamp_is_dirt[s] != 0
		var gx0 := maxi(int(floorf((sx - radius - grid_x0) / spacing)), 0)
		var gx1 := mini(int(ceilf((sx + radius - grid_x0) / spacing)), side - 1)
		var gz0 := maxi(int(floorf((sz - radius - grid_z0) / spacing)), 0)
		var gz1 := mini(int(ceilf((sz + radius - grid_z0) / spacing)), side - 1)
		for gz in range(gz0, gz1 + 1):
			var dz := grid_z0 + float(gz) * spacing - sz
			for gx in range(gx0, gx1 + 1):
				var dx := grid_x0 + float(gx) * spacing - sx
				var d := sqrt(dx * dx + dz * dz)
				if d > radius:
					continue
				var index := gz * side + gx
				var weight := 1.0 if d <= reach else 1.0 - smoothstep(0.0, 1.0, (d - reach) / RoadNetwork.FALLOFF)
				if RoadNetwork.is_better_stamp(weight, d, weights[index], distances[index]):
					weights[index] = weight
					distances[index] = d
					targets[index] = target
				if dirt:
					road_soil[index] = maxf(road_soil[index], 1.0 - smoothstep(reach - 1.0, reach + 6.0, d))
	for i in heights.size():
		if weights[i] > 0.0:
			heights[i] = lerpf(heights[i], targets[i], weights[i])


static func _material_weights(field: HeightField, x: float, z: float, h: float,
		normal: Vector3, road_soil: float) -> Color:
	var rock := 1.0 - smoothstep(0.72, 0.86, normal.y)
	rock = maxf(rock, smoothstep(140.0, 175.0, h) * 0.6)
	var soil := maxf(field.soil_weight(x, z), road_soil)
	var forest := field.forest_mask(x, z) * (1.0 - field.lake_weight(x, z))
	return Color(soil, rock, forest, 1.0)


## Saia: cada vértice da borda ganha uma cópia SKIRT_DEPTH abaixo, ligada por um quad.
static func _add_skirts(vertices: PackedVector3Array, normals: PackedVector3Array,
		colors: PackedColorArray, uvs: PackedVector2Array, indices: PackedInt32Array,
		verts_per_row: int) -> void:
	var last := verts_per_row - 1
	# Bordas em sentido horário (vista de cima): norte, leste, sul, oeste.
	var edges: Array[PackedInt32Array] = []
	var north := PackedInt32Array()
	var east := PackedInt32Array()
	var south := PackedInt32Array()
	var west := PackedInt32Array()
	for i in verts_per_row:
		north.append(i)
		east.append(i * verts_per_row + last)
		south.append(last * verts_per_row + (last - i))
		west.append((last - i) * verts_per_row)
	edges.append_array([north, east, south, west])
	for edge in edges:
		var base := vertices.size()
		for i in edge.size():
			var top := edge[i]
			vertices.append(vertices[top] - Vector3(0.0, SKIRT_DEPTH, 0.0))
			normals.append(normals[top])
			colors.append(colors[top])
			uvs.append(uvs[top])
		for i in edge.size() - 1:
			var top_a := edge[i]
			var top_b := edge[i + 1]
			var low_a := base + i
			var low_b := base + i + 1
			indices.append_array(PackedInt32Array([top_a, low_a, top_b, top_b, low_a, low_b]))
