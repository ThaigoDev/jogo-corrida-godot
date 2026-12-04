class_name RoadNetwork
extends RefCounted
## Rede de estradas do mundo aberto.
##
## Para cada estrada de WorldLayout.ROADS:
##  1. spline (Catmull-Rom) pelos pontos de controle;
##  2. perfil vertical: altura do relevo natural → média móvel → nivelamento das pontas
##     em cruzamentos → limite de inclinação (passes ida e volta);
##  3. "carimbos" (amostras a cada SAMPLE_STEP m com posição, altura e meia-largura),
##     indexados por setor. O gerador de terreno usa os carimbos para escavar/aterrar
##     o chão até a estrada, e a vegetação usa a máscara grossa para não nascer na pista.
## Tudo aqui é somente leitura depois de build(): seguro para threads.

const SAMPLE_STEP := 2.0
## Faixa nivelada além da borda da estrada (acostamento de terra).
const CORE_MARGIN := 2.5
## Distância (m) em que o terreno volta ao relevo natural.
const FALLOFF := 16.0
## O terreno sob a estrada fica um pouco abaixo da pista para não "furá-la".
const UNDER_ROAD := 0.12
const MASK_CELL := 8.0
## Amostras de cada ponta verificadas contra estradas já construídas (≈ 30 m).
const JUNCTION_OVERLAP_SAMPLES := 15


class Road:
	var name: String
	var type: WorldLayout.RoadType
	var curve: Curve3D
	var frames: RoadMeshBuilder.CurveFrames
	var half_width: float


var roads: Array[Road] = []

# Carimbos (estruturas paralelas, rápidas de ler em thread).
var stamp_x := PackedFloat32Array()
var stamp_z := PackedFloat32Array()
var stamp_y := PackedFloat32Array()
var stamp_half_width := PackedFloat32Array()
var stamp_is_dirt := PackedByteArray()
## Vector2i(setor) → PackedInt32Array de índices de carimbos que afetam o setor.
var _chunk_stamps := {}
## Máscara grossa (MASK_CELL m) de "perto de estrada" para vegetação e objetos.
var _mask := PackedByteArray()
var _mask_side := 0

var _height_field: HeightField


func build(height_field: HeightField) -> void:
	_height_field = height_field
	for definition: Array in WorldLayout.ROADS:
		_build_road(definition)
	_build_stamp_index()
	_build_mask()


func get_chunk_stamps(coord: Vector2i) -> PackedInt32Array:
	return _chunk_stamps.get(coord, PackedInt32Array())


## true se o ponto está na estrada ou no trecho escavado em volta dela.
func is_near_road(x: float, z: float, extra: float = 0.0) -> bool:
	var cells := int(ceilf(extra / MASK_CELL))
	var cx := int((x + WorldLayout.HALF_SIZE) / MASK_CELL)
	var cz := int((z + WorldLayout.HALF_SIZE) / MASK_CELL)
	for dz in range(-cells, cells + 1):
		for dx in range(-cells, cells + 1):
			var ix := cx + dx
			var iz := cz + dz
			if ix < 0 or iz < 0 or ix >= _mask_side or iz >= _mask_side:
				continue
			if _mask[iz * _mask_side + ix] != 0:
				return true
	return false


## Altura final do terreno num ponto (relevo + escavação das estradas).
## Mesmo cálculo do gerador de setores; use para posicionar objetos.
func terrain_height(x: float, z: float) -> float:
	var base := _height_field.base_height(x, z)
	var indices := get_chunk_stamps(WorldLayout.world_to_chunk(x, z))
	var best_weight := 0.0
	var best_distance := INF
	var target := base
	for i in indices:
		var reach := stamp_half_width[i] + CORE_MARGIN
		var dx := x - stamp_x[i]
		var dz := z - stamp_z[i]
		var d := sqrt(dx * dx + dz * dz)
		if d > reach + FALLOFF:
			continue
		var weight := 1.0 if d <= reach else 1.0 - smoothstep(0.0, 1.0, (d - reach) / FALLOFF)
		if is_better_stamp(weight, d, best_weight, best_distance):
			best_weight = weight
			best_distance = d
			target = stamp_y[i] - UNDER_ROAD
	return lerpf(base, target, best_weight)


## Escolha do carimbo que define a altura de um ponto: maior peso; em empate (dentro da
## faixa nivelada vários carimbos têm peso 1), o mais próximo — senão, numa rampa, a
## altura viria de um carimbo metros adiante e o terreno cobriria o asfalto.
static func is_better_stamp(weight: float, distance: float, best_weight: float,
		best_distance: float) -> bool:
	if weight > best_weight + 0.0001:
		return true
	return absf(weight - best_weight) <= 0.0001 and weight > 0.0 and distance < best_distance


