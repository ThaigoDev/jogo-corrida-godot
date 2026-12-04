class_name SurfaceTypes
extends RefCounted
## Tabela de superfícies. Um colisor declara sua superfície com
## body.set_meta(&"surface", &"dirt"). Sem meta, assume asfalto.

const DEFAULT: StringName = &"asphalt"

const GRIP := {
	&"asphalt": 1.0,
	&"concrete": 0.95,
	&"dirt": 0.72,
	&"gravel": 0.68,
	&"grass": 0.6,
	&"sand": 0.5,
}

## Coeficiente de resistência ao rolamento (multiplica a carga do pneu).
const ROLLING_RESISTANCE := {
	&"asphalt": 0.012,
	&"concrete": 0.013,
	&"dirt": 0.03,
	&"gravel": 0.035,
	&"grass": 0.05,
	&"sand": 0.09,
}

const LOOSE := [&"dirt", &"gravel", &"grass", &"sand"]


static func get_grip(surface: StringName) -> float:
	return float(GRIP.get(surface, 1.0))


static func get_rolling_resistance(surface: StringName) -> float:
	return float(ROLLING_RESISTANCE.get(surface, 0.015))


static func is_loose(surface: StringName) -> bool:
	return LOOSE.has(surface)


## Superfície de um colisor. Colisores com piso variável (terreno do mundo aberto)
## implementam get_surface_at(ponto, normal); os demais usam a meta "surface".
static func from_collider(collider: Object, point: Vector3 = Vector3.ZERO,
		normal: Vector3 = Vector3.UP) -> StringName:
	if collider != null and collider.has_method(&"get_surface_at"):
		return collider.call(&"get_surface_at", point, normal)
	if collider != null and collider.has_meta(&"surface"):
		var value: Variant = collider.get_meta(&"surface")
		return StringName(str(value))
	return DEFAULT
