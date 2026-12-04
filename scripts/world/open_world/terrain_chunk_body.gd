class_name TerrainChunkBody
extends StaticBody3D
## Colisor de um setor do terreno. Diferente dos outros colisores (que têm uma única
## superfície em meta "surface"), o terreno muda de piso de ponto a ponto: grama,
## terra vermelha ou cascalho/rocha nas encostas. SurfaceTypes pergunta aqui.

var field: HeightField


func get_surface_at(point: Vector3, normal: Vector3) -> StringName:
	return field.surface_at(point.x, point.z, normal)
