class_name HeightField
extends RefCounted
## Relevo natural do mapa (antes de as estradas escavarem o terreno) e máscaras de bioma.
## Determinístico (semente fixa) e seguro para leitura em várias threads ao mesmo tempo.
##
## altura = base + planície + serra (norte) + morros da mata (oeste) + borda do mapa
##          → niveladas pelas zonas planas (cidade, posto...) e rebaixada no lago.

const SEED := 20261204

var _plains := FastNoiseLite.new()
var _ridges := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _patches := FastNoiseLite.new()
## Corredores das estradas de montanha: [pontos (PackedVector2Array), comprimentos
## acumulados (PackedFloat32Array), altura inicial, altura final].
var _corridors: Array = []


func _init() -> void:
	_plains.seed = SEED
	_plains.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_plains.frequency = 0.004
	_plains.fractal_octaves = 4

	_ridges.seed = SEED + 1
	_ridges.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ridges.frequency = 0.0032
	_ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridges.fractal_octaves = 5

	_hills.seed = SEED + 2
	_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_hills.frequency = 0.006
	_hills.fractal_octaves = 3

	_detail.seed = SEED + 3
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail.frequency = 0.03
	_detail.fractal_octaves = 2

	_patches.seed = SEED + 4
	_patches.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_patches.frequency = 0.012
	_patches.fractal_octaves = 2

	for definition: Array in WorldLayout.ROADS:
		if definition[1] != WorldLayout.RoadType.MOUNTAIN:
			continue
		var points := PackedVector2Array(definition[2])
		var lengths := PackedFloat32Array([0.0])
		for i in range(1, points.size()):
			lengths.append(lengths[i - 1] + points[i - 1].distance_to(points[i]))
		var start_height := _zone_height_at(points[0])
		var end_height := _zone_height_at(points[points.size() - 1])
		if is_nan(start_height) or is_nan(end_height):
			continue
		_corridors.append([points, lengths, start_height, end_height])


## Altura do terreno natural (m), sem a escavação das estradas.
## include_border = false ignora os morros de contorno do mapa: o perfil das estradas usa
## isso para cortar esses morros em vez de subir neles (senão a rodovia viraria um aterro).
func base_height(x: float, z: float, include_border: bool = true) -> float:
	var h := WorldLayout.BASE_HEIGHT + _plains.get_noise_2d(x, z) * 6.0
	var mountain := mountain_mask(x, z)
	if mountain > 0.0:
		var natural := _normalized(_ridges.get_noise_2d(x, z)) * 150.0 + 15.0
		h += mountain * natural
		h = _apply_corridors(x, z, h, mountain)
	h += forest_mask(x, z) * _normalized(_hills.get_noise_2d(x, z)) * 35.0
	if include_border:
		h += border_mask(x, z) * 70.0
	h += _detail.get_noise_2d(x, z) * 0.6

	for zone: Array in WorldLayout.FLAT_ZONES:
		var center: Vector2 = zone[0]
		var radius: float = zone[1]
		var d := Vector2(x, z).distance_to(center)
		var weight := 1.0 - smoothstep(radius * 0.7, radius, d)
		if weight > 0.0:
			h = lerpf(h, float(zone[2]), weight)

	var lake := lake_weight(x, z)
	if lake > 0.0:
		h = lerpf(h, WorldLayout.WATER_LEVEL - 4.0, lake)
	return h


# ---------------------------------------------------------------------------
# Máscaras de região (0..1)
# ---------------------------------------------------------------------------

func mountain_mask(_x: float, z: float) -> float:
	return smoothstep(-300.0, -560.0, z)


## Estradas de serra seguem um corredor que sobe de forma contínua: perto do traçado,
## o relevo tende a uma rampa entre a altura das pontas (ex.: vila 12 m → mirante 118 m).
## Sem isso, a inclinação máxima da pista obrigaria cortes ou aterros de dezenas de metros.
func _apply_corridors(x: float, z: float, h: float, mountain: float) -> float:
	var point := Vector2(x, z)
	for corridor: Array in _corridors:
		var points: PackedVector2Array = corridor[0]
		var lengths: PackedFloat32Array = corridor[1]
		var best := INF
		var along := 0.0
		for i in points.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(point, points[i], points[i + 1])
			var d := point.distance_squared_to(closest)
			if d < best:
				best = d
				along = lengths[i] + points[i].distance_to(closest)
		var weight := (1.0 - smoothstep(45.0, 180.0, sqrt(best))) * mountain
		if weight <= 0.0:
			continue
		var t := along / lengths[lengths.size() - 1]
		var ramp := lerpf(float(corridor[2]), float(corridor[3]), t)
		ramp += _hills.get_noise_2d(x * 2.0, z * 2.0) * 4.0
		h = lerpf(h, ramp, weight)
	return h


func _zone_height_at(point: Vector2) -> float:
	for zone: Array in WorldLayout.FLAT_ZONES:
		if point.distance_to(zone[0]) < float(zone[1]) * 0.7:
			return float(zone[2])
	return NAN


func forest_mask(x: float, _z: float) -> float:
	return smoothstep(-380.0, -560.0, x)


func cerrado_mask(_x: float, z: float) -> float:
	return smoothstep(380.0, 520.0, z)


## Morros na borda do mapa: barreira natural.
func border_mask(x: float, z: float) -> float:
	return smoothstep(880.0, 1010.0, maxf(absf(x), absf(z)))


func lake_weight(x: float, z: float) -> float:
	var d := Vector2(x, z).distance_to(WorldLayout.LAKE_CENTER)
	return 1.0 - smoothstep(WorldLayout.LAKE_RADIUS * 0.55, WorldLayout.LAKE_RADIUS, d)


## Manchas de terra vermelha (laterita): cerrado, fazenda e polo industrial.
func soil_weight(x: float, z: float) -> float:
	var patch := smoothstep(0.05, 0.35, _patches.get_noise_2d(x, z))
	var weight := cerrado_mask(x, z) * patch
	var farm := 1.0 - smoothstep(40.0, 90.0, Vector2(x, z).distance_to(Vector2(420.0, 610.0)))
	var industry := 1.0 - smoothstep(120.0, 190.0, Vector2(x, z).distance_to(Vector2(620.0, 140.0)))
	return clampf(maxf(weight, maxf(farm * 0.9, industry * 0.6)), 0.0, 1.0)


## Superfície física do terreno (o pneu consulta isso pelo colisor do setor).
func surface_at(x: float, z: float, normal: Vector3) -> StringName:
	if normal.y < 0.8:
		return &"gravel"
	if soil_weight(x, z) > 0.5:
		return &"dirt"
	return &"grass"


func _normalized(value: float) -> float:
	return clampf(value * 0.5 + 0.5, 0.0, 1.0)
