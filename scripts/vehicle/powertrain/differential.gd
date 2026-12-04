class_name Differential
extends RefCounted
## Divide o torque de um eixo entre as rodas esquerda e direita.
##  OPEN:          50/50 — a roda que patina primeiro "rouba" a tração (ex.: roda interna).
##  LIMITED_SLIP:  sensível à diferença de rotação — manda mais torque para a roda MAIS
##                 LENTA (a que tem aderência), com força proporcional a `lock`.
##                 Em curva, a roda externa gira mais rápido: o LSD empurra a interna,
##                 o que dá o comportamento típico de "fechar a traseira" sob potência.
##  LOCKED:        proporcional à carga de cada roda (as duas "puxam juntas").

## Diferença relativa de rotação que leva o LSD ao bloqueio máximo.
const LSD_FULL_LOCK_SLIP := 0.25


static func split(torque: float, left: RaycastWheel, right: RaycastWheel,
		type: VehicleConfig.DiffType, lock: float) -> void:
	var left_share := 0.5
	match type:
		VehicleConfig.DiffType.LOCKED:
			var total_load := left.tire_load + right.tire_load
			if total_load > 1.0:
				left_share = left.tire_load / total_load
		VehicleConfig.DiffType.LIMITED_SLIP:
			var spin_sum := absf(left.spin) + absf(right.spin)
			var relative := (left.spin - right.spin) / maxf(spin_sum, 2.0)
			# relative > 0: esquerda mais rápida → menos torque para a esquerda.
			var bias := clampf(relative / LSD_FULL_LOCK_SLIP, -1.0, 1.0)
			left_share = 0.5 - bias * 0.5 * clampf(lock, 0.0, 1.0)
			# Roda no ar não transmite nada: o autoblocante manda tudo para a outra.
			if not left.in_contact and right.in_contact:
				left_share = lerpf(left_share, 0.0, lock)
			elif not right.in_contact and left.in_contact:
				left_share = lerpf(left_share, 1.0, lock)

	left.drive_torque = torque * left_share
	right.drive_torque = torque - left.drive_torque
