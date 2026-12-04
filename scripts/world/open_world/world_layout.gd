class_name WorldLayout
extends RefCounted
## Dados do mapa aberto (sem lógica de geração). Coordenadas em metros, origem no centro,
## X para leste, Z para sul. O mapa tem WORLD_SIZE × WORLD_SIZE e é dividido em setores
## (chunks) de CHUNK_SIZE. Para crescer o mapa: aumente WORLD_SIZE e acrescente regiões,
## zonas planas, estradas e pontos de interesse aqui.
##
## Regiões (inspiradas no interior do Brasil):
##   Norte  — Serra do Mirante (montanhas, estrada sinuosa até o mirante)
##   Centro — Vila Esperança (cidade pequena, igreja, praça)
##   Sul    — Cerrado de terra vermelha, Fazenda Boa Vista, estrada de terra
##   Oeste  — Mata e Lago Azul
##   Leste  — Polo Industrial
##   Rodovia Vale Verde cruza o mapa de oeste a leste, com o Posto Vale Verde.

enum RoadType { HIGHWAY, MOUNTAIN, STREET, DIRT }

const WORLD_SIZE := 2048.0
const HALF_SIZE := WORLD_SIZE * 0.5
const CHUNK_SIZE := 256.0
const CHUNKS_PER_SIDE := int(WORLD_SIZE / CHUNK_SIZE)
const BASE_HEIGHT := 10.0
const WATER_LEVEL := 7.0

const LAKE_CENTER := Vector2(-560.0, 120.0)
const LAKE_RADIUS := 125.0

## Zonas niveladas: [centro, raio, altura]. A borda faz transição suave com o terreno.
const FLAT_ZONES := [
	[Vector2(70.0, 50.0), 230.0, 12.0],    # Vila Esperança
	[Vector2(-330.0, 300.0), 70.0, 11.0],  # Posto Vale Verde
	[Vector2(620.0, 140.0), 190.0, 9.0],   # Polo Industrial
	[Vector2(420.0, 610.0), 80.0, 8.0],    # Fazenda Boa Vista
	[Vector2(170.0, -810.0), 50.0, 118.0], # Mirante da Serra
]

## [nome, tipo, pontos de controle (x, z)]. Estradas que terminam sobre outra estrada
## (até JUNCTION_DISTANCE) herdam a altura dela nesse ponto: os cruzamentos ficam nivelados.
## A ordem importa: estradas principais primeiro.
const ROADS := [
	["Rodovia Vale Verde", RoadType.HIGHWAY, [
		Vector2(-1010, 340), Vector2(-760, 318), Vector2(-520, 305), Vector2(-330, 300),
		Vector2(-120, 292), Vector2(70, 285), Vector2(300, 300), Vector2(560, 305),
		Vector2(780, 285), Vector2(1010, 250)]],
	["Avenida Central", RoadType.STREET, [Vector2(-150, 60), Vector2(300, 60)]],
	["Rua da Igreja", RoadType.STREET, [Vector2(-30, -40), Vector2(-30, 180)]],
	["Rua do Comércio", RoadType.STREET, [Vector2(70, -60), Vector2(70, 285)]],
	["Rua das Flores", RoadType.STREET, [Vector2(190, -40), Vector2(190, 180)]],
	["Rua de Trás", RoadType.STREET, [Vector2(-30, -40), Vector2(190, -40)]],
	["Estrada da Serra", RoadType.MOUNTAIN, [
		Vector2(70, -60), Vector2(80, -170), Vector2(210, -260), Vector2(250, -330),
		Vector2(110, -390), Vector2(-40, -450), Vector2(-60, -520), Vector2(80, -580),
		Vector2(240, -630), Vector2(280, -700), Vector2(170, -810)]],
	["Estrada do Lago", RoadType.MOUNTAIN, [
		Vector2(-150, 60), Vector2(-300, 40), Vector2(-450, -80), Vector2(-620, -60),
		Vector2(-740, 60), Vector2(-760, 200), Vector2(-760, 318)]],
	["Estrada da Fazenda", RoadType.DIRT, [
		Vector2(-120, 292), Vector2(-160, 420), Vector2(-60, 560), Vector2(160, 660),
		Vector2(420, 620), Vector2(600, 480), Vector2(780, 285)]],
	["Acesso Industrial", RoadType.MOUNTAIN, [Vector2(560, 305), Vector2(600, 200), Vector2(620, 90)]],
]

const JUNCTION_DISTANCE := 20.0

## Placas: [posição, rotação Y (graus), texto].
const SIGNS := [
	[Vector2(52, 250), 180.0, "VILA ESPERANÇA\n↑ Centro\nSerra do Mirante 1,4 km"],
	[Vector2(-140, 275), 0.0, "↓ Fazenda Boa Vista\nEstrada de terra"],
	[Vector2(-735, 300), 90.0, "Lago Azul ↑"],
	[Vector2(540, 290), 180.0, "Polo Industrial ↑"],
	[Vector2(55, -80), 180.0, "SERRA DO MIRANTE\nCurvas perigosas"],
	[Vector2(185, -790), 0.0, "MIRANTE DA SERRA\n118 m"],
]

## Ponto de partida do jogador: na rodovia, perto do posto, sentido leste.
const SPAWN_POINT := Vector2(-280.0, 300.0)


static func world_to_chunk(x: float, z: float) -> Vector2i:
	return Vector2i(
		clampi(floori((x + HALF_SIZE) / CHUNK_SIZE), 0, CHUNKS_PER_SIDE - 1),
		clampi(floori((z + HALF_SIZE) / CHUNK_SIZE), 0, CHUNKS_PER_SIDE - 1))


static func chunk_origin(coord: Vector2i) -> Vector2:
	return Vector2(-HALF_SIZE + coord.x * CHUNK_SIZE, -HALF_SIZE + coord.y * CHUNK_SIZE)


static func road_half_width(type: RoadType) -> float:
	match type:
		RoadType.HIGHWAY:
			return 7.0
		RoadType.STREET:
			return 7.0
		RoadType.DIRT:
			return 4.0
	return 4.5


## Inclinação máxima do perfil (subida/descida por metro).
static func road_max_grade(type: RoadType) -> float:
	match type:
		RoadType.HIGHWAY:
			return 0.06
		RoadType.STREET:
			return 0.08
		RoadType.DIRT:
			return 0.12
	return 0.10


## Janela (m) da média móvel que suaviza o perfil vertical.
static func road_smoothing(type: RoadType) -> float:
	match type:
		RoadType.HIGHWAY:
			return 220.0
		RoadType.STREET:
			return 40.0
		RoadType.DIRT:
			return 60.0
	return 90.0
