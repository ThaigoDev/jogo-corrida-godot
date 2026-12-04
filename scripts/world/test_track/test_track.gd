extends DrivingSession
## Pista de testes (Fase 1): circuito, skidpad, área de terra, rampas e slalom.
## Toda a lógica de sessão (spawn, reset, troca de carro, HUD) vem de DrivingSession.

@onready var _track: TestTrackBuilder = $Track


func get_spawn_transform() -> Transform3D:
	return _track.get_start_transform()