## Ponto mais próximo da rede: [estrada, índice do frame, distância]. Usado no spawn e pela IA.
func closest_point(position: Vector3) -> Array:
	var best: Array = [null, -1, INF]
	for road in roads:
		var frames := road.frames
		for i in range(0, frames.size(), 2):
			var d := frames.positions[i].distance_squared_to(position)
			if d < best[2]:
				best = [road, i, d]
	best[2] = sqrt(best[2])
	return best


func find_road(road_name: String) -> Road:
	for road in roads:
		if road.name == road_name:
			return road
	return null


# ---------------------------------------------------------------------------
# Construção
# ---------------------------------------------------------------------------

func _build_road(definition: Array) -> void:
	var road := Road.new()
	road.name = definition[0]
	road.type = definition[1]
	road.half_width = WorldLayout.road_half_width(road.type)
	var points: Array = definition[2]

	# 1) Spline plana.
	var flat := Curve3D.new()
	flat.bake_interval = 1.0
	var count := points.size()
	for i in count:
		var p: Vector2 = points[i]
		var prev: Vector2 = points[maxi(i - 1, 0)]
		var next: Vector2 = points[mini(i + 1, count - 1)]
		var handle := Vector3(next.x - prev.x, 0.0, next.y - prev.y) / 6.0
		if i == 0 or i == count - 1:
			handle *= 0.5
		flat.add_point(Vector3(p.x, 0.0, p.y), -handle, handle)

	# 2) Perfil vertical.
	var length := flat.get_baked_length()
	var samples := maxi(int(length / SAMPLE_STEP), 2)
	var step := length / float(samples)
	var heights := PackedFloat32Array()
	var positions := PackedVector3Array()
	for i in samples + 1:
		var p := flat.sample_baked(float(i) * step)
		positions.append(p)
		heights.append(_height_field.base_height(p.x, p.z, false))
	heights = _moving_average(heights, int(WorldLayout.road_smoothing(road.type) / step))

	var start_pin := _junction_height(positions[0])
	var end_pin := _junction_height(positions[positions.size() - 1])
	_pin_ends(heights, start_pin, end_pin, int(30.0 / step))
	var fixed := _fixed_heights(positions, start_pin, end_pin)
	_limit_grade(heights, WorldLayout.road_max_grade(road.type) * step, fixed)

	# 3) Curva final com altura, amostrada em frames para malha e carimbos.
	road.curve = Curve3D.new()
	road.curve.bake_interval = 0.5
	var stride := maxi(int(8.0 / step), 1)
	var indices: Array[int] = []
	for i in range(0, positions.size(), stride):
		indices.append(i)
	if indices[indices.size() - 1] != positions.size() - 1:
		indices.append(positions.size() - 1)
	for k in indices.size():
		var i := indices[k]
		var p := Vector3(positions[i].x, heights[i], positions[i].z)
		var i_prev := indices[maxi(k - 1, 0)]
		var i_next := indices[mini(k + 1, indices.size() - 1)]
		var a := Vector3(positions[i_prev].x, heights[i_prev], positions[i_prev].z)
		var b := Vector3(positions[i_next].x, heights[i_next], positions[i_next].z)
		var handle := (b - a) / 6.0
		road.curve.add_point(p, -handle, handle)
	road.frames = RoadMeshBuilder.sample_frames(road.curve, SAMPLE_STEP, false)

	var is_dirt := 1 if road.type == WorldLayout.RoadType.DIRT else 0
	for i in road.frames.size():
		var fp := road.frames.positions[i]
		stamp_x.append(fp.x)
		stamp_z.append(fp.z)
		stamp_y.append(fp.y)
		stamp_half_width.append(road.half_width)
		stamp_is_dirt.append(is_dirt)
	roads.append(road)


## Altura fixa para uma ponta de estrada: a de uma estrada já construída a até
## JUNCTION_DISTANCE (cruzamento) ou, senão, a de uma zona plana que contenha o ponto
## (ex.: o mirante — a estrada chega no nível do platô). NAN se nenhuma.
func _junction_height(point: Vector3) -> float:
	var height := _road_height_near(point)
	if not is_nan(height):
		return height
	for zone: Array in WorldLayout.FLAT_ZONES:
		if Vector2(point.x, point.z).distance_to(zone[0]) < float(zone[1]) * 0.7:
			return float(zone[2])
	return NAN


func _road_height_near(point: Vector3) -> float:
	var best := WorldLayout.JUNCTION_DISTANCE * WorldLayout.JUNCTION_DISTANCE
	var height := NAN
	for road in roads:
		for i in road.frames.size():
			var fp := road.frames.positions[i]
			var d := Vector2(fp.x - point.x, fp.z - point.z).length_squared()
			if d < best:
				best = d
				height = fp.y
	return height


func _moving_average(values: PackedFloat32Array, window: int) -> PackedFloat32Array:
	var half := maxi(window / 2, 1)
	var result := PackedFloat32Array()
	result.resize(values.size())
	var prefix := PackedFloat64Array()
	prefix.resize(values.size() + 1)
	prefix[0] = 0.0
	for i in values.size():
		prefix[i + 1] = prefix[i] + values[i]
	for i in values.size():
		var lo := maxi(i - half, 0)
		var hi := mini(i + half, values.size() - 1)
		result[i] = (prefix[hi + 1] - prefix[lo]) / float(hi - lo + 1)
	return result


## Leva as pontas até as alturas dos cruzamentos, com transição suave.
func _pin_ends(heights: PackedFloat32Array, start_pin: float, end_pin: float, blend: int) -> void:
	var last := heights.size() - 1
	for i in mini(blend, heights.size()):
		var t := 1.0 - float(i) / float(maxi(blend, 1))
		if not is_nan(start_pin):
			heights[i] = lerpf(heights[i], start_pin, t)
		if not is_nan(end_pin):
			heights[last - i] = lerpf(heights[last - i], end_pin, t)


## Alturas obrigatórias por amostra (NAN = livre): as pontas fixadas e todo trecho da
## ponta que fica DENTRO de uma estrada já construída (entroncamento). Sem isso, a
## secundária começaria a subir ainda sobre a principal e formaria uma rampa na pista.
func _fixed_heights(positions: PackedVector3Array, start_pin: float, end_pin: float) -> PackedFloat32Array:
	var fixed := PackedFloat32Array()
	fixed.resize(positions.size())
	fixed.fill(NAN)
	var last := positions.size() - 1
	var span := mini(JUNCTION_OVERLAP_SAMPLES, positions.size())
	for k in span:
		for i: int in [k, last - k]:
			var inside := _height_inside_existing_road(positions[i])
			if not is_nan(inside):
				fixed[i] = inside
	if not is_nan(start_pin):
		fixed[0] = start_pin
	if not is_nan(end_pin):
		fixed[last] = end_pin
	return fixed


## Altura da estrada já construída que cobre o ponto (dentro da largura + margem), ou NAN.
func _height_inside_existing_road(point: Vector3) -> float:
	var height := NAN
	var best := INF
	for road in roads:
		var limit := (road.half_width + 1.5) * (road.half_width + 1.5)
		for i in road.frames.size():
			var fp := road.frames.positions[i]
			var d := Vector2(fp.x - point.x, fp.z - point.z).length_squared()
			if d < limit and d < best:
				best = d
				height = fp.y
	return height


## Limita a variação de altura por amostra (inclinação máxima) respeitando as alturas
## obrigatórias, que são reaplicadas antes de cada passada (ida e volta).
func _limit_grade(heights: PackedFloat32Array, max_step: float, fixed: PackedFloat32Array) -> void:
	var last := heights.size() - 1
	for _pass in 4:
		_apply_fixed(heights, fixed)
		for i in range(1, heights.size()):
			if is_nan(fixed[i]):
				heights[i] = clampf(heights[i], heights[i - 1] - max_step, heights[i - 1] + max_step)
		_apply_fixed(heights, fixed)
		for i in range(last - 1, -1, -1):
			if is_nan(fixed[i]):
				heights[i] = clampf(heights[i], heights[i + 1] - max_step, heights[i + 1] + max_step)
	_apply_fixed(heights, fixed)


func _apply_fixed(heights: PackedFloat32Array, fixed: PackedFloat32Array) -> void:
	for i in fixed.size():
		if not is_nan(fixed[i]):
			heights[i] = fixed[i]


func _build_stamp_index() -> void:
	var reach_extra := CORE_MARGIN + FALLOFF
	for i in stamp_x.size():
		var reach := stamp_half_width[i] + reach_extra
		var min_chunk := WorldLayout.world_to_chunk(stamp_x[i] - reach, stamp_z[i] - reach)
		var max_chunk := WorldLayout.world_to_chunk(stamp_x[i] + reach, stamp_z[i] + reach)
		for cz in range(min_chunk.y, max_chunk.y + 1):
			for cx in range(min_chunk.x, max_chunk.x + 1):
				var key := Vector2i(cx, cz)
				if not _chunk_stamps.has(key):
					_chunk_stamps[key] = PackedInt32Array()
				var list: PackedInt32Array = _chunk_stamps[key]
				list.append(i)
				_chunk_stamps[key] = list


func _build_mask() -> void:
	_mask_side = int(WorldLayout.WORLD_SIZE / MASK_CELL)
	_mask.resize(_mask_side * _mask_side)
	_mask.fill(0)
	for i in stamp_x.size():
		var reach := stamp_half_width[i] + CORE_MARGIN + 4.0
		var cells := int(ceilf(reach / MASK_CELL))
		var cx := int((stamp_x[i] + WorldLayout.HALF_SIZE) / MASK_CELL)
		var cz := int((stamp_z[i] + WorldLayout.HALF_SIZE) / MASK_CELL)
		for dz in range(-cells, cells + 1):
			for dx in range(-cells, cells + 1):
				var ix := cx + dx
				var iz := cz + dz
				if ix >= 0 and iz >= 0 and ix < _mask_side and iz < _mask_side:
					_mask[iz * _mask_side + ix] = 1
